protocol SearchEmbeddingRepository: Sendable {
  func noteEmbeddings() async throws -> [Note.ID: NoteEmbedding]
  func contactEmbeddings() async throws -> [Contact.ID: ContactEmbedding]
  func save(_ embeddings: [NoteEmbedding]) async throws
  func save(_ embeddings: [ContactEmbedding]) async throws
  func deleteNoteEmbedding(id: Note.ID) async throws
  func deleteContactEmbedding(id: Contact.ID) async throws
  /// 노트·연락처 임베딩을 모두 지웁니다. 데이터 초기화의 마지막 단계에서 씁니다 (#186).
  func deleteAllEmbeddings() async throws
}
