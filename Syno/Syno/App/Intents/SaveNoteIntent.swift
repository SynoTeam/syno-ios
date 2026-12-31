import AppIntents
import Foundation

/// Siri와 단축어에서 앱을 열지 않고 연락처 채팅에 텍스트 메모를 저장합니다 (#190).
struct SaveNoteIntent: AppIntent {
  static let title: LocalizedStringResource = "메모 저장"
  static let description = IntentDescription("연락처 채팅에 텍스트 메모를 남깁니다.")
  /// 앱을 앞으로 띄우지 않고 저장한다.
  static let supportedModes: IntentModes = .background

  @Parameter(title: "연락처", requestValueDialog: "누구에 대한 메모인가요?")
  var contact: ContactEntity

  @Parameter(title: "내용", requestValueDialog: "어떤 내용을 남길까요?")
  var content: String

  @Dependency private var quickNoteService: QuickNoteService

  static var parameterSummary: some ParameterSummary {
    Summary("\(\.$contact)에게 \(\.$content) 메모 남기기")
  }

  func perform() async throws -> some IntentResult & ProvidesDialog {
    do {
      try await quickNoteService.save(content: content, contactId: contact.id)
      return .result(dialog: "메모를 저장했어요.")
    } catch QuickNoteService.SaveError.emptyContent {
      throw $content.needsValueError("어떤 내용을 남길까요?")
    } catch QuickNoteService.SaveError.contactNotFound {
      return .result(dialog: "연락처를 찾지 못해 저장하지 않았어요.")
    }
  }
}
