import Foundation
import SwiftData
import Testing
@testable import Syno

/// Siri와 단축어로 연락처를 찾고 메모를 저장하는 규칙입니다 (#190).
@MainActor
struct QuickNoteServiceTests {
  private let container: ModelContainer
  private let contactRepository: SwiftDataContactRepository
  private let noteRepository: SwiftDataNoteRepository
  private let service: QuickNoteService

  init() throws {
    container = try ModelContainer(
      for: SynoSchema.schema,
      configurations: ModelConfiguration(
        schema: SynoSchema.schema,
        isStoredInMemoryOnly: true,
        cloudKitDatabase: .none
      )
    )
    contactRepository = SwiftDataContactRepository(modelContext: container.mainContext)
    noteRepository = SwiftDataNoteRepository(modelContext: container.mainContext)
    service = QuickNoteService(
      contactRepository: contactRepository,
      noteRepository: noteRepository
    )
  }

  @discardableResult
  private func insertContact(_ name: String, profileImageData: Data? = nil) throws -> Contact {
    let contact = Contact(name: name, role: "", company: "", profileImageData: profileImageData)
    try contactRepository.save(contact)
    return contact
  }

  // MARK: - 저장

  @Test func savesTrimmedContentToContactChat() throws {
    let imageData = Data([1, 2, 3])
    let contact = try insertContact("김철수", profileImageData: imageData)

    let saved = try service.save(content: "  \n다음 주 미팅 자료 보내기\n  ", contactId: contact.id)

    let notes = try noteRepository.fetch(contactId: contact.id)
    #expect(notes.map(\.content) == ["다음 주 미팅 자료 보내기"])
    #expect(notes.first?.id == saved.id)
    #expect(saved.contactName == "김철수")
    #expect(saved.profileImageData == imageData)
  }

  @Test func keepsLineBreaksInsideContent() throws {
    let contact = try insertContact("김철수")

    let saved = try service.save(content: "첫 줄\n둘째 줄", contactId: contact.id)

    #expect(saved.content == "첫 줄\n둘째 줄")
  }

  @Test(arguments: ["", "   ", "\n\t \n"])
  func rejectsEmptyContent(content: String) throws {
    let contact = try insertContact("김철수")

    #expect(throws: QuickNoteService.SaveError.emptyContent) {
      try service.save(content: content, contactId: contact.id)
    }
    #expect(try noteRepository.fetchAll().isEmpty)
  }

  @Test func rejectsDeletedContact() throws {
    let contact = try insertContact("김철수")
    try contactRepository.delete(id: contact.id)

    #expect(throws: QuickNoteService.SaveError.contactNotFound) {
      try service.save(content: "메모", contactId: contact.id)
    }
    #expect(try noteRepository.fetchAll().isEmpty)
  }

  // MARK: - 연락처 찾기

  @Test func findsContactsByPartialNameIgnoringCaseAndSpaces() throws {
    try insertContact("김철수")
    try insertContact("Jane Doe")
    try insertContact("박영희")

    #expect(try service.contacts(matching: "철수").map(\.name) == ["김철수"])
    #expect(try service.contacts(matching: "김 철수").map(\.name) == ["김철수"])
    #expect(try service.contacts(matching: "janedoe").map(\.name) == ["Jane Doe"])
    #expect(try service.contacts(matching: "  DOE ").map(\.name) == ["Jane Doe"])
  }

  @Test func returnsEveryMatchWhenNameIsAmbiguous() throws {
    try insertContact("김철수")
    try insertContact("이철수")
    try insertContact("박영희")

    #expect(Set(try service.contacts(matching: "철수").map(\.name)) == ["김철수", "이철수"])
  }

  @Test func returnsNoContactsWhenNothingMatches() throws {
    try insertContact("김철수")

    #expect(try service.contacts(matching: "최민수").isEmpty)
  }

  @Test(arguments: ["", "   "])
  func returnsEveryContactForBlankQuery(query: String) throws {
    try insertContact("김철수")
    try insertContact("박영희")

    #expect(Set(try service.contacts(matching: query).map(\.name)) == ["김철수", "박영희"])
  }

  @Test func findsContactsByIdentifiersSkippingDeletedOnes() throws {
    let kept = try insertContact("김철수")
    let deleted = try insertContact("박영희")
    try insertContact("이영수")
    try contactRepository.delete(id: deleted.id)

    #expect(try service.contacts(withIds: [kept.id, deleted.id]).map(\.name) == ["김철수"])
  }
}
