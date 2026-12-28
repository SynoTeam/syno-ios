import Foundation
import SwiftData
import Testing
@testable import Syno

/// 앱 시작 백필이 임베딩 자산을 먼저 준비하는 규칙입니다 (#184).
/// 자산이 없으면 임베딩이 모두 실패하므로, 준비된 뒤에만 백필합니다. 못 받으면 다음 앱 시작 때 다시 시도합니다.
@MainActor
struct SearchIndexBackfillServiceTests {
  @Test("자산이 준비되면 저장된 노트를 백필한다")
  func backfillsWhenAssetsArePrepared() async throws {
    let fixture = try Fixture(assetsPrepared: true)

    await fixture.service.start()

    #expect(await fixture.preparer.callCount == 1)
    #expect(fixture.index.backfilledKeys == [[SearchDocumentKey(kind: .note, sourceId: fixture.noteId)]])
  }

  @Test("자산을 준비하지 못하면 백필하지 않는다")
  func skipsBackfillWhenAssetsAreUnavailable() async throws {
    let fixture = try Fixture(assetsPrepared: false)

    await fixture.service.start()

    #expect(await fixture.preparer.callCount == 1)
    #expect(fixture.index.backfilledKeys.isEmpty)
  }

  @Test("앱 실행 중에는 자산 준비와 백필을 한 번만 한다")
  func startsOnlyOnce() async throws {
    let fixture = try Fixture(assetsPrepared: true)

    await fixture.service.start()
    await fixture.service.start()

    #expect(await fixture.preparer.callCount == 1)
    #expect(fixture.index.backfilledKeys.count == 1)
  }

  @Test("자산을 못 받은 뒤 다음 앱 시작에서 다시 준비하고 백필한다")
  func retriesOnNextLaunch() async throws {
    let firstLaunch = try Fixture(assetsPrepared: false)
    await firstLaunch.service.start()

    // 같은 저장소로 서비스를 새로 만들어 다음 앱 시작을 흉내 낸다.
    let nextLaunch = firstLaunch.relaunched(assetsPrepared: true)
    await nextLaunch.service.start()

    #expect(firstLaunch.index.backfilledKeys.isEmpty)
    #expect(await nextLaunch.preparer.callCount == 1)
    #expect(nextLaunch.index.backfilledKeys == [[SearchDocumentKey(kind: .note, sourceId: firstLaunch.noteId)]])
  }
}

/// 컨테이너가 해제되면 서비스의 ModelContext를 쓸 수 없으므로, 서비스와 함께 컨테이너도 붙잡아 둔다.
@MainActor
private struct Fixture {
  let container: ModelContainer
  let service: SearchIndexBackfillService
  let index = BackfillSpyIndex()
  let preparer: AssetPreparerStub
  let noteId: UUID

  init(assetsPrepared: Bool) throws {
    noteId = UUID()
    container = try ModelContainer(
      for: SynoSchema.schema,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
    container.mainContext.insert(
      StoredNote(
        id: noteId,
        contactId: nil,
        contactName: "백필 연락처",
        content: "다음 주 화요일 분기 실적 회의",
        imageData: nil,
        profileImageData: nil,
        isFavorite: false
      )
    )
    try container.mainContext.save()
    preparer = AssetPreparerStub(result: assetsPrepared)
    service = Self.makeService(container: container, index: index, preparer: preparer)
  }

  private init(container: ModelContainer, noteId: UUID, assetsPrepared: Bool) {
    self.container = container
    self.noteId = noteId
    preparer = AssetPreparerStub(result: assetsPrepared)
    service = Self.makeService(container: container, index: index, preparer: preparer)
  }

  /// 같은 저장소와 노트로 서비스·색인·준비 객체를 새로 만듭니다.
  func relaunched(assetsPrepared: Bool) -> Fixture {
    Fixture(container: container, noteId: noteId, assetsPrepared: assetsPrepared)
  }

  private static func makeService(
    container: ModelContainer,
    index: BackfillSpyIndex,
    preparer: AssetPreparerStub
  ) -> SearchIndexBackfillService {
    SearchIndexBackfillService(
      modelContext: container.mainContext,
      searchIndex: index,
      noteImageAnalysisRepository: NoopNoteImageAnalysisRepository(),
      labelTranslator: StaticLabelDictionary(translations: [:]),
      assetPreparer: preparer
    )
  }
}

private actor AssetPreparerStub: EmbeddingAssetPreparing {
  let result: Bool
  private(set) var callCount = 0

  init(result: Bool) {
    self.result = result
  }

  func prepareAssets() async -> Bool {
    callCount += 1
    return result
  }
}

@MainActor
private final class BackfillSpyIndex: SearchIndexing {
  /// backfill이 불릴 때마다 받은 문서 키를 남깁니다. 연락처가 없으므로 노트 문서만 들어옵니다.
  private(set) var backfilledKeys: [[SearchDocumentKey]] = []

  func index(_ document: SearchDocument) async {}
  func backfill(_ documents: [SearchDocument], batchSize: Int) async {
    backfilledKeys.append(documents.map(\.key))
  }
  func remove(_ key: SearchDocumentKey) async {}
  func scores(for query: String, documents: [SearchDocument]) async -> [SearchDocumentKey: Double] { [:] }
}

private struct NoopNoteImageAnalysisRepository: NoteImageAnalysisRepository {
  func fetch(noteId: Note.ID) async throws -> NoteImageAnalysisResult? { nil }
  func fetchAll() async throws -> [Note.ID: NoteImageAnalysisResult] { [:] }
  func save(noteId: Note.ID, result: NoteImageAnalysisResult, analyzedAt: Date) async throws {}
}
