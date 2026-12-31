import AppIntents
import Foundation
import SwiftData

/// 앱이 쓰는 저장소와 서비스를 한곳에서 조립해 들고 있는 컨테이너입니다.
/// `SynoApp`, `RootView`, `MainTabView`에서만 사용하고, 각 기능 화면에는 필요한 의존성만 꺼내 전달합니다.
@MainActor
final class AppContainer {
  let modelContainer: ModelContainer
  let contactRepository: any ContactRepository
  let noteRepository: any NoteRepository
  let userProfileRepository: any UserProfileRepository
  let searchIndex: any SearchIndexing
  let noteImageAnalyzer: any NoteImageAnalyzing
  let noteImageAnalysisRepository: any NoteImageAnalysisRepository
  let linkPreviewFetcher: any NoteLinkPreviewFetching
  let noteLinkPreviewRepository: any NoteLinkPreviewRepository
  let labelTranslator: any LabelTranslating
  let noteVoiceTranscriber: any NoteVoiceTranscribing
  let noteVoiceTranscriptRepository: any NoteVoiceTranscriptRepository
  let accountResetService: AccountResetService
  let searchIndexBackfillService: SearchIndexBackfillService
  let groupService: GroupService
  let cloudSyncService: CloudSyncService
  /// Siri와 단축어의 메모 저장이 씁니다 (#190).
  let quickNoteService: QuickNoteService

  init(
    modelContainer: ModelContainer,
    contactRepository: any ContactRepository,
    noteRepository: any NoteRepository,
    userProfileRepository: any UserProfileRepository,
    searchIndex: any SearchIndexing,
    noteImageAnalyzer: any NoteImageAnalyzing,
    noteImageAnalysisRepository: any NoteImageAnalysisRepository,
    linkPreviewFetcher: any NoteLinkPreviewFetching,
    noteLinkPreviewRepository: any NoteLinkPreviewRepository,
    labelTranslator: any LabelTranslating,
    noteVoiceTranscriber: any NoteVoiceTranscribing,
    noteVoiceTranscriptRepository: any NoteVoiceTranscriptRepository,
    accountResetService: AccountResetService,
    searchIndexBackfillService: SearchIndexBackfillService,
    groupService: GroupService,
    cloudSyncService: CloudSyncService
  ) {
    self.modelContainer = modelContainer
    self.contactRepository = contactRepository
    self.noteRepository = noteRepository
    self.userProfileRepository = userProfileRepository
    self.searchIndex = searchIndex
    self.noteImageAnalyzer = noteImageAnalyzer
    self.noteImageAnalysisRepository = noteImageAnalysisRepository
    self.linkPreviewFetcher = linkPreviewFetcher
    self.noteLinkPreviewRepository = noteLinkPreviewRepository
    self.labelTranslator = labelTranslator
    self.noteVoiceTranscriber = noteVoiceTranscriber
    self.noteVoiceTranscriptRepository = noteVoiceTranscriptRepository
    self.accountResetService = accountResetService
    self.searchIndexBackfillService = searchIndexBackfillService
    self.groupService = groupService
    self.cloudSyncService = cloudSyncService
    self.quickNoteService = QuickNoteService(
      contactRepository: contactRepository,
      noteRepository: noteRepository
    )
  }

  /// 앱 시작 시 한 번 실행하는 보정 작업입니다.
  /// 검색 백필은 임베딩 자산을 내려받는 동안 기다릴 수 있어, 그룹 보정을 먼저 한다.
  func runStartupTasks() async {
    try? groupService.backfillGroupsIfNeeded()
    await searchIndexBackfillService.start()
  }

  /// 앱이 저장하는 SwiftData 모델 전체입니다. 공유 확장과 같은 목록을 씁니다.
  static let schema = SynoSchema.schema

