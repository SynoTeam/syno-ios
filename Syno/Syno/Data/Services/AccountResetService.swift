//
//  AccountResetService.swift
//  Syno
//
//  Created by Codex on 7/28/26.
//

import CoreData
import Foundation
import OSLog
import SwiftData

/// 계정의 파생 데이터 삭제와 전체 데이터 초기화를 담당합니다.
@MainActor
final class AccountResetService {
  private let modelContext: ModelContext
  /// 검색 색인과 같은 인스턴스여야 합니다. 초기화와 진행 중인 임베딩 저장이 이 저장소에서 차례로 처리됩니다 (#186).
  private let searchEmbeddingRepository: any SearchEmbeddingRepository
  private let logger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "Syno",
    category: "AccountReset"
  )

  init(modelContext: ModelContext, searchEmbeddingRepository: any SearchEmbeddingRepository) {
    self.modelContext = modelContext
    self.searchEmbeddingRepository = searchEmbeddingRepository
  }

  /// 임베딩과 이미지 분석 결과처럼 다시 생성할 수 있는 파생 데이터만 삭제합니다.
  func clearTemporaryData() throws {
    do {
      try modelContext.delete(model: StoredContactEmbedding.self)
      try modelContext.delete(model: StoredNoteEmbedding.self)
      try modelContext.delete(model: StoredNoteImageAnalysis.self)
      try modelContext.delete(model: StoredNoteLinkPreview.self)
      try modelContext.save()
    } catch {
      modelContext.rollback()
      throw error
    }
  }

  /// 설정의 데이터 초기화에서 사용하는 전체 데이터 삭제입니다.
  func resetAllData() async throws {
    do {
      try modelContext.delete(model: StoredContactEmbedding.self)
      try modelContext.delete(model: StoredNoteEmbedding.self)
      try modelContext.delete(model: StoredNoteImageAnalysis.self)
      try modelContext.delete(model: StoredNoteLinkPreview.self)
      try modelContext.delete(model: StoredNoteVoiceTranscript.self)
      try modelContext.delete(model: StoredGroup.self)
      try modelContext.delete(model: StoredContact.self)
      try modelContext.delete(model: StoredNote.self)
      try modelContext.delete(model: UserProfile.self)
      try modelContext.save()
    } catch {
      modelContext.rollback()
      throw error
    }
    // 백필이 원본을 확인한 직후에 위 삭제가 끝나면, 그 저장이 초기화 뒤에 임베딩을 남길 수 있다.
    // 검색 색인과 같은 저장소에서 한 번 더 지운다. 저장소는 작업을 차례로 처리하므로
    // 그 전에 끝난 저장은 여기서 지워지고, 그 뒤의 저장은 원본이 없어 걸러진다 (#186).
    // 원본과 프로필은 이미 지워져 앱이 온보딩으로 넘어가므로, 여기서 실패해도 초기화를 실패로 돌리지 않는다.
    // 실패로 돌리면 설정 화면이 iCloud 내보내기 대기와 분석 식별자 초기화를 건너뛴다.
    do {
      try await searchEmbeddingRepository.deleteAllEmbeddings()
    } catch {
      logger.error(
        "Failed to purge search embeddings after reset: \(error.localizedDescription, privacy: .public)"
      )
    }
  }

  /// 데이터 초기화 직전에 호출해서, 방금 저장한 변경사항이 CloudKit으로 다 올라갈 때까지 잠깐 기다립니다.
  /// 이게 없으면: 공유 익스텐션 등으로 뒤늦게 들어와 아직 서버로 안 올라간 데이터가 있을 때,
  /// 그 업로드(export)와 방금 한 로컬 삭제가 겹쳐서 순서가 꼬이면 서버엔 삭제가 반영이 안 될 수
  /// 있고, "초기화 후 다시 시작했을 때" 그 데이터가 iCloud에서 다시 내려와 되살아나는 문제가
  /// 생깁니다. 오프라인 등으로 동기화가 끝나지 않는 경우까지 무기한 기다리면 안 되므로 timeout 이후엔
  /// 그냥 진행합니다.
  func waitForPendingCloudKitExport(timeout: TimeInterval = 8) async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      let lock = NSLock()
      var didResume = false
      var observer: NSObjectProtocol?

      func finish() {
        lock.lock()
        defer { lock.unlock() }
        guard !didResume else { return }
        didResume = true
        if let observer {
          NotificationCenter.default.removeObserver(observer)
        }
        continuation.resume()
      }

      observer = NotificationCenter.default.addObserver(
        forName: NSPersistentCloudKitContainer.eventChangedNotification,
        object: nil,
        queue: .main
      ) { notification in
        guard
          let event = notification.userInfo?[
            NSPersistentCloudKitContainer.eventNotificationUserInfoKey
          ] as? NSPersistentCloudKitContainer.Event,
          event.type == .export,
          event.endDate != nil
        else { return }
        finish()
      }

      Task {
        try? await Task.sleep(for: .seconds(timeout))
        finish()
      }
    }
  }

  /// 노트 원본 미디어(사진/음성/파일)가 차지하는 총 저장공간을 바이트 단위로 반환합니다.
  func noteStorageUsage() throws -> Int64 {
    let notes = try modelContext.fetch(FetchDescriptor<StoredNote>())
    return notes.reduce(into: Int64(0)) { total, note in
      total += mediaByteCount(for: note)
    }
  }

  /// 바이트 수를 사용자에게 보여줄 저장공간 문자열로 변환합니다.
  func formattedStorageUsage() throws -> String {
    formattedStorageUsage(for: try noteStorageUsage())
  }

  /// 연락처별로 연결된 노트의 원본 이미지 용량을 계산합니다.
  /// 연락처가 없는 노트는 연락처별 목록에서 제외하며 전체 삭제 대상에는 포함됩니다.
  func mediaUsageByContact() throws -> [(contact: Contact, bytes: Int64)] {
    let notes = try modelContext.fetch(FetchDescriptor<StoredNote>())
    let contacts = try modelContext.fetch(FetchDescriptor<StoredContact>())
    let contactsByID = Dictionary(contacts.map { ($0.id, $0.contact) }, uniquingKeysWith: { first, _ in first })
    var bytesByContactID: [UUID: Int64] = [:]

    for note in notes {
      guard let contactID = note.contactId else {
        continue
      }
      let bytes = mediaByteCount(for: note)
      guard bytes > 0 else {
        continue
      }
      bytesByContactID[contactID, default: 0] += bytes
    }

    return bytesByContactID.compactMap { contactID, bytes in
      contactsByID[contactID].map { (contact: $0, bytes: bytes) }
    }
    .sorted {
      $0.contact.name.localizedStandardCompare($1.contact.name) == .orderedAscending
    }
  }

  /// 모든 노트의 사진·음성·파일 원본과 사진의 이미지 분석(OCR·라벨), 분석이 들어간 검색 임베딩을 삭제합니다.
  /// 노트 텍스트와 음성 전사는 유지합니다.
  func deleteAllNoteMedia() throws {
    let notes = try modelContext.fetch(FetchDescriptor<StoredNote>())
    try deleteMedia(from: notes)
  }

  /// 특정 연락처와 연결된 노트의 사진·음성·파일 원본과 사진의 이미지 분석(OCR·라벨), 분석이 들어간 검색 임베딩만 삭제합니다.
  /// 노트 텍스트와 음성 전사는 유지합니다.
  func deleteNoteMedia(forContactId contactId: UUID) throws {
    let descriptor = FetchDescriptor<StoredNote>(
      predicate: #Predicate { $0.contactId == contactId }
    )
    try deleteMedia(from: try modelContext.fetch(descriptor))
  }

  /// 바이트 수를 사용자에게 보여줄 저장공간 문자열로 변환합니다.
  func formattedStorageUsage(for bytes: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.allowedUnits = [.useKB, .useMB, .useGB]
    formatter.countStyle = .file
    formatter.includesUnit = true
    return formatter.string(fromByteCount: bytes)
  }

  private func deleteMedia(from notes: [StoredNote]) throws {
    do {
      for note in notes {
        note.imageData = nil
        note.voiceMemoData = nil
        // 파일은 fileData만 지우면 fileName은 남아서 "아직 iCloud에서 안 받아온 파일"처럼
        // 보여 다운로드를 계속 재시도하게 되므로, 첨부 자체를 지운다는 의미로 같이 비웁니다.
        note.fileData = nil
        note.fileName = nil
        note.fileSize = nil
      }
      // 사진을 지웠는데 사진 속 글자(OCR)가 남지 않도록 이미지 분석도 함께 지웁니다 (#176).
      // 음성 전사는 원본이 없어도 메모 내용으로 쓸모가 있어 남깁니다.
      let noteIDs = Set(notes.map(\.id))
      let analyses = try modelContext.fetch(FetchDescriptor<StoredNoteImageAnalysis>())
      var analyzedNoteIDs: Set<UUID> = []
      for analysis in analyses where noteIDs.contains(analysis.noteId) {
        analyzedNoteIDs.insert(analysis.noteId)
        modelContext.delete(analysis)
      }
      // 분석이 있던 노트의 검색 임베딩은 OCR·라벨이 섞인 텍스트로 만들어졌습니다.
      // 노트 글이 짧으면 백필이 임베딩을 다시 만들지 않아 남으므로 지웁니다. 필요하면 백필이 글만으로 다시 만듭니다.
      let embeddings = try modelContext.fetch(FetchDescriptor<StoredNoteEmbedding>())
      for embedding in embeddings where analyzedNoteIDs.contains(embedding.noteId) {
        modelContext.delete(embedding)
      }
      try modelContext.save()
    } catch {
      modelContext.rollback()
      throw error
    }
  }

  private func mediaByteCount(for note: StoredNote) -> Int64 {
    Int64(note.imageData?.count ?? 0)
      + Int64(note.voiceMemoData?.count ?? 0)
      + Int64(note.fileData?.count ?? 0)
  }
}
