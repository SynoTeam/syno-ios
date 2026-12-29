import Foundation
import SwiftData
import Testing
@testable import Syno

/// 원본 노트·연락처가 없는 임베딩은 저장하지 않는 규칙입니다 (#186).
/// 임베딩을 만드는 동안 원본이 지워지면(데이터 초기화, 노트 삭제) 지워진 원본의 벡터와 본문 해시가 다시 남기 때문입니다.
@MainActor
struct SearchEmbeddingOrphanTests {
  @Test("원본이 있는 노트의 임베딩만 저장한다")
  func savesOnlyNoteEmbeddingsWithSource() async throws {
    let container = try makeContainer()
    let existingId = UUID()
    let missingId = UUID()
    container.mainContext.insert(storedNote(id: existingId))
    try container.mainContext.save()
    let repository = SwiftDataSearchEmbeddingRepository(modelContainer: container)

    try await repository.save([
      NoteEmbedding(noteId: existingId, contentFingerprint: "a", vector: [1], updatedAt: Date()),
      NoteEmbedding(noteId: missingId, contentFingerprint: "b", vector: [2], updatedAt: Date()),
    ])

    let rows = try container.mainContext.fetch(FetchDescriptor<StoredNoteEmbedding>())
    #expect(rows.map(\.noteId) == [existingId])
  }

  @Test("원본이 있는 연락처의 임베딩만 저장한다")
  func savesOnlyContactEmbeddingsWithSource() async throws {
    let container = try makeContainer()
    let contact = Contact(name: "원본 연락처", role: "디자이너", company: "시노")
    container.mainContext.insert(StoredContact(contact: contact))
    try container.mainContext.save()
    let repository = SwiftDataSearchEmbeddingRepository(modelContainer: container)

    try await repository.save([
      ContactEmbedding(contactId: contact.id, contentFingerprint: "a", vector: [1], updatedAt: Date()),
      ContactEmbedding(contactId: UUID(), contentFingerprint: "b", vector: [2], updatedAt: Date()),
    ])

    let rows = try container.mainContext.fetch(FetchDescriptor<StoredContactEmbedding>())
    #expect(rows.map(\.contactId) == [contact.id])
  }

  @Test("백필 도중 데이터를 초기화하면 초기화 뒤에 임베딩을 남기지 않는다")
  func backfillDoesNotRestoreEmbeddingsAfterReset() async throws {
    let container = try makeContainer()
    let noteId = UUID()
    container.mainContext.insert(storedNote(id: noteId))
    try container.mainContext.save()
    let repository = SwiftDataSearchEmbeddingRepository(modelContainer: container)
    let resetService = AccountResetService(
      modelContext: container.mainContext,
      searchEmbeddingRepository: repository
    )
    let resetError = ErrorRecorder()
    // 임베딩을 만든 뒤 저장하기 전, 백필이 기다리는 사이에 사용자가 초기화한 상황이다.
    // 초기화가 실패해도 개수 검사는 통과할 수 있으므로, 오류를 따로 남겨 확인한다.
    let provider = InterruptingEmbeddingProvider {
      do {
        try await resetService.resetAllData()
      } catch {
        resetError.error = error
      }
    }
    let index = LocalSearchIndex(repository: repository, embeddingProvider: provider)

    await index.backfill([.note(id: noteId, text: "다음 주 화요일 분기 실적 회의")], batchSize: 20)

    #expect(await provider.callCount == 1)
    #expect(resetError.error == nil)
    #expect(try container.mainContext.fetch(FetchDescriptor<StoredNote>()).isEmpty)
    #expect(try container.mainContext.fetch(FetchDescriptor<StoredNoteEmbedding>()).isEmpty)
  }

