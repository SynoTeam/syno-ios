import AVFoundation
import Foundation
import Observation
import OSLog
import SwiftUI
import UIKit

@MainActor
@Observable
final class ChatViewModel {
  enum VoiceMemoState: Equatable {
    case sendFailed
    case transcribing
    case transcriptFailed
    case transcribed(NoteVoiceTranscriptResult)
  }
  enum FileDownloadState: Equatable {
    case checking
    case failed
  }
  struct PendingMessage: Identifiable {
    enum Status: Equatable {
      case sending
      case failed
    }

    let id: UUID
    let note: Note
    var status: Status
  }

  struct MessageDaySection: Identifiable {
    let date: Date
    let messages: [Note]

    var id: Date { date }

    var title: String {
      let isCurrentYear = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
      let formatter = isCurrentYear ? Self.monthDayFormatter : Self.yearMonthDayFormatter
      return formatter.string(from: date)
    }

    private static let monthDayFormatter = makeFormatter("M월 d일 (E)")
    private static let yearMonthDayFormatter = makeFormatter("yyyy년 M월 d일 (E)")

    private static func makeFormatter(_ dateFormat: String) -> DateFormatter {
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "ko_KR")
      formatter.calendar = Calendar(identifier: .gregorian)
      formatter.dateFormat = dateFormat
      return formatter
    }
  }

  private(set) var messages: [Note] = []
  private(set) var pendingMessages: [PendingMessage] = []
  private(set) var isLoadingMessages = true
  var messageText = ""
  var messageSearchText = ""
  private(set) var persistenceError: String?
  private var imageAnalyses: [Note.ID: NoteImageAnalysisResult] = [:]
  private(set) var linkPreviews: [Note.ID: NoteLinkPreviewResult] = [:]
  private(set) var voiceMemoStates: [Note.ID: VoiceMemoState] = [:]
  private(set) var fileDownloadStates: [Note.ID: FileDownloadState] = [:]
  private(set) var fileSendFailedIds: Set<Note.ID> = []
  private(set) var fileTransferURLs: [Note.ID: URL] = [:]
  /// 이번 실행 중 파일 앱에 저장한 음성 메모입니다. 같은 메모를 또 저장하지 않게 저장 버튼을 막는 데 씁니다 (#144).
  /// 저장한 파일은 사용자가 파일 앱에서 지울 수 있어 앱이 계속 확인할 수 없으므로, 앱을 다시 열면 다시 저장할 수 있습니다.
  private(set) var savedVoiceMemoIDs: Set<Note.ID> = []
  @ObservationIgnored private var fileDownloadPollTasks: [Note.ID: Task<Void, Never>] = [:]
  /// 이 화면에서 미리보기를 이미 요청한 노트입니다. 실패한 노트는 다음에 채팅을 열 때 다시 시도합니다.
  @ObservationIgnored private var requestedLinkPreviewNoteIds: Set<Note.ID> = []
  /// 채팅을 열 때 미리보기가 없는 링크를 하나씩 가져오는 작업입니다. 테스트는 이 작업이 끝나기를 기다립니다.
  @ObservationIgnored private(set) var linkPreviewBackfillTask: Task<Void, Never>?

  let contact: Contact
  private let repository: any NoteRepository
  private let imageAnalyzer: any NoteImageAnalyzing
  private let imageAnalysisRepository: any NoteImageAnalysisRepository
  private let linkPreviewFetcher: any NoteLinkPreviewFetching
  private let linkPreviewRepository: any NoteLinkPreviewRepository
  private let labelTranslator: any LabelTranslating
  private let voiceTranscriber: any NoteVoiceTranscribing
  private let voiceTranscriptRepository: any NoteVoiceTranscriptRepository
  private let analytics: any AnalyticsTracking
  private let logger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "Syno",
    category: "ChatViewModel"
  )

  init(
    contact: Contact,
    repository: any NoteRepository,
    imageAnalyzer: any NoteImageAnalyzing,
    imageAnalysisRepository: any NoteImageAnalysisRepository,
    linkPreviewFetcher: any NoteLinkPreviewFetching = NoopNoteLinkPreviewFetcher(),
    linkPreviewRepository: any NoteLinkPreviewRepository = NoopNoteLinkPreviewRepository(),
    labelTranslator: any LabelTranslating,
    voiceTranscriber: any NoteVoiceTranscribing,
    voiceTranscriptRepository: any NoteVoiceTranscriptRepository,
    analytics: any AnalyticsTracking = NoopAnalyticsTracking()
  ) {
    self.contact = contact
    self.repository = repository
    self.imageAnalyzer = imageAnalyzer
    self.imageAnalysisRepository = imageAnalysisRepository
    self.linkPreviewFetcher = linkPreviewFetcher
    self.linkPreviewRepository = linkPreviewRepository
    self.labelTranslator = labelTranslator
    self.voiceTranscriber = voiceTranscriber
    self.voiceTranscriptRepository = voiceTranscriptRepository
    self.analytics = analytics
  }

  var canSend: Bool {
    !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var messageSearchResults: [Note] {
    let searchText = messageSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !searchText.isEmpty else {
      return []
    }
    return messages.filter { matches($0, searchText: searchText) }
  }

  /// 노트 본문과 사진 OCR/라벨을 대상으로 검색어 일치 여부를 반환합니다.
  func matches(_ note: Note, searchText: String) -> Bool {
    searchableText(for: note, analysis: imageAnalyses[note.id])
      .localizedStandardContains(searchText)
  }

  /// 같은 날짜에 작성된 메시지를 하나의 섹션으로 묶어 시간순으로 반환합니다.
  var messageSections: [MessageDaySection] {
    let calendar = Calendar.current
    let groupedMessages = Dictionary(grouping: messages) { message in
      calendar.startOfDay(for: message.createdAt)
    }

    return groupedMessages
      .map { date, messages in
        MessageDaySection(
          date: date,
          messages: messages.sorted { $0.createdAt < $1.createdAt }
        )
      }
      .sorted { $0.date < $1.date }
  }

  func loadMessages() async {
    let loadedMessages: [Note]
    do {
      loadedMessages = try repository.fetch(contactId: contact.id)
    } catch {
      isLoadingMessages = false
      handle(error)
      return
    }

    // 링크 카드와 STT 결과는 말풍선 높이를 바꾼다. 메시지를 먼저 보여주고 나중에 붙이면
    // 처음 잡은 맨 아래 위치가 위로 밀리므로, 캐시를 먼저 읽고 메시지와 한 번에 반영한다.
    let messageIds = Set(loadedMessages.map(\.id))
    var loadedImageAnalyses: [Note.ID: NoteImageAnalysisResult] = [:]
    var loadedLinkPreviews: [Note.ID: NoteLinkPreviewResult] = [:]
    var loadedVoiceMemoStates: [Note.ID: VoiceMemoState] = [:]
    var didLoadCaches = true
    do {
      loadedImageAnalyses = try await imageAnalysisRepository.fetchAll()
        .filter { messageIds.contains($0.key) }
      loadedLinkPreviews = try await linkPreviewRepository.fetchAll()
        .filter { messageIds.contains($0.key) }
      let transcripts = try await voiceTranscriptRepository.fetchAll()
      loadedVoiceMemoStates = Dictionary(
        loadedMessages.compactMap { note in
          guard note.voiceMemoData != nil, let transcript = transcripts[note.id] else { return nil }
          return (note.id, .transcribed(transcript))
        },
        uniquingKeysWith: { first, _ in first }
      )
    } catch {
      loadedImageAnalyses = [:]
      loadedLinkPreviews = [:]
      loadedVoiceMemoStates = [:]
      didLoadCaches = false
      logger.debug(
        "Image analysis cache unavailable: \(error.localizedDescription, privacy: .public)"
      )
    }

    messages = loadedMessages
    imageAnalyses = loadedImageAnalyses
    linkPreviews = loadedLinkPreviews
    voiceMemoStates = loadedVoiceMemoStates
    persistenceError = nil
    isLoadingMessages = false

    // 공유 확장으로 저장했거나 보낼 때 미리보기를 못 가져온 링크는 여기서 가져온다.
    // 캐시를 못 읽었으면 저장된 미리보기까지 다시 요청하게 되므로 이번에는 건너뛴다.
    if didLoadCaches {
      startLinkPreviewBackfill()
    }

    for note in messages
      where note.fileName != nil
      && note.fileData == nil
      // 이미 실패로 끝난 다운로드는 여기서 자동으로 다시 돌리지 않습니다 — 파일이 여러 개 대기 중일 때
      // 서로 다른 파일의 폴링 루프가 각자 loadMessages()를 호출하면서 방금 실패한 파일을
      // 다시 .checking으로 되돌려, 실패↔재시도가 무한 반복되고 토스트도 계속 뜨는 문제가 있었습니다.
      // 실패한 파일은 retryFileDownload(for:)로 사용자가 직접 재시도할 때만 다시 시작합니다.
      && fileDownloadStates[note.id] == nil
      && fileDownloadPollTasks[note.id] == nil {
      startPollingFileDownload(for: note)
    }

    prepareFileTransferURLsIfNeeded()
  }

  func sendMessage() {
    let trimmedText = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedText.isEmpty else {
      return
    }

    let note = makeNote(content: trimmedText)
    enqueueMessage(note)
    messageText = ""
  }

  func retryPendingMessage(id: PendingMessage.ID) {
    guard let index = pendingMessages.firstIndex(where: { $0.id == id }) else {
      return
    }

    pendingMessages[index].status = .sending
    persistPendingMessage(id: id)
  }

  @discardableResult
  func deleteMessage(id: Note.ID) -> Bool {
    deleteMessages(ids: [id])
  }

  @discardableResult
  func deleteMessages(ids: Set<Note.ID>) -> Bool {
    let notesByID = Dictionary(messages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var deletedIds: Set<Note.ID> = []
    var didFail = false

    for id in ids {
      do {
        try repository.delete(id: id)
        deletedIds.insert(id)
        if let note = notesByID[id] {
          trackNoteEvent(AnalyticsEvent.noteDeleted, note: note)
        }
      } catch {
        didFail = true
      }
    }

    messages.removeAll { deletedIds.contains($0.id) }
    for id in deletedIds {
      imageAnalyses[id] = nil
      linkPreviews[id] = nil
      voiceMemoStates[id] = nil
      fileDownloadPollTasks[id]?.cancel()
      fileDownloadPollTasks[id] = nil
      fileDownloadStates[id] = nil
      fileSendFailedIds.remove(id)
      fileTransferURLs[id] = nil
      savedVoiceMemoIDs.remove(id)
      FileTransferURL.removeTemporaryFile(for: id)
    }

    guard !didFail else {
      return false
    }
    persistenceError = nil
    return true
  }

  /// 이미 줄여 둔 사진(JPEG)들을 보냅니다. 2장 이상이면 같은 묶음 id를 붙여 채팅에서 한 말풍선으로 보이게 합니다.
  /// 모든 사진을 먼저 저장해 한 번에 보이게 하고, 시간이 걸리는 이미지 분석은 저장 뒤에 순서대로 합니다.
  /// 저장하지 못한 사진이 있으면 마지막에 장수를 오류로 알립니다(뒤 사진의 저장 성공이 오류를 지우지 않도록 마지막에 설정).
  func sendImages(_ imageDatas: [Data]) async {
    let groupId = imageDatas.count > 1 ? UUID() : nil
    var sentPhotos: [(note: Note, imageData: Data)] = []
    var failedCount = 0

    for imageData in imageDatas {
      let note = makeNote(content: "사진", imageData: imageData, photoGroupId: groupId)
      guard save(note) else {
        failedCount += 1
        continue
      }
      trackNoteEvent(AnalyticsEvent.noteSent, note: note)
      sentPhotos.append((note, imageData))
    }

    if failedCount > 0 {
      persistenceError = "사진 \(failedCount)장을 저장하지 못했습니다."
    }

    for photo in sentPhotos {
      await analyzeImage(imageData: photo.imageData, for: photo.note)
    }
  }

  /// 원본 데이터를 받아 줄인 뒤 보냅니다. 화면에서는 `PhotoPreparer`로 미리 줄인 데이터를 `sendImages`로 보냅니다.
  func sendImageData(_ rawImageData: Data) async {
    guard let imageData = Self.compressedImageData(from: rawImageData) else {
      return
    }
    await sendImages([imageData])
  }

  private func analyzeImage(imageData: Data, for note: Note) async {
    do {
      let result = try await imageAnalyzer.analyze(imageData: imageData)
      try await imageAnalysisRepository.save(
        noteId: note.id,
        result: result,
        analyzedAt: Date()
      )
      imageAnalyses[note.id] = result
    } catch {
      logger.debug(
        "Image analysis skipped for note \(note.id): \(error.localizedDescription, privacy: .public)"
      )
    }
  }

  func sendVoiceMemo(audioData: Data, duration: TimeInterval, waveform: [Float], title: String? = nil) async {
    let note = makeNote(content: title ?? "무제-\(nextVoiceMemoNumber())", voiceMemoData: audioData, voiceMemoDuration: duration, voiceMemoWaveform: waveform)
    guard save(note) else { messages.append(note); voiceMemoStates[note.id] = .sendFailed; return }
    trackNoteEvent(AnalyticsEvent.noteSent, note: note)
    await transcribe(note)
  }

  /// 아이폰 음성 메모 앱 등에서 가져온 오디오 파일을 음성 메모로 보냅니다. 파일 이름을 제목으로 씁니다.
  func sendVoiceMemoFile(url: URL) async {
    // 큰 오디오 파일을 읽고 파형을 계산하는 동안 UI가 멈추지 않게 백그라운드에서 처리합니다.
    let prepared = await Task.detached(priority: .utility) { () -> (data: Data, duration: TimeInterval, waveform: [Float])? in
      guard
        let data = try? Data(contentsOf: url),
        let player = try? AVAudioPlayer(data: data),
        player.duration > 0
      else {
        return nil
      }

      let waveform = VoiceRecorder.waveform(
        fromAudioFileAt: url,
        bucketCount: VoiceRecorder.waveformBucketCount
      )
      return (data, player.duration, waveform)
    }.value

    guard let prepared else {
      persistenceError = "음성 파일을 읽지 못했습니다. 다시 시도해주세요."
      return
    }

    let title = url.deletingPathExtension().lastPathComponent
    await sendVoiceMemo(
      audioData: prepared.data,
      duration: prepared.duration,
      waveform: prepared.waveform,
      title: title.isEmpty ? nil : title
    )
  }

  func sendFile(url: URL) async {
    // ChatViewModel은 @MainActor라서 Data(contentsOf:)를 그대로 부르면 큰 파일 읽는 동안
    // 메인 스레드(=UI)가 멈춥니다. 백그라운드에서 읽고 결과만 받아옵니다.
    let data = await Task.detached(priority: .utility) {
      try? Data(contentsOf: url)
    }.value

    guard let data else {
      persistenceError = "파일을 읽지 못했습니다. 다시 시도해주세요."
      return
    }

    let note = makeNote(
      content: url.lastPathComponent,
      fileData: data,
      fileName: url.lastPathComponent,
      fileSize: data.count
    )
    guard save(note) else {
      messages.append(note)
      fileSendFailedIds.insert(note.id)
      return
    }
    trackNoteEvent(AnalyticsEvent.noteSent, note: note)
    prepareFileTransferURLsIfNeeded()
  }

  func retrySendFile(for note: Note) {
    guard note.fileName != nil else { return }
    do {
      try repository.save(note)
      fileSendFailedIds.remove(note.id)
      trackNoteEvent(AnalyticsEvent.noteSent, note: note)
    } catch {
      fileSendFailedIds.insert(note.id)
    }
  }

  func retryFileDownload(for note: Note) {
    guard note.fileName != nil, note.fileData == nil else { return }
    startPollingFileDownload(for: note)
  }

  func retryTranscription(for note: Note) async {
    await transcribe(note)
  }

  func retrySend(for note: Note) async {
    guard note.voiceMemoData != nil else { return }
    do {
      try repository.save(note)
      voiceMemoStates[note.id] = .transcribing
      await transcribe(note)
    } catch { voiceMemoStates[note.id] = .sendFailed }
  }

  private static func isDefaultVoiceMemoTitle(_ content: String) -> Bool {
    content.range(of: #"^무제-\d+$"#, options: .regularExpression) != nil
  }

  private func transcribe(_ note: Note) async {
    guard let audioData = note.voiceMemoData else { return }
    voiceMemoStates[note.id] = .transcribing
    do {
      let result = try await voiceTranscriber.transcribe(audioData: audioData)
      try await voiceTranscriptRepository.save(noteId: note.id, result: result, transcribedAt: Date())
      voiceMemoStates[note.id] = .transcribed(result)
      // 파일 이름 등 직접 정한 제목은 지키고, 자동으로 붙은 "무제-N"일 때만 전사 첫 줄로 바꾼다.
      if Self.isDefaultVoiceMemoTitle(note.content), let firstLine = result.text.split(separator: "\n").first {
        update(note: note, content: String(firstLine))
      }
    } catch {
      let nsError = error as NSError
      logger.error(
        "Voice transcription failed for note \(note.id): \(nsError.domain, privacy: .public) code=\(nsError.code) \(nsError.localizedDescription, privacy: .public)"
      )
      voiceMemoStates[note.id] = .transcriptFailed
    }
  }

  func clearPersistenceError() {
    persistenceError = nil
  }

  private func makeNote(content: String, imageData: Data? = nil, voiceMemoData: Data? = nil, voiceMemoDuration: TimeInterval? = nil, voiceMemoWaveform: [Float]? = nil, fileData: Data? = nil, fileName: String? = nil, fileSize: Int? = nil, photoGroupId: UUID? = nil) -> Note {
    Note(
      contactId: contact.id,
      contactName: contact.name,
      content: content,
      imageData: imageData,
      voiceMemoData: voiceMemoData,
      voiceMemoDuration: voiceMemoDuration,
      voiceMemoWaveform: voiceMemoWaveform,
      fileData: fileData,
      fileName: fileName,
      fileSize: fileSize,
      profileImageData: contact.profileImageData,
      photoGroupId: photoGroupId
    )
  }

  private func update(note: Note, content: String) {
    var updated = note
    updated.content = content
    do {
      try repository.save(updated)
      if let index = messages.firstIndex(where: { $0.id == note.id }) { messages[index] = updated }
    } catch { handle(error) }
  }

  private func startPollingFileDownload(for note: Note) {
    fileDownloadPollTasks[note.id]?.cancel()
    fileDownloadStates[note.id] = .checking

    fileDownloadPollTasks[note.id] = Task { @MainActor [weak self] in
      guard let self else { return }
      for _ in 0..<10 {
        try? await Task.sleep(for: .seconds(3))
        guard !Task.isCancelled else { return }
        await loadMessages()
        guard let refreshed = messages.first(where: { $0.id == note.id }) else {
          fileDownloadPollTasks[note.id] = nil
          fileDownloadStates[note.id] = nil
          return
        }
        if refreshed.fileData != nil {
          fileDownloadPollTasks[note.id] = nil
          fileDownloadStates[note.id] = nil
          return
        }
      }
      fileDownloadPollTasks[note.id] = nil
      fileDownloadStates[note.id] = .failed
    }
  }

  /// fileData가 있는데 아직 공유/미리보기용 임시 파일 URL을 안 만든 노트에 대해 백그라운드로 준비합니다.
  /// (View에서 body 평가 중에 직접 디스크에 쓰지 않도록, 결과를 여기 캐시에 담아두고 View는 읽기만 합니다.)
  private func prepareFileTransferURLsIfNeeded() {
    for note in messages where note.fileData != nil && fileTransferURLs[note.id] == nil {
      Task { [weak self] in
        guard let url = await FileTransferURL.prepare(for: note) else { return }
        self?.fileTransferURLs[note.id] = url
      }
    }
  }

  func markVoiceMemosSaved(_ ids: Set<Note.ID>) {
    savedVoiceMemoIDs.formUnion(ids)
  }

  /// 음성 메모 공유에 쓰는 항목입니다. 오디오 대신 변환 텍스트를 공유합니다 (#144).
  /// 글은 공유할 앱을 고른 순간에 이어 붙이므로, 선택을 바꿀 때마다 긴 글을 다시 만들지 않습니다.
  func voiceMemoShareItem(for notes: [Note]) -> VoiceMemoShareItem {
    VoiceMemoShareItem(entries: notes.map { note in
      VoiceMemoShareEntry(title: note.content, transcript: voiceMemoTranscript(for: note.id))
    })
  }

  /// 변환이 끝난 음성 메모의 텍스트입니다. 아직 변환하지 않았거나 실패했으면 nil입니다.
  func voiceMemoTranscript(for noteID: Note.ID) -> String? {
    guard case let .transcribed(result) = voiceMemoStates[noteID] else { return nil }
    return result.text
  }

  /// 파일·음성 말풍선을 파일 앱에 저장할 임시 파일입니다. 저장하는 순간에 만듭니다 (#152).
  /// 길게 누른 시점이 아니라 지금 채팅에 있는 메모로 만들고, 만드는 동안 메모가 지워졌으면 nil입니다.
  func fileAppExportURL(for noteID: Note.ID) async -> FileAppExportResult {
    guard let note = messages.first(where: { $0.id == noteID }) else { return .removed }
    let url: URL?
    if note.voiceMemoData != nil {
      url = await voiceMemoTransferURLs(for: [noteID])?.first
    } else {
      url = await FileTransferURL.prepare(for: note)
    }
    guard containsMessage(noteID) else {
      // 만드는 동안 지워졌으면 방금 만든 임시 파일도 지운다(쓰기와 같은 줄에서 실행돼 쓰기 뒤에 지워진다).
      FileTransferURL.removeTemporaryFile(for: noteID)
      return .removed
    }
    return url.map(FileAppExportResult.ready) ?? .failed
  }

  /// 음성 메모를 파일 앱 저장용 임시 파일로 씁니다. 저장하는 순간에 부르므로 전사로 바뀐 최신 제목이 파일 이름이 됩니다.
  /// 하나라도 준비하지 못하면 nil입니다 (#144).
  /// 파일을 만드는 동안 전사가 끝나 제목이 바뀌면, 바뀐 제목으로 한 번 더 만듭니다.
  func voiceMemoTransferURLs(for ids: [Note.ID]) async -> [URL]? {
    for _ in 0..<2 {
      var urls: [URL] = []
      for id in ids {
        guard let name = voiceMemoFileName(for: id), let data = messages.first(where: { $0.id == id })?.voiceMemoData else {
          return nil
        }
        guard let url = await FileTransferURL.prepare(data: data, name: name, noteID: id) else { return nil }
        urls.append(url)
      }
      let isUpToDate = zip(ids, urls).allSatisfy { id, url in url.lastPathComponent == voiceMemoFileName(for: id) }
      if isUpToDate { return urls }
    }
    return nil
  }

  private func voiceMemoFileName(for id: Note.ID) -> String? {
    guard let note = messages.first(where: { $0.id == id }), let data = note.voiceMemoData else { return nil }
    return VoiceMemoExport.fileName(title: note.content, audioData: data)
  }

  private func nextVoiceMemoNumber() -> Int {
    messages.filter { $0.voiceMemoData != nil }.count + 1
  }

  private func searchableText(
    for note: Note,
    analysis: NoteImageAnalysisResult?
  ) -> String {
    var components = [note.content]
    if note.imageData != nil, let analysis {
      components.append(
        contentsOf: labelTranslator.searchTerms(for: analysis.labels)
      )
      components.append(analysis.ocrText)
    }
    return components
      .filter { !$0.isEmpty }
      .joined(separator: "\n")
  }

  private func enqueueMessage(_ note: Note) {
    let pendingMessage = PendingMessage(id: UUID(), note: note, status: .sending)
    pendingMessages.append(pendingMessage)

    Task { @MainActor in
      persistPendingMessage(id: pendingMessage.id)
    }
  }

  private func fetchLinkPreviewIfNeeded(for note: Note) {
    guard let url = firstURL(in: note.content),
          requestedLinkPreviewNoteIds.insert(note.id).inserted
    else { return }

    Task { @MainActor in
      await fetchAndStoreLinkPreview(noteId: note.id, url: url)
    }
  }

  /// 미리보기가 없는 링크 노트의 미리보기를 한 번에 몰아 요청하지 않고 하나씩 가져옵니다.
  private func startLinkPreviewBackfill() {
    let targets: [(noteId: Note.ID, url: URL)] = messages.compactMap { note in
      guard linkPreviews[note.id] == nil,
            let url = firstURL(in: note.content),
            requestedLinkPreviewNoteIds.insert(note.id).inserted
      else { return nil }
      return (note.id, url)
    }
    guard !targets.isEmpty else { return }

    let previousTask = linkPreviewBackfillTask
    linkPreviewBackfillTask = Task { @MainActor in
      await previousTask?.value
      for target in targets {
        await fetchAndStoreLinkPreview(noteId: target.noteId, url: target.url)
      }
    }
  }

  private func fetchAndStoreLinkPreview(noteId: Note.ID, url: URL) async {
    // 기다리는 동안이나 요청 중에 삭제된 노트의 미리보기를 저장하면, 삭제로 지운 캐시가 되살아난다.
    guard containsMessage(noteId) else { return }
    do {
      let result = try await linkPreviewFetcher.fetchPreview(for: url)
      guard containsMessage(noteId) else { return }
      try await linkPreviewRepository.save(noteId: noteId, result: result, fetchedAt: Date())
      guard containsMessage(noteId) else { return }
      linkPreviews[noteId] = result
    } catch {
      logger.debug("Link preview unavailable: \(error.localizedDescription, privacy: .public)")
    }
  }

  private func containsMessage(_ id: Note.ID) -> Bool {
    messages.contains { $0.id == id }
  }

  private func firstURL(in text: String) -> URL? {
    LinkPreviewURL.previewURL(in: text)
  }

  private func persistPendingMessage(id: PendingMessage.ID) {
    guard let index = pendingMessages.firstIndex(where: { $0.id == id }) else {
      return
    }

    let note = pendingMessages[index].note
    do {
      try repository.save(note)
      messages.append(note)
      fetchLinkPreviewIfNeeded(for: note)
      trackNoteEvent(AnalyticsEvent.noteSent, note: note)
      pendingMessages.removeAll { $0.id == id }
      persistenceError = nil
    } catch {
      pendingMessages[index].status = .failed
    }
  }

  @discardableResult
  private func save(_ note: Note, onSuccess: () -> Void = {}) -> Bool {
    do {
      try repository.save(note)
      messages.append(note)
      fetchLinkPreviewIfNeeded(for: note)
      onSuccess()
      persistenceError = nil
      return true
    } catch {
      handle(error)
      return false
    }
  }

  private nonisolated static func compressedImageData(
    from data: Data,
    maxDimension: CGFloat = 1600
  ) -> Data? {
    guard let image = UIImage(data: data) else {
      return nil
    }

    let scale = min(1, maxDimension / max(image.size.width, image.size.height))
    let targetSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let resizedImage = UIGraphicsImageRenderer(size: targetSize).image { _ in
      image.draw(in: CGRect(origin: .zero, size: targetSize))
    }
    return resizedImage.jpegData(compressionQuality: 0.8)
  }

  private func trackNoteEvent(_ event: String, note: Note) {
    analytics.track(
      event,
      properties: [
        AnalyticsEvent.Property.contentType: contentType(for: note).rawValue
      ]
    )
  }

  private func contentType(for note: Note) -> AnalyticsEvent.ContentType {
    if note.imageData != nil { return .photo }
    if note.voiceMemoData != nil { return .voice }
    if note.fileName != nil { return .file }
    if linkPreviews[note.id] != nil { return .link }
    return .text
  }

  private func handle(_ error: Error) {
    persistenceError = "메모를 저장하거나 불러오지 못했습니다. 다시 시도해주세요."
  }
}

/// 파일 앱 저장용 임시 파일 준비 결과입니다 (#152).
enum FileAppExportResult: Equatable {
  case ready(URL)
  /// 준비하는 동안 메모가 지워졌습니다. 아무것도 띄우지 않습니다.
  case removed
  case failed
}
