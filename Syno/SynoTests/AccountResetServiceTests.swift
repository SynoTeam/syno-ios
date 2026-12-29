import SwiftData
import XCTest
@testable import Syno

/// 데이터 초기화, 임시 데이터 정리, 미디어 저장공간 관리 규칙입니다 (#28, #46, #74, #170, #176).
final class AccountResetServiceTests: XCTestCase {
  @MainActor
  func testClearTemporaryDataPreservesOriginalNotesAndAccountData() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    let note = StoredNote(
      id: UUID(),
      contactId: nil,
      contactName: "테스트",
      content: "원본 노트",
      imageData: Data(repeating: 1, count: 1_024),
      profileImageData: nil,
      isFavorite: false
    )
    context.insert(note)
    context.insert(UserProfile(familyName: "홍", givenName: "길동"))
    context.insert(StoredContactEmbedding(contactId: UUID(), contentFingerprint: "contact", vectorData: Data(), updatedAt: .now))
    context.insert(StoredNoteEmbedding(noteId: note.id, contentFingerprint: "note", vectorData: Data(), updatedAt: .now))
    context.insert(StoredNoteImageAnalysis(noteId: note.id, labels: ["document"], ocrText: "원본"))
    try context.save()

    try makeService(container).clearTemporaryData()

    XCTAssertEqual(try context.fetch(FetchDescriptor<StoredNote>()).count, 1)
    XCTAssertEqual(try context.fetch(FetchDescriptor<StoredNote>()).first?.imageData, note.imageData)
    XCTAssertEqual(try context.fetch(FetchDescriptor<UserProfile>()).count, 1)
    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredContactEmbedding>()).isEmpty)
    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredNoteEmbedding>()).isEmpty)
    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredNoteImageAnalysis>()).isEmpty)
  }

  @MainActor
  func testResetAllDataDeletesAccountAndOriginalData() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    context.insert(StoredContact(contact: Contact(name: "테스트", role: "", company: "")))
    context.insert(StoredGroup(name: "테스트 그룹", sortIndex: 0))
    context.insert(StoredNote(id: UUID(), contactId: nil, contactName: "", content: "노트", imageData: Data(), profileImageData: nil, isFavorite: false))
    context.insert(UserProfile(familyName: "홍", givenName: "길동"))
    context.insert(StoredContactEmbedding(contactId: UUID(), contentFingerprint: "contact", vectorData: Data(), updatedAt: .now))
    context.insert(StoredNoteEmbedding(noteId: UUID(), contentFingerprint: "note", vectorData: Data(), updatedAt: .now))
    context.insert(StoredNoteImageAnalysis(noteId: UUID(), labels: [], ocrText: ""))
    try context.save()

    try await makeService(container).resetAllData()

    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredContact>()).isEmpty)
    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredGroup>()).isEmpty)
    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredNote>()).isEmpty)
    XCTAssertTrue(try context.fetch(FetchDescriptor<UserProfile>()).isEmpty)
    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredContactEmbedding>()).isEmpty)
    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredNoteEmbedding>()).isEmpty)
    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredNoteImageAnalysis>()).isEmpty)
  }

  @MainActor
  func testNoteStorageUsageSumsOnlyOriginalNoteImageData() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    context.insert(StoredNote(id: UUID(), contactId: nil, contactName: "", content: "", imageData: Data(repeating: 0, count: 512), profileImageData: Data(repeating: 0, count: 100), isFavorite: false))
    context.insert(StoredNote(id: UUID(), contactId: nil, contactName: "", content: "", imageData: Data(repeating: 0, count: 256), profileImageData: nil, isFavorite: false))
    try context.save()

    XCTAssertEqual(try makeService(container).noteStorageUsage(), 768)
  }

  @MainActor
  func testMediaUsageByContactExcludesUnlinkedNotesAndGroupsByContact() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    let contact = Contact(name: "김테스트", role: "", company: "")
    context.insert(StoredContact(contact: contact))
    context.insert(StoredNote(id: UUID(), contactId: contact.id, contactName: contact.name, content: "", imageData: Data(repeating: 0, count: 512), profileImageData: nil, isFavorite: false))
    context.insert(StoredNote(id: UUID(), contactId: contact.id, contactName: contact.name, content: "", imageData: Data(repeating: 0, count: 256), profileImageData: nil, isFavorite: false))
    context.insert(StoredNote(id: UUID(), contactId: nil, contactName: "", content: "", imageData: Data(repeating: 0, count: 128), profileImageData: nil, isFavorite: false))
    try context.save()

    let usages = try makeService(container).mediaUsageByContact()

    XCTAssertEqual(usages.count, 1)
    XCTAssertEqual(usages.first?.contact.id, contact.id)
    XCTAssertEqual(usages.first?.bytes, 768)
  }

  @MainActor
  func testDeleteNoteMediaPreservesTextAndOnlyClearsTargetContact() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    let firstContact = Contact(name: "첫 번째", role: "", company: "")
    let secondContact = Contact(name: "두 번째", role: "", company: "")
    let firstNote = StoredNote(id: UUID(), contactId: firstContact.id, contactName: firstContact.name, content: "유지할 텍스트", imageData: Data(repeating: 0, count: 512), profileImageData: nil, isFavorite: false)
    let secondNote = StoredNote(id: UUID(), contactId: secondContact.id, contactName: secondContact.name, content: "다른 텍스트", imageData: Data(repeating: 0, count: 256), profileImageData: nil, isFavorite: false)
    context.insert(firstNote)
    context.insert(secondNote)
    try context.save()

    try makeService(container).deleteNoteMedia(forContactId: firstContact.id)

    let notes = try context.fetch(FetchDescriptor<StoredNote>())
    XCTAssertEqual(notes.first { $0.id == firstNote.id }?.content, "유지할 텍스트")
    XCTAssertNil(notes.first { $0.id == firstNote.id }?.imageData)
    XCTAssertEqual(notes.first { $0.id == secondNote.id }?.imageData?.count, 256)
  }

  /// 연락처별 미디어 삭제는 그 연락처 노트의 이미지 분석과, 분석이 들어간 검색 임베딩도 지운다 (#176).
  /// 음성 전사, 분석이 없던 노트의 임베딩, 다른 연락처의 분석은 남긴다.
  @MainActor
  func testDeleteNoteMediaDeletesImageAnalysisOfTargetContactOnly() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    let targetContactId = UUID()
    let targetNote = StoredNote(id: UUID(), contactId: targetContactId, contactName: "대상", content: "", imageData: Data([1]), profileImageData: nil, isFavorite: false)
    let otherNote = StoredNote(id: UUID(), contactId: UUID(), contactName: "다른", content: "", imageData: Data([2]), profileImageData: nil, isFavorite: false)
    let voiceOnlyNote = StoredNote(id: UUID(), contactId: targetContactId, contactName: "대상", content: "음성 메모", imageData: nil, profileImageData: nil, isFavorite: false)
    context.insert(targetNote)
    context.insert(otherNote)
    context.insert(voiceOnlyNote)
    // 같은 노트의 분석 행이 중복돼도 모두 지워야 한다 (#88).
    context.insert(StoredNoteImageAnalysis(noteId: targetNote.id, labels: ["document"], ocrText: "지울 글자"))
    context.insert(StoredNoteImageAnalysis(noteId: targetNote.id, labels: ["document"], ocrText: "지울 글자"))
    context.insert(StoredNoteImageAnalysis(noteId: otherNote.id, labels: ["document"], ocrText: "남길 글자"))
    context.insert(StoredNoteVoiceTranscript(noteId: targetNote.id, text: "남길 전사"))
    for note in [targetNote, otherNote, voiceOnlyNote] {
      context.insert(StoredNoteEmbedding(noteId: note.id, contentFingerprint: "", vectorData: Data(), updatedAt: .now))
    }
    try context.save()

    try makeService(container).deleteNoteMedia(forContactId: targetContactId)

    XCTAssertEqual(try context.fetch(FetchDescriptor<StoredNoteImageAnalysis>()).map(\.noteId), [otherNote.id])
    XCTAssertEqual(try context.fetch(FetchDescriptor<StoredNoteVoiceTranscript>()).map(\.noteId), [targetNote.id])
    XCTAssertEqual(
      Set(try context.fetch(FetchDescriptor<StoredNoteEmbedding>()).map(\.noteId)),
      [otherNote.id, voiceOnlyNote.id]
    )
  }

  /// 전체 미디어 삭제는 모든 이미지 분석과 분석이 들어간 검색 임베딩을 지우고, 노트 텍스트와 음성 전사는 남긴다 (#176).
  @MainActor
  func testDeleteAllNoteMediaDeletesImageAnalysesAndKeepsTextAndTranscripts() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    let linkedNote = StoredNote(id: UUID(), contactId: UUID(), contactName: "연락처", content: "유지할 텍스트", imageData: Data([1]), profileImageData: nil, isFavorite: false)
    let unlinkedNote = StoredNote(id: UUID(), contactId: nil, contactName: "", content: "", imageData: Data([2]), profileImageData: nil, isFavorite: false)
    context.insert(linkedNote)
    context.insert(unlinkedNote)
    context.insert(StoredNoteImageAnalysis(noteId: linkedNote.id, labels: ["document"], ocrText: "글자"))
    context.insert(StoredNoteImageAnalysis(noteId: unlinkedNote.id, labels: ["document"], ocrText: "글자"))
    context.insert(StoredNoteVoiceTranscript(noteId: linkedNote.id, text: "남길 전사"))
    for note in [linkedNote, unlinkedNote] {
      context.insert(StoredNoteEmbedding(noteId: note.id, contentFingerprint: "", vectorData: Data(), updatedAt: .now))
    }
    try context.save()

    try makeService(container).deleteAllNoteMedia()

    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredNoteImageAnalysis>()).isEmpty)
    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredNoteEmbedding>()).isEmpty)
    XCTAssertEqual(try context.fetch(FetchDescriptor<StoredNoteVoiceTranscript>()).map(\.noteId), [linkedNote.id])
    XCTAssertEqual(try context.fetch(FetchDescriptor<StoredNote>()).first { $0.id == linkedNote.id }?.content, "유지할 텍스트")
  }

  /// 전체 초기화는 음성 전사와 링크 미리보기도 남기지 않는다 (#170).
  @MainActor
  func testResetAllDataDeletesVoiceTranscriptsAndLinkPreviews() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    let noteId = UUID()
    context.insert(StoredNoteVoiceTranscript(noteId: noteId, text: "전사"))
    context.insert(StoredNoteLinkPreview(noteId: noteId, title: "링크", imageURLString: nil, siteURLString: "https://example.com"))
    try context.save()

    try await makeService(container).resetAllData()

    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredNoteVoiceTranscript>()).isEmpty)
    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredNoteLinkPreview>()).isEmpty)
  }

  /// 임시 데이터 정리는 다시 가져올 수 있는 링크 미리보기도 지운다 (#170).
  @MainActor
  func testClearTemporaryDataDeletesLinkPreviews() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    context.insert(StoredNoteLinkPreview(noteId: UUID(), title: "링크", imageURLString: nil, siteURLString: "https://example.com"))
    try context.save()

    try makeService(container).clearTemporaryData()

    XCTAssertTrue(try context.fetch(FetchDescriptor<StoredNoteLinkPreview>()).isEmpty)
  }

  @MainActor
  private func makeService(_ container: ModelContainer) -> AccountResetService {
    AccountResetService(
      modelContext: container.mainContext,
      searchEmbeddingRepository: SwiftDataSearchEmbeddingRepository(modelContainer: container)
    )
  }

  @MainActor
  private func makeContainer() throws -> ModelContainer {
    try ModelContainer(
      for: UserProfile.self,
      StoredContact.self,
      StoredGroup.self,
      StoredNote.self,
      StoredContactEmbedding.self,
      StoredNoteEmbedding.self,
      StoredNoteImageAnalysis.self,
      StoredNoteLinkPreview.self,
      StoredNoteVoiceTranscript.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
  }
}