  /// 실제 저장소(App Group, CloudKit)를 사용하는 운영용 컨테이너를 조립합니다.
  static func live() -> AppContainer {
    guard let appGroupContainerURL = FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: "group.com.synoteam.Syno"
    ) else {
      fatalError("App Group container unavailable: group.com.synoteam.Syno")
    }
    let cloudSyncService = CloudSyncService(
      preference: CloudSyncPreference(),
      history: CloudSyncHistory(),
      accountStatusChecker: CloudKitAccountStatusChecker(
        containerIdentifier: CloudSyncService.containerIdentifier
      )
    )
    let configuration = liveConfiguration(
      storeURL: appGroupContainerURL.appendingPathComponent("Syno.sqlite"),
      isCloudSyncEnabled: cloudSyncService.isEnabledAtLaunch
    )
    if cloudSyncService.isEnabledAtLaunch {
      cloudSyncService.startRecordingSyncEvents()
    }
    return make(
      configuration: configuration,
      linkPreviewFetcher: URLSessionLinkPreviewFetcher(),
      cloudSyncService: cloudSyncService,
      assetPreparer: NLContextualEmbeddingAssetPreparer()
    )
  }

  /// 운영 저장소 구성입니다. 동기화를 끄면 iCloud 없이 같은 파일을 엽니다.
  /// 기존 iCloud 데이터와 기기 데이터는 지우지 않습니다.
  static func liveConfiguration(storeURL: URL, isCloudSyncEnabled: Bool) -> ModelConfiguration {
    ModelConfiguration(
      schema: schema,
      url: storeURL,
      cloudKitDatabase: isCloudSyncEnabled ? .private(CloudSyncService.containerIdentifier) : .none
    )
  }

  #if DEBUG
  /// 테스트용 컨테이너입니다. 메모리에만 저장하고 CloudKit과 네트워크를 쓰지 않습니다.
  /// 단위 테스트의 호스트 앱이 운영 저장소를 건드리지 않게 할 때 씁니다.
  static func inMemory() -> AppContainer {
    let configuration = ModelConfiguration(
      schema: schema,
      isStoredInMemoryOnly: true,
      cloudKitDatabase: .none
    )
    return make(
      configuration: configuration,
      linkPreviewFetcher: NoopNoteLinkPreviewFetcher(),
      cloudSyncService: testCloudSyncService(),
      // 시뮬레이터에서는 자산을 받을 수 없으므로, 앱을 띄울 때마다 시스템에 요청하지 않는다 (#184).
      assetPreparer: UnavailableEmbeddingAssetPreparer()
    )
  }

  /// 테스트용 동기화 설정입니다. 기기의 실제 설정을 건드리지 않도록 별도 저장공간을 쓰고, 실행할 때마다 비웁니다.
  /// iCloud 계정은 로그인된 것으로 고정하고 CloudKit은 호출하지 않습니다.
  private static func testCloudSyncService() -> CloudSyncService {
    let suiteName = "SynoTestCloudSync"
    let defaults = UserDefaults(suiteName: suiteName) ?? .standard
    defaults.removePersistentDomain(forName: suiteName)
    return CloudSyncService(
      preference: CloudSyncPreference(defaults: defaults),
      history: CloudSyncHistory(defaults: defaults),
      accountStatusChecker: FixedCloudAccountStatusChecker(state: .available)
    )
  }

  /// UI 테스트용 컨테이너입니다. 메모리 저장소에 고정된 샘플 데이터를 넣어 둡니다.
  static func uiTest() -> AppContainer {
    let container = inMemory()
    UITestFixtureSeeder.seed(into: container.modelContainer.mainContext)
    return container
  }
  #endif

  /// 저장소 설정만 다르게 해서 같은 방식으로 컨테이너를 조립합니다.
  static func make(
    configuration: ModelConfiguration,
    linkPreviewFetcher: any NoteLinkPreviewFetching,
    cloudSyncService: CloudSyncService,
    assetPreparer: any EmbeddingAssetPreparing
  ) -> AppContainer {
    do {
      let container = try ModelContainer(
        for: schema,
        configurations: configuration
      )
      let embeddingRepository = SwiftDataSearchEmbeddingRepository(
        modelContainer: container
      )
      let index = LocalSearchIndex(
        repository: embeddingRepository,
        embeddingProvider: NLContextualTextEmbeddingProvider()
      )
      let imageAnalysisRepository = SwiftDataNoteImageAnalysisRepository(
        modelContainer: container
      )
      let staticLabelDictionary = StaticLabelDictionary()

      return AppContainer(
        modelContainer: container,
        contactRepository: SwiftDataContactRepository(
          modelContext: container.mainContext,
          searchIndex: index,
          // Siri가 호출 문구 속 연락처 이름을 바로 알아듣게 한다 (#190).
          onContactsChanged: { SynoShortcuts.updateAppShortcutParameters() }
        ),
        noteRepository: SwiftDataNoteRepository(
          modelContext: container.mainContext,
          searchIndex: index
        ),
        userProfileRepository: SwiftDataUserProfileRepository(modelContext: container.mainContext),
        searchIndex: index,
        noteImageAnalyzer: VisionNoteImageAnalyzer(),
        noteImageAnalysisRepository: imageAnalysisRepository,
        linkPreviewFetcher: linkPreviewFetcher,
        noteLinkPreviewRepository: SwiftDataNoteLinkPreviewRepository(modelContainer: container),
        labelTranslator: staticLabelDictionary,
        noteVoiceTranscriber: SpeechNoteVoiceTranscriber(),
        noteVoiceTranscriptRepository: SwiftDataNoteVoiceTranscriptRepository(modelContainer: container),
        accountResetService: AccountResetService(
          modelContext: container.mainContext,
          searchEmbeddingRepository: embeddingRepository
        ),
        searchIndexBackfillService: SearchIndexBackfillService(
          modelContext: container.mainContext,
          searchIndex: index,
          noteImageAnalysisRepository: imageAnalysisRepository,
          labelTranslator: staticLabelDictionary,
          assetPreparer: assetPreparer
        ),
        groupService: GroupService(modelContext: container.mainContext),
        cloudSyncService: cloudSyncService
      )
    } catch {
      fatalError("Failed to create model container: \(error)")
    }
  }
}
