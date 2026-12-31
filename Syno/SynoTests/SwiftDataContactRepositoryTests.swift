import SwiftData
import XCTest
@testable import Syno

/// 연락처를 지울 때 노트의 파생 데이터를 함께 지우는 규칙과, 연락처가 바뀌었음을 알리는 규칙입니다 (#74, #170, #190).
final class SwiftDataContactRepositoryTests: XCTestCase {
  @MainActor
  func testDeleteRemovesVoiceTranscriptsOfDeletedContactNotes() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    let contactRepository = SwiftDataContactRepository(modelContext: context)
    let noteRepository = SwiftDataNoteRepository(modelContext: context)
    let deletedContact = Contact(name: "삭제 대상", role: "", company: "")
    let keptContact = Contact(name: "유지 대상", role: "", company: "")
    try contactRepository.save(deletedContact)
    try contactRepository.save(keptContact)

    let deletedNote = Note(contactId: deletedContact.id, contactName: deletedContact.name, content: "음성")
    let keptNote = Note(contactId: keptContact.id, contactName: keptContact.name, content: "음성")
    try noteRepository.save(deletedNote)
    try noteRepository.save(keptNote)
    context.insert(StoredNoteVoiceTranscript(noteId: deletedNote.id, text: "삭제될 전사"))
    context.insert(StoredNoteVoiceTranscript(noteId: keptNote.id, text: "남을 전사"))
    try context.save()

    try contactRepository.delete(id: deletedContact.id)

    let transcripts = try context.fetch(FetchDescriptor<StoredNoteVoiceTranscript>())
    XCTAssertEqual(transcripts.map(\.noteId), [keptNote.id])
  }

  /// 연락처를 지우면 그 연락처와 노트의 파생 데이터를 모두 지운다. 다른 연락처의 것은 남는다 (#170).
  @MainActor
  func testDeleteRemovesAllDerivedDataOfDeletedContactOnly() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    let contactRepository = SwiftDataContactRepository(modelContext: context)
    let noteRepository = SwiftDataNoteRepository(modelContext: context)
    let deletedContact = Contact(name: "삭제 대상", role: "", company: "")
    let keptContact = Contact(name: "유지 대상", role: "", company: "")
    try contactRepository.save(deletedContact)
    try contactRepository.save(keptContact)
    let deletedNote = Note(contactId: deletedContact.id, contactName: deletedContact.name, content: "삭제")
    let keptNote = Note(contactId: keptContact.id, contactName: keptContact.name, content: "유지")
    try noteRepository.save(deletedNote)
    try noteRepository.save(keptNote)
    for (contactId, noteId) in [(deletedContact.id, deletedNote.id), (keptContact.id, keptNote.id)] {
      context.insert(StoredContactEmbedding(contactId: contactId, contentFingerprint: "contact", vectorData: Data(), updatedAt: .now))
      context.insert(StoredNoteEmbedding(noteId: noteId, contentFingerprint: "note", vectorData: Data(), updatedAt: .now))
      context.insert(StoredNoteLinkPreview(noteId: noteId, title: "링크", imageURLString: nil, siteURLString: "https://example.com"))
      context.insert(StoredNoteImageAnalysis(noteId: noteId, labels: [], ocrText: ""))
    }
    try context.save()

    try contactRepository.delete(id: deletedContact.id)

    XCTAssertEqual(try context.fetch(FetchDescriptor<StoredContactEmbedding>()).map(\.contactId), [keptContact.id], "연락처 임베딩")
    XCTAssertEqual(try context.fetch(FetchDescriptor<StoredNoteEmbedding>()).map(\.noteId), [keptNote.id], "노트 임베딩")
    XCTAssertEqual(try context.fetch(FetchDescriptor<StoredNoteLinkPreview>()).map(\.noteId), [keptNote.id], "링크 미리보기")
    XCTAssertEqual(try context.fetch(FetchDescriptor<StoredNoteImageAnalysis>()).map(\.noteId), [keptNote.id], "이미지 분석")
  }

  @MainActor
  func testSaveAndDeleteNotifyContactsChanged() async throws {
    let container = try makeContainer()
    var changeCount = 0
    let repository = SwiftDataContactRepository(
      modelContext: container.mainContext,
      onContactsChanged: { changeCount += 1 }
    )
    var contact = Contact(name: "김철수", role: "", company: "")

    try repository.save(contact)
    XCTAssertEqual(changeCount, 1, "추가")

    contact.name = "김철수2"
    try repository.save(contact)
    XCTAssertEqual(changeCount, 2, "이름 변경")

    try repository.delete(id: contact.id)
    XCTAssertEqual(changeCount, 3, "삭제")
  }

  @MainActor
  func testDeletingMissingContactDoesNotNotifyContactsChanged() async throws {
    let container = try makeContainer()
    var changeCount = 0
    let repository = SwiftDataContactRepository(
      modelContext: container.mainContext,
      onContactsChanged: { changeCount += 1 }
    )

    try repository.delete(id: UUID())

    XCTAssertEqual(changeCount, 0)
  }

  @MainActor
  private func makeContainer() throws -> ModelContainer {
    try ModelContainer(
      for: StoredContact.self,
      StoredNote.self,
      StoredNoteLinkPreview.self,
      StoredNoteImageAnalysis.self,
      StoredNoteVoiceTranscript.self,
      StoredNoteEmbedding.self,
      StoredContactEmbedding.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
  }
}
