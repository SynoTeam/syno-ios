import UIKit
import XCTest
@testable import Syno

/// 채팅 화면의 사진 분석, 메시지 검색, 날짜 묶음, 전송 실패 재시도, 링크 미리보기 반영 순서 규칙입니다 (#18, #34, #116).
final class ChatViewModelTests: XCTestCase {
  @MainActor
  func testImageAnalysisFailureDoesNotUndoSavedImageNote() async throws {
    let noteRepository = NoteRepositorySpy()
    let analysisRepository = ImageAnalysisRepositorySpy()
    let viewModel = ChatViewModel(
      contact: Contact(name: "홍길동", role: "", company: ""),
      repository: noteRepository,
      imageAnalyzer: FailingImageAnalyzer(),
      imageAnalysisRepository: analysisRepository,
      labelTranslator: StaticLabelDictionary(translations: [:]),
      voiceTranscriber: UnusedVoiceTranscriberStub(),
      voiceTranscriptRepository: EmptyVoiceTranscriptRepositoryStub()
    )
    let imageData = try XCTUnwrap(
      UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
        .image { context in
          UIColor.red.setFill()
          context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        .jpegData(compressionQuality: 1)
    )

    await viewModel.sendImageData(imageData)

    XCTAssertEqual(noteRepository.savedNotes.count, 1)
    XCTAssertEqual(noteRepository.savedNotes.first?.content, "사진")
    XCTAssertNotNil(noteRepository.savedNotes.first?.imageData)
    XCTAssertEqual(viewModel.messages.count, 1)
    XCTAssertNil(viewModel.persistenceError)
    let analysisSaveCount = await analysisRepository.saveCount
    XCTAssertEqual(analysisSaveCount, 0)
  }

  @MainActor
  func testMessageSearchIncludesCachedImageLabelsAndOCR() async throws {
    let contact = Contact(name: "홍길동", role: "", company: "")
    let note = Note(
      contactId: contact.id,
      contactName: contact.name,
      content: "사진",
      imageData: Data([0x01])
    )
    let noteRepository = NoteRepositorySpy()
    try noteRepository.save(note)
    let analysisRepository = ImageAnalysisRepositorySpy(
      analyses: [
        note.id: NoteImageAnalysisResult(
          labels: ["animal", "cat", "feline"],
          ocrText: "INVOICE 2026"
        )
      ]
    )
    let viewModel = ChatViewModel(
      contact: contact,
      repository: noteRepository,
      imageAnalyzer: FailingImageAnalyzer(),
      imageAnalysisRepository: analysisRepository,
      labelTranslator: StaticLabelDictionary(
        translations: ["cat": "고양이"]
      ),
      voiceTranscriber: UnusedVoiceTranscriberStub(),
      voiceTranscriptRepository: EmptyVoiceTranscriptRepositoryStub()
    )

    await viewModel.loadMessages()
    viewModel.messageSearchText = "cat"

    XCTAssertEqual(viewModel.messageSearchResults.map(\.id), [note.id])
    viewModel.messageSearchText = "고양이"
    XCTAssertEqual(viewModel.messageSearchResults.map(\.id), [note.id])
    viewModel.messageSearchText = "invoice"
    XCTAssertEqual(viewModel.messageSearchResults.map(\.id), [note.id])
    viewModel.messageSearchText = "냉장고"
    XCTAssertTrue(viewModel.messageSearchResults.isEmpty)
  }

  @MainActor
  func testMessageSectionsGroupsMessagesByCalendarDayInChronologicalOrder() async throws {
    let contact = Contact(name: "홍길동", role: "", company: "")
    let calendar = Calendar(identifier: .gregorian)
    let firstDate = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: 9)))
    let secondDate = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: 18)))
    let thirdDate = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 16, hour: 9)))
    let noteRepository = NoteRepositorySpy()
    try noteRepository.save(Note(contactId: contact.id, contactName: contact.name, content: "저녁", createdAt: secondDate))
    try noteRepository.save(Note(contactId: contact.id, contactName: contact.name, content: "다음 날", createdAt: thirdDate))
    try noteRepository.save(Note(contactId: contact.id, contactName: contact.name, content: "아침", createdAt: firstDate))
    let viewModel = ChatViewModel(
      contact: contact,
      repository: noteRepository,
      imageAnalyzer: FailingImageAnalyzer(),
      imageAnalysisRepository: ImageAnalysisRepositorySpy(),
      labelTranslator: StaticLabelDictionary(translations: [:]),
      voiceTranscriber: UnusedVoiceTranscriberStub(),
      voiceTranscriptRepository: EmptyVoiceTranscriptRepositoryStub()
    )

    await viewModel.loadMessages()

    XCTAssertEqual(viewModel.messageSections.count, 2)
    XCTAssertEqual(viewModel.messageSections.first?.messages.map(\.content), ["아침", "저녁"])
    XCTAssertEqual(viewModel.messageSections.last?.messages.map(\.content), ["다음 날"])
    XCTAssertEqual(viewModel.messageSections.first?.title, "10월 15일 (목)")
  }

  @MainActor
  func testFailedMessageRemainsInlineAndCanBeRetried() async throws {
    let contact = Contact(name: "홍길동", role: "", company: "")
    let noteRepository = RetriableNoteRepositorySpy(shouldFailSaving: true)
    let viewModel = ChatViewModel(
      contact: contact,
      repository: noteRepository,
      imageAnalyzer: FailingImageAnalyzer(),
      imageAnalysisRepository: ImageAnalysisRepositorySpy(),
      labelTranslator: StaticLabelDictionary(translations: [:]),
      voiceTranscriber: UnusedVoiceTranscriberStub(),
      voiceTranscriptRepository: EmptyVoiceTranscriptRepositoryStub()
    )
    viewModel.messageText = "전송 실패 메시지"

    viewModel.sendMessage()
    await Task.yield()

    XCTAssertEqual(viewModel.messages.count, 0)
    XCTAssertEqual(viewModel.pendingMessages.count, 1)
    XCTAssertEqual(viewModel.pendingMessages.first?.note.content, "전송 실패 메시지")
    XCTAssertEqual(viewModel.pendingMessages.first?.status, .failed)

    noteRepository.shouldFailSaving = false
    viewModel.retryPendingMessage(id: try XCTUnwrap(viewModel.pendingMessages.first?.id))

    XCTAssertTrue(viewModel.pendingMessages.isEmpty)
    XCTAssertEqual(viewModel.messages.map(\.content), ["전송 실패 메시지"])
  }

  /// 링크 카드처럼 말풍선 높이를 바꾸는 캐시가 메시지보다 늦게 붙으면 처음 잡은 맨 아래 위치가 밀린다.
  @MainActor
  func testLoadMessagesPublishesMessagesOnlyAfterLinkPreviewsAreLoaded() async throws {
    let contact = Contact(name: "홍길동", role: "", company: "")
    let note = Note(contactId: contact.id, contactName: contact.name, content: "https://example.com")
    let noteRepository = NoteRepositorySpy()
    try noteRepository.save(note)
    let preview = NoteLinkPreviewResult(
      title: "Example",
      imageURL: nil,
      siteURL: try XCTUnwrap(URL(string: "https://example.com"))
    )
    let linkPreviewRepository = LinkPreviewRepositoryProbe(previews: [note.id: preview])
    let viewModel = ChatViewModel(
      contact: contact,
      repository: noteRepository,
      imageAnalyzer: FailingImageAnalyzer(),
      imageAnalysisRepository: ImageAnalysisRepositorySpy(),
      linkPreviewRepository: linkPreviewRepository,
      labelTranslator: StaticLabelDictionary(translations: [:]),
      voiceTranscriber: UnusedVoiceTranscriberStub(),
      voiceTranscriptRepository: EmptyVoiceTranscriptRepositoryStub()
    )
    linkPreviewRepository.viewModel = viewModel

    await viewModel.loadMessages()

    XCTAssertEqual(linkPreviewRepository.messageCountAtFetch, 0)
    XCTAssertEqual(viewModel.messages.map(\.id), [note.id])
    XCTAssertEqual(viewModel.linkPreviews[note.id], preview)
  }
}

