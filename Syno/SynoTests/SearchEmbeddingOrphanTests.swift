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
    let resetService = AccountResetService(modelContext: container.mainContext)
    // 임베딩을 만든 뒤 저장하기 전, 백필이 기다리는 사이에 사용자가 초기화한 상황이다.
    let provider = InterruptingEmbeddingProvider {
      try? resetService.resetAllData()
    }
    let index = LocalSearchIndex(
      repository: SwiftDataSearchEmbeddingRepository(modelContainer: container),
      embeddingProvider: provider
    )

    await index.backfill([.note(id: noteId, text: "다음 주 화요일 분기 실적 회의")], batchSize: 20)

    #expect(await provider.callCount == 1)
    #expect(try container.mainContext.fetch(FetchDescriptor<StoredNote>()).isEmpty)
    #expect(try container.mainContext.fetch(FetchDescriptor<StoredNoteEmbedding>()).isEmpty)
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
  private let interruption: @MainActor @Sendable () -> Void
  private(set) var callCount = 0

  init(interruption: @escaping @MainActor @Sendable () -> Void) {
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
