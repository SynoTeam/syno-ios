import AppIntents
import Foundation

/// Siri와 단축어가 메모를 남길 연락처를 고를 때 쓰는 연락처입니다 (#190).
/// 이름만 담고, Spotlight 색인에는 올리지 않습니다.
struct ContactEntity: AppEntity {
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "연락처"
  static let defaultQuery = ContactEntityQuery()

  let id: UUID
  let name: String

  var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(title: "\(name)")
  }

  init(contact: Contact) {
    id = contact.id
    name = contact.name
  }
}

struct ContactEntityQuery: EntityStringQuery {
  @Dependency private var quickNoteService: QuickNoteService

  func entities(for identifiers: [ContactEntity.ID]) async throws -> [ContactEntity] {
    try await quickNoteService.contacts(withIds: identifiers).map(ContactEntity.init)
  }

  /// 이름이 여러 연락처와 맞으면 모두 돌려줘, Siri가 어느 연락처인지 고르게 합니다.
  func entities(matching string: String) async throws -> [ContactEntity] {
    try await quickNoteService.contacts(matching: string).map(ContactEntity.init)
  }

  /// Siri가 호출 문구에서 연락처 이름을 알아듣는 데도 쓰입니다.
  func suggestedEntities() async throws -> [ContactEntity] {
    try await quickNoteService.contacts(matching: "").map(ContactEntity.init)
  }
}
