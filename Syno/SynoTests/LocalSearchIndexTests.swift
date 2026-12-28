import SwiftData
import XCTest
@testable import Syno

/// 검색 색인의 임베딩 재계산, 중복 키 처리, bi-gram 대체 규칙입니다 (#16, #88).
final class LocalSearchIndexTests: XCTestCase {
  @MainActor
  func testIndexDoesNotRecalculateUnchangedContent() async throws {
    let container = try makeContainer()
    let repository = SwiftDataSearchEmbeddingRepository(
      modelContainer: container
    )
    let provider = CountingEmbeddingProvider()
    let index = LocalSearchIndex(
      repository: repository,
      embeddingProvider: provider
    )
    let noteId = UUID()
    try insertNote(id: noteId, into: container)
    let document = SearchDocument.note(id: noteId, text: "내일 민수와 회의")

    await index.index(document)
    await index.index(document)

    let callCount = await provider.callCount
    XCTAssertEqual(callCount, 1)
    let embeddings = try await repository.noteEmbeddings()
    XCTAssertNotNil(embeddings[noteId])
  }

  @MainActor
  func testIndexRecalculatesWhenContentChanges() async throws {
    let container = try makeContainer()
    let repository = SwiftDataSearchEmbeddingRepository(
      modelContainer: container
    )
    let provider = CountingEmbeddingProvider()
    let index = LocalSearchIndex(
      repository: repository,
      embeddingProvider: provider
    )
    let noteId = UUID()
    try insertNote(id: noteId, into: container)

    await index.index(.note(id: noteId, text: "기존 내용입니다"))
    await index.index(.note(id: noteId, text: "변경된 내용입니다"))

    let callCount = await provider.callCount
    XCTAssertEqual(callCount, 2)
  }

  @MainActor
  func testBackfillUsesOnlyFirstDocumentWhenKeyIsDuplicated() async throws {
    let container = try makeContainer()
    let repository = SwiftDataSearchEmbeddingRepository(modelContainer: container)
    let provider = CountingEmbeddingProvider()
    let index = LocalSearchIndex(repository: repository, embeddingProvider: provider)
    let noteId = UUID()
    try insertNote(id: noteId, into: container)
    let firstText = "첫 번째 문서 내용"

    await index.backfill([
      .note(id: noteId, text: firstText),
      .note(id: noteId, text: "두 번째 문서의 내용이 더 깁니다")
    ])

    let callCount = await provider.callCount
    XCTAssertEqual(callCount, 1)
    let embeddings = try await repository.noteEmbeddings()
    XCTAssertEqual(embeddings[noteId]?.vector.first, Double(firstText.utf8.count))
  }

  @MainActor
  func testScoresToleratesDuplicatedDocumentKeys() async throws {
    let container = try makeContainer()
    let repository = SwiftDataSearchEmbeddingRepository(modelContainer: container)
    let index = LocalSearchIndex(repository: repository, embeddingProvider: CountingEmbeddingProvider())
    let noteId = UUID()

    let scores = await index.scores(
      for: "문서",
      documents: [
        .note(id: noteId, text: "첫 번째 문서 내용"),
        .note(id: noteId, text: "두 번째 문서의 내용이 더 깁니다")
      ]
    )

    XCTAssertEqual(scores.count, 1)
  }

  @MainActor
  func testScoresFallBackToCharacterNGramWhenEmbeddingFails() async throws {
    let container = try makeContainer()
    let repository = SwiftDataSearchEmbeddingRepository(
      modelContainer: container
    )
    let index = LocalSearchIndex(
      repository: repository,
      embeddingProvider: FailingEmbeddingProvider()
    )
    let related = SearchDocument.note(id: UUID(), text: "민수와 내일 회의")
    let unrelated = SearchDocument.note(id: UUID(), text: "주말 파스타 요리")

    let scores = await index.scores(
      for: "민수 회의",
      documents: [related, unrelated]
    )

    XCTAssertGreaterThan(scores[related.key, default: 0], scores[unrelated.key, default: 0])
    let embeddings = try await repository.noteEmbeddings()
    XCTAssertNil(embeddings[related.key.sourceId])
  }

  @MainActor
  func testShortNoteSkipsSemanticEmbeddingAndUsesBiGram() async throws {
    let container = try makeContainer()
    let repository = SwiftDataSearchEmbeddingRepository(modelContainer: container)
    let provider = CountingEmbeddingProvider()
    let index = LocalSearchIndex(
      repository: repository,
      embeddingProvider: provider
    )
    let note = SearchDocument.note(id: UUID(), text: "회의")

    let scores = await index.scores(for: "미팅", documents: [note])

    let callCount = await provider.callCount
    let embeddings = try await repository.noteEmbeddings()
    XCTAssertEqual(callCount, 0)
    XCTAssertEqual(scores[note.key], 0)
    XCTAssertNil(embeddings[note.key.sourceId])
  }

  @MainActor
  func testContactWithNoMetadataSkipsSemanticEmbedding() async throws {
    let container = try makeContainer()
    let repository = SwiftDataSearchEmbeddingRepository(modelContainer: container)
    let provider = CountingEmbeddingProvider()
    let index = LocalSearchIndex(
      repository: repository,
      embeddingProvider: provider
    )
    let contact = SearchDocument.contact(id: UUID(), text: "\n\n\n\n\n")

    let scores = await index.scores(for: "회의", documents: [contact])

    let callCount = await provider.callCount
    let embeddings = try await repository.contactEmbeddings()
    XCTAssertEqual(callCount, 0)
    XCTAssertEqual(scores[contact.key], 0)
    XCTAssertNil(embeddings[contact.key.sourceId])
  }

  @MainActor
  /// 저장소는 원본 노트가 있는 임베딩만 저장하므로(#186) 전체 스키마로 연다.
  private func makeContainer() throws -> ModelContainer {
    try ModelContainer(
      for: SynoSchema.schema,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
  }

  @MainActor
  private func insertNote(id: UUID, into container: ModelContainer) throws {
    container.mainContext.insert(
      StoredNote(
        id: id,
        contactId: nil,
        contactName: "색인 연락처",
        content: "원본 노트",
        imageData: nil,
        profileImageData: nil,
        isFavorite: false
      )
    )
    try container.mainContext.save()
  }
}

private actor CountingEmbeddingProvider: TextEmbeddingProviding {
  private(set) var callCount = 0

  func embedding(for text: String) async throws -> [Double] {
    callCount += 1
    return [Double(text.utf8.count), 1]
  }
}

private struct FailingEmbeddingProvider: TextEmbeddingProviding {
  func embedding(for text: String) async throws -> [Double] {
    throw TextEmbeddingError.assetsUnavailable
  }
}