/// 링크 미리보기를 읽는 시점에 화면에 이미 메시지가 반영되어 있었는지 기록합니다.
@MainActor
private final class LinkPreviewRepositoryProbe: NoteLinkPreviewRepository {
  weak var viewModel: ChatViewModel?
  private(set) var messageCountAtFetch: Int?
  private let previews: [Note.ID: NoteLinkPreviewResult]

  init(previews: [Note.ID: NoteLinkPreviewResult]) {
    self.previews = previews
  }

  func fetch(noteId: Note.ID) async throws -> NoteLinkPreviewResult? {
    previews[noteId]
  }

  func fetchAll() async throws -> [Note.ID: NoteLinkPreviewResult] {
    messageCountAtFetch = viewModel?.messages.count
    return previews
  }

  func save(noteId: Note.ID, result: NoteLinkPreviewResult, fetchedAt: Date) async throws {}
}

@MainActor
private final class NoteRepositorySpy: NoteRepository {
  private(set) var savedNotes: [Note] = []

  func fetch(contactId: UUID?) throws -> [Note] {
    savedNotes.filter { $0.contactId == contactId }
  }

  func fetchAll() throws -> [Note] {
    savedNotes.sorted { $0.createdAt > $1.createdAt }
  }

  func save(_ note: Note) throws {
    savedNotes.append(note)
  }

