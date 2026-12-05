import XCTest

/// 아카이브는 사진·음성·파일·링크만 모아 봅니다. 텍스트는 채팅에서 봅니다 (#158).
final class ArchiveCategoriesUITests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchArguments = ["-UITestFixtures"]
    app.launch()
  }

  @MainActor
  func testArchiveHasNoTextCategory() throws {
    let notesTab = app.tabBars.buttons["Notes"].exists ? app.tabBars.buttons["Notes"] : app.buttons["Notes"]
    XCTAssertTrue(notesTab.waitForExistence(timeout: 5))
    notesTab.tap()
    let contactRow = app.buttons["테스트 연락처"].firstMatch
    XCTAssertTrue(contactRow.waitForExistence(timeout: 5))
    contactRow.tap()
    let archiveButton = app.buttons["아카이브"]
    XCTAssertTrue(archiveButton.waitForExistence(timeout: 5))
    archiveButton.tap()

    // 첫 화면: 사진 섹션은 있고 텍스트 섹션은 없다.
    XCTAssertTrue(app.buttons["archive.more.photos"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["텍스트"].exists, "첫 화면에 텍스트 섹션이 있습니다")
    XCTAssertFalse(app.buttons["archive.more.text"].exists)

    // "더 보기" 상단 탭: 사진·음성·파일·링크만 있다.
    app.buttons["archive.more.photos"].tap()
    XCTAssertTrue(app.buttons["음성"].waitForExistence(timeout: 5))
    for tab in ["사진", "음성", "파일", "링크"] {
      XCTAssertTrue(app.buttons[tab].exists, "\(tab) 탭이 없습니다")
    }
    XCTAssertFalse(app.buttons["텍스트"].exists, "상단 탭에 텍스트가 있습니다")
  }
}
