import XCTest

/// 노트 저장공간 관리의 미디어 삭제 안내를 고정하는 UI 테스트입니다 (#180).
/// 연락처별 삭제는 노트가 아니라 미디어만 지우므로, 안내도 미디어가 삭제됐다고 알려야 합니다.
final class NoteStorageMediaDeletionUITests: XCTestCase {
  /// UITestFixtureSeeder의 내 프로필 이름과 미디어가 있는 샘플 연락처 이름입니다.
  private let myName = "테스터"
  private let contactName = "테스트 연락처"

  private var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchArguments = ["-UITestFixtures"]
    app.launch()
  }

  @MainActor
  func testDeletingContactMediaSaysMediaWasDeleted() throws {
    openStorageSheet()

    let contactRow = app.buttons.containing(
      NSPredicate(format: "label CONTAINS %@", contactName)
    ).firstMatch
    XCTAssertTrue(contactRow.waitForExistence(timeout: 5), "연락처별 미디어 목록에 샘플 연락처가 없습니다")
    contactRow.tap()

    // 확인 창 뒤의 화면에도 "삭제" 버튼이 있어, 확인 창이 열린 뒤 누를 수 있는 것을 고른다.
    XCTAssertTrue(
      app.staticTexts["해당 연락처의 미디어 데이터를\n모두 삭제하겠습니까?"].waitForExistence(timeout: 3),
      "삭제 확인 창이 열리지 않았습니다"
    )
    let confirmButton = try XCTUnwrap(
      app.buttons.matching(NSPredicate(format: "label == %@", "삭제")).allElementsBoundByIndex.last { $0.isHittable },
      "삭제 확인 버튼을 찾지 못했습니다"
    )
    confirmButton.tap()

    XCTAssertTrue(
      app.staticTexts["해당 연락처의 미디어 데이터가 삭제되었습니다"].waitForExistence(timeout: 5),
      "연락처별 미디어 삭제 후 안내가 없습니다"
    )
    XCTAssertFalse(app.staticTexts["해당 연락처 노트 삭제되었습니다"].exists, "미디어만 지웠는데 노트를 지웠다고 안내합니다")
  }

  /// 연락처 탭 → 내 프로필 → 설정 → 노트 저장공간 관리 시트를 엽니다.
  @MainActor
  private func openStorageSheet() {
    let myProfile = app.buttons.containing(
      NSPredicate(format: "label CONTAINS %@", myName)
    ).firstMatch
    XCTAssertTrue(myProfile.waitForExistence(timeout: 5), "내 프로필을 찾지 못했습니다")
    myProfile.tap()

    let settingsButton = app.buttons["Settings"]
    XCTAssertTrue(settingsButton.waitForExistence(timeout: 5), "설정 버튼을 찾지 못했습니다")
    settingsButton.tap()

    let storageRow = app.buttons.containing(
      NSPredicate(format: "label CONTAINS %@", "노트 저장공간 관리")
    ).firstMatch
    XCTAssertTrue(storageRow.waitForExistence(timeout: 5), "노트 저장공간 관리를 찾지 못했습니다")
    storageRow.tap()

    XCTAssertTrue(
      app.staticTexts["노트 저장공간 관리"].waitForExistence(timeout: 5),
      "노트 저장공간 관리 시트가 열리지 않았습니다"
    )
  }
}
