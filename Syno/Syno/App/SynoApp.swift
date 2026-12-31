//
//  SynoApp.swift
//  Syno
//
//  Created by 이승진 on 6/27/26.
//

import AppIntents
import SwiftData
import SwiftUI

@main
struct SynoApp: App {
  private static let amplitudeAPIKey: String = {
    let environmentValue = ProcessInfo.processInfo.environment["AMPLITUDE_API_KEY"]
    let bundleValue = Bundle.main.object(forInfoDictionaryKey: "AmplitudeAPIKey") as? String
    return [environmentValue, bundleValue]
      .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
      .first { !$0.isEmpty } ?? ""
  }()

  private let container: AppContainer
  private let analytics: any AnalyticsTracking
  @Environment(\.scenePhase) private var scenePhase

  init() {
    (container, analytics) = Self.makeDependencies()
    // Siri가 앱을 화면 없이 실행해도 메모 저장 동작이 같은 저장소를 쓰게 한다 (#190).
    let quickNoteService = container.quickNoteService
    AppDependencyManager.shared.add { quickNoteService }
    // 화면 없이 처음 실행될 때도 연락처 목록을 알린다. 연락처가 바뀔 때는 저장소가 알린다.
    SynoShortcuts.updateAppShortcutParameters()
  }

  private static func makeDependencies() -> (AppContainer, any AnalyticsTracking) {
    #if DEBUG
    // 테스트 중에는 운영 저장소·CloudKit·분석 이벤트를 쓰지 않는다.
    if ProcessInfo.processInfo.arguments.contains("-UITestFixtures") {
      return (AppContainer.uiTest(), NoopAnalyticsTracking())
    }
    if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
      return (AppContainer.inMemory(), NoopAnalyticsTracking())
    }
    #endif

    let container = AppContainer.live()
    if amplitudeAPIKey.isEmpty {
      return (container, NoopAnalyticsTracking())
    }
    return (container, AmplitudeAnalyticsService(apiKey: amplitudeAPIKey))
  }

  var body: some Scene {
    WindowGroup {
      RootView(container: container)
        .task {
          await container.runStartupTasks()
        }
        .preferredColorScheme(.light)
        .environment(\.analytics, analytics)
    }
    .modelContainer(container.modelContainer)
    .onChange(of: scenePhase) { _, phase in
      // iCloud 동기화로 다른 기기에서 바뀐 연락처도 반영되도록, 앱을 떠날 때 연락처 목록을 다시 알린다 (#190).
      if phase == .background {
        SynoShortcuts.updateAppShortcutParameters()
      }
    }
  }
}
