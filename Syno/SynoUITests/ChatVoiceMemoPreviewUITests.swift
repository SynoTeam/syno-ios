import XCTest

/// 채팅의 음성 메모 말풍선을 누르면 사진·파일처럼 미리보기 화면이 열리는 것을 고정합니다 (#160).
/// 샘플 채팅에는 "음성 메모" 말풍선이 3개 있습니다(UITestFixtureSeeder).
final class ChatVoiceMemoPreviewUITests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchArguments = ["-UITestFixtures"]
    app.launch()
  }

  @MainActor
  func testTappingVoiceMemoBubbleOpensPreview() throws {
    openFixtureChat()
    let voiceMemo = app.staticTexts.matching(identifier: "음성 메모").allElementsBoundByIndex.last { $0.isHittable }
    let target = try XCTUnwrap(voiceMemo, "화면에 음성 메모 말풍선이 없습니다")

    target.tap()

    XCTAssertTrue(app.staticTexts["미리보기"].waitForExistence(timeout: 3), "음성 미리보기 화면이 열리지 않았습니다")
    XCTAssertTrue(app.buttons["변환 텍스트 보기"].exists)
    XCTAssertTrue(app.buttons["음성 메모 삭제"].exists)

    // 뒤로 가면 채팅으로 돌아온다.
    app.buttons["뒤로"].firstMatch.tap()
    XCTAssertTrue(app.scrollViews["chat.messageList"].waitForExistence(timeout: 3), "채팅으로 돌아오지 않았습니다")
  }

  /// 말풍선의 재생 버튼은 그 자리에서 재생하고 미리보기를 열지 않는다.
  @MainActor
  func testTappingPlayButtonDoesNotOpenPreview() throws {
    openFixtureChat()
    let playButton = app.buttons.matching(identifier: "재생").allElementsBoundByIndex.last { $0.isHittable }
    let target = try XCTUnwrap(playButton, "화면에 음성 메모 재생 버튼이 없습니다")

    target.tap()

    XCTAssertFalse(app.staticTexts["미리보기"].waitForExistence(timeout: 2), "재생 버튼을 눌렀는데 미리보기가 열렸습니다")
  }

  /// 채팅에서 연 미리보기에서 지우면 채팅으로 한 단계만 돌아간다.
  @MainActor
  func testDeletingFromPreviewReturnsToChat() throws {
    openFixtureChat()
    let voiceMemo = app.staticTexts.matching(identifier: "음성 메모").allElementsBoundByIndex.last { $0.isHittable }
    try XCTUnwrap(voiceMemo, "화면에 음성 메모 말풍선이 없습니다").tap()

    let deleteButton = app.buttons["음성 메모 삭제"]
    XCTAssertTrue(deleteButton.waitForExistence(timeout: 3))
    deleteButton.tap()
    let confirm = app.buttons["삭제"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 3), "삭제 확인창이 뜨지 않았습니다")
    confirm.tap()

    XCTAssertTrue(app.scrollViews["chat.messageList"].waitForExistence(timeout: 5), "채팅으로 돌아오지 않았습니다")
    // 한 단계 더 닫혀 연락처 목록으로 가지 않았는지 잠시 뒤 다시 확인한다.
    sleep(1)
    XCTAssertTrue(app.scrollViews["chat.messageList"].exists, "채팅까지 닫혔습니다")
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
