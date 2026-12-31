import AppIntents

/// 사용자가 설정하지 않아도 Siri와 단축어 앱에 바로 보이는 동작입니다 (#190).
/// 호출 문구의 한국어 번역은 같은 폴더의 AppShortcuts.xcstrings에 있습니다.
struct SynoShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: SaveNoteIntent(),
      phrases: [
        "\(.applicationName)에 메모해줘",
        "\(.applicationName)에 메모 남겨줘",
        "\(.applicationName)에 \(\.$contact) 메모 남겨줘",
        "\(\.$contact) 메모 \(.applicationName)에 남겨줘",
      ],
      shortTitle: "메모 저장",
      systemImageName: "square.and.pencil"
    )
  }
}
