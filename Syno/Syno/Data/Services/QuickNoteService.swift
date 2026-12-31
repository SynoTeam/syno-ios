import Foundation

/// Siri와 단축어에서 연락처를 찾고 텍스트 메모를 저장합니다 (#190).
@MainActor
final class QuickNoteService {
  enum SaveError: Error, Equatable {
    case emptyContent
    case contactNotFound
  }

  private let contactRepository: any ContactRepository
  private let noteRepository: any NoteRepository

  init(
    contactRepository: any ContactRepository,
    noteRepository: any NoteRepository
  ) {
    self.contactRepository = contactRepository
    self.noteRepository = noteRepository
  }

  /// 이름 일부로 연락처를 찾습니다. Siri가 받아 적은 이름은 띄어쓰기가 다를 수 있어 공백과 대소문자를 무시합니다.
  /// 검색어가 비어 있으면 모든 연락처를 돌려줍니다.
  func contacts(matching query: String) throws -> [Contact] {
    let normalizedQuery = Self.normalizedName(query)
    let contacts = try contactRepository.fetchAll()
    guard !normalizedQuery.isEmpty else {
      return contacts
    }
    return contacts.filter {
      Self.normalizedName($0.name).localizedStandardContains(normalizedQuery)
    }
  }

  /// Siri가 기억해 둔 연락처를 다시 찾습니다. 그사이 지워진 연락처는 빠집니다.
  func contacts(withIds ids: [UUID]) throws -> [Contact] {
    let ids = Set(ids)
    return try contactRepository.fetchAll().filter { ids.contains($0.id) }
  }

  /// 내용 앞뒤 공백을 지워 연락처 채팅에 저장합니다. 저장소를 거치므로 검색 색인도 함께 갱신됩니다.
  @discardableResult
  func save(content: String, contactId: UUID) throws -> Note {
    let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedContent.isEmpty else {
      throw SaveError.emptyContent
    }
    // Siri가 연락처를 고른 뒤 저장하기 전에 연락처가 지워졌을 수 있다.
    guard let contact = try contacts(withIds: [contactId]).first else {
      throw SaveError.contactNotFound
    }

    let note = Note(
      contactId: contact.id,
      contactName: contact.name,
      content: trimmedContent,
      profileImageData: contact.profileImageData
    )
    try noteRepository.save(note)
    return note
  }

  private static func normalizedName(_ name: String) -> String {
    name.filter { !$0.isWhitespace }
  }
}
