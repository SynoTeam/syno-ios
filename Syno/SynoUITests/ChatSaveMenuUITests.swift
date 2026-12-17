import XCTest

/// 채팅 말풍선 길게 누르기 메뉴의 "저장하기" 표시를 고정합니다 (#152).
/// 샘플 채팅에는 "음성 메모" 말풍선과 텍스트 말풍선("마지막 메시지")이 있습니다(UITestFixtureSeeder).
final class ChatSaveMenuUITests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchArguments = ["-UITestFixtures"]
    app.launch()
  }

  @MainActor
  func testVoiceMemoMenuHasSave() throws {
    openFixtureChat()
    let voiceMemo = app.staticTexts.matching(identifier: "음성 메모").allElementsBoundByIndex.last { $0.isHittable }
    let target = try XCTUnwrap(voiceMemo, "화면에 음성 메모 말풍선이 없습니다")

    target.press(forDuration: 1.0)

    XCTAssertTrue(app.buttons["저장하기"].waitForExistence(timeout: 3), "음성 메모 메뉴에 저장하기가 없습니다")
    XCTAssertTrue(app.buttons["공유하기"].exists)
  }

  @MainActor
  func testTextMenuHasNoSave() throws {
    openFixtureChat()
    let message = app.staticTexts["마지막 메시지"]
    XCTAssertTrue(message.waitForExistence(timeout: 5))

    message.press(forDuration: 1.0)

    XCTAssertTrue(app.buttons["복사하기"].waitForExistence(timeout: 3), "메뉴가 열리지 않았습니다")
    XCTAssertFalse(app.buttons["저장하기"].exists, "텍스트 말풍선에 저장하기가 보입니다")
  }

  @MainActor
  private func openFixtureChat() {
    let notesTab = app.tabBars.buttons["Notes"].exists ? app.tabBars.buttons["Notes"] : app.buttons["Notes"]
    XCTAssertTrue(notesTab.waitForExistence(timeout: 5))
    notesTab.tap()
    let contactRow = app.buttons["테스트 연락처"].firstMatch
    XCTAssertTrue(contactRow.waitForExistence(timeout: 5))
    contactRow.tap()
    XCTAssertTrue(app.scrollViews["chat.messageList"].waitForExistence(timeout: 5), "채팅방이 열리지 않았습니다")
    // 채팅은 열리면서 맨 아래로 스크롤한다. 말풍선 위치가 멈춘 뒤에 누른다.
    let latestMessage = app.staticTexts["마지막 메시지"]
    XCTAssertTrue(latestMessage.waitUntilHittable(timeout: 5), "마지막 메시지가 보이지 않습니다")
    XCTAssertNotNil(latestMessage.settledFrame(timeout: 5), "채팅 스크롤이 멈추지 않았습니다")
  }
}