  func delete(id: Note.ID) throws {
    savedNotes.removeAll { $0.id == id }
  }

  func deleteAll(contactIds: [UUID]) throws {
    savedNotes.removeAll { note in
      note.contactId.map(contactIds.contains) ?? false
    }
  }
}

@MainActor
private final class RetriableNoteRepositorySpy: NoteRepository {
  var shouldFailSaving: Bool
  private(set) var savedNotes: [Note] = []

  init(shouldFailSaving: Bool) {
    self.shouldFailSaving = shouldFailSaving
  }

  func fetch(contactId: UUID?) throws -> [Note] {
    savedNotes.filter { $0.contactId == contactId }
  }

  func fetchAll() throws -> [Note] {
    savedNotes.sorted { $0.createdAt > $1.createdAt }
  }

  func save(_ note: Note) throws {
    if shouldFailSaving {
      throw TestError.saveFailed
    }
    savedNotes.append(note)
  }

  func delete(id: Note.ID) throws {
    savedNotes.removeAll { $0.id == id }
  }

  func deleteAll(contactIds: [UUID]) throws {
    savedNotes.removeAll { note in
      note.contactId.map(contactIds.contains) ?? false
    }
  }
}

private struct FailingImageAnalyzer: NoteImageAnalyzing {
  func analyze(imageData: Data) async throws -> NoteImageAnalysisResult {
    throw TestError.analysisFailed
  }
}

private actor ImageAnalysisRepositorySpy: NoteImageAnalysisRepository {
  private(set) var saveCount = 0
  private var analyses: [Note.ID: NoteImageAnalysisResult]

  init(analyses: [Note.ID: NoteImageAnalysisResult] = [:]) {
    self.analyses = analyses
  }

  func fetch(noteId: Note.ID) -> NoteImageAnalysisResult? {
    analyses[noteId]
  }

  func fetchAll() -> [Note.ID: NoteImageAnalysisResult] {
    analyses
  }

  func save(
    noteId: Note.ID,
    result: NoteImageAnalysisResult,
    analyzedAt: Date
  ) {
    saveCount += 1
    analyses[noteId] = result
  }
}

private enum TestError: Error {
  case analysisFailed
  case saveFailed
}