  /// 원본 확인과 저장 사이에 초기화가 끝나면 저장소의 확인만으로는 막지 못한다.
  /// 그래서 초기화는 원본을 지운 뒤, 색인과 같은 임베딩 저장소를 통해 임베딩을 한 번 더 지운다.
  /// 저장소는 작업을 차례로 처리하므로, 그 전에 끝난 저장은 여기서 지워지고 그 뒤의 저장은 원본 확인에서 걸러진다.
  @Test("데이터 초기화는 원본을 지운 뒤 임베딩 저장소에서 임베딩을 한 번 더 지운다")
  func resetPurgesEmbeddingsThroughRepositoryAfterDeletingSources() async throws {
    let container = try makeContainer()
    container.mainContext.insert(storedNote(id: UUID()))
    try container.mainContext.save()
    let repository = PurgeRecordingEmbeddingRepository(modelContainer: container)

    try await AccountResetService(
      modelContext: container.mainContext,
      searchEmbeddingRepository: repository
    ).resetAllData()

    #expect(repository.remainingNoteCountsAtPurge == [0])
  }

  /// 원본과 프로필은 이미 지워져 앱이 온보딩으로 넘어가므로, 이 단계의 실패로 초기화 전체를 실패로 돌리지 않는다.
  /// 실패로 돌리면 설정 화면이 iCloud 내보내기 대기와 분석 식별자 초기화를 건너뛴다.
  @Test("임베딩 저장소에서 지우기가 실패해도 데이터 초기화는 성공으로 끝난다")
  func resetSucceedsWhenRepositoryPurgeFails() async throws {
    let container = try makeContainer()
    container.mainContext.insert(storedNote(id: UUID()))
    try container.mainContext.save()
    let repository = PurgeRecordingEmbeddingRepository(modelContainer: container, purgeError: PurgeFailure())

    try await AccountResetService(
      modelContext: container.mainContext,
      searchEmbeddingRepository: repository
    ).resetAllData()

    #expect(repository.remainingNoteCountsAtPurge == [0])
    #expect(try container.mainContext.fetch(FetchDescriptor<StoredNote>()).isEmpty)
  }

  private func makeContainer() throws -> ModelContainer {
    try ModelContainer(
      for: SynoSchema.schema,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
  }

  private func storedNote(id: UUID) -> StoredNote {
    StoredNote(
      id: id,
      contactId: nil,
      contactName: "원본 연락처",
      content: "다음 주 화요일 분기 실적 회의",
      imageData: nil,
      profileImageData: nil,
      isFavorite: false
    )
  }
}

/// 첫 임베딩을 돌려주기 전에 정해 둔 동작(예: 데이터 초기화)을 메인 액터에서 실행합니다.
private actor InterruptingEmbeddingProvider: TextEmbeddingProviding {
  private let interruption: @MainActor @Sendable () async -> Void
  private(set) var callCount = 0

  init(interruption: @escaping @MainActor @Sendable () async -> Void) {
    self.interruption = interruption
  }

  func embedding(for text: String) async throws -> [Double] {
    callCount += 1
    if callCount == 1 {
      await interruption()
    }
    return [Double(text.utf8.count), 1]
  }
}

/// 임베딩을 모두 지울 때 저장소에 남아 있던 노트 수를 기록합니다. 나머지 동작은 하지 않습니다.
@MainActor
private final class PurgeRecordingEmbeddingRepository: SearchEmbeddingRepository {
  private let modelContainer: ModelContainer
  private let purgeError: (any Error)?
  private(set) var remainingNoteCountsAtPurge: [Int] = []

  init(modelContainer: ModelContainer, purgeError: (any Error)? = nil) {
    self.modelContainer = modelContainer
    self.purgeError = purgeError
  }

  func noteEmbeddings() async throws -> [Note.ID: NoteEmbedding] { [:] }
  func contactEmbeddings() async throws -> [Contact.ID: ContactEmbedding] { [:] }
  func save(_ embeddings: [NoteEmbedding]) async throws {}
  func save(_ embeddings: [ContactEmbedding]) async throws {}
  func deleteNoteEmbedding(id: Note.ID) async throws {}
  func deleteContactEmbedding(id: Contact.ID) async throws {}

  func deleteAllEmbeddings() async throws {
    remainingNoteCountsAtPurge.append(try modelContainer.mainContext.fetchCount(FetchDescriptor<StoredNote>()))
    if let purgeError { throw purgeError }
  }
}

private struct PurgeFailure: Error {}

@MainActor
private final class ErrorRecorder {
  var error: (any Error)?
}
