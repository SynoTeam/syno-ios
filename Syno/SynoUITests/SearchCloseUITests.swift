import XCTest

/// 전체 검색을 닫으면 검색 전에 있던 탭으로 돌아가는 동작을 고정합니다 (#150, QA 피드백 6번).
final class SearchCloseUITests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchArguments = ["-UITestFixtures"]
    app.launch()
  }

  @MainActor
  func testClosingSearchReturnsToNotesTab() throws {
    let notesTab = app.tabBars.buttons["Notes"]
    XCTAssertTrue(notesTab.waitForExistence(timeout: 5))
    notesTab.tap()
    XCTAssertTrue(app.buttons["테스트 연락처"].firstMatch.waitForExistence(timeout: 5))

    openSearchAndClose()

    XCTAssertTrue(app.searchFields.firstMatch.waitForNonExistence(timeout: 3), "검색이 닫히지 않았습니다")
    XCTAssertTrue(app.buttons["테스트 연락처"].firstMatch.waitForExistence(timeout: 3), "노트 탭으로 돌아오지 않았습니다")
  }

  @MainActor
  func testClosingSearchReturnsToContactsTab() throws {
    let contactsTab = app.tabBars.buttons["Contacts"]
    XCTAssertTrue(contactsTab.waitForExistence(timeout: 5))
    contactsTab.tap()

    openSearchAndClose()

    XCTAssertTrue(app.searchFields.firstMatch.waitForNonExistence(timeout: 3), "검색이 닫히지 않았습니다")
    XCTAssertTrue(app.tabBars.buttons["Contacts"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.tabBars.buttons["Contacts"].isSelected, "연락처 탭으로 돌아오지 않았습니다")
  }

  /// 빈 곳을 눌러 키보드만 내린 것은 닫기가 아니다. 검색 화면에 그대로 있어야 한다.
  @MainActor
  func testDismissingKeyboardStaysInSearch() throws {
    let notesTab = app.tabBars.buttons["Notes"]
    XCTAssertTrue(notesTab.waitForExistence(timeout: 5))
    notesTab.tap()
    let searchTab = app.tabBars.buttons["Search"]
    XCTAssertTrue(searchTab.waitForExistence(timeout: 5))
    searchTab.tap()
    let field = app.searchFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("메시지")

    app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    sleep(1)

    XCTAssertTrue(app.searchFields.firstMatch.exists, "키보드만 내렸는데 검색이 닫혔습니다")
  }

  @MainActor
  private func openSearchAndClose() {
    let searchTab = app.tabBars.buttons["Search"]
    XCTAssertTrue(searchTab.waitForExistence(timeout: 5))
    searchTab.tap()
    XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5), "검색창이 열리지 않았습니다")

    let close = app.buttons["Close"]
    XCTAssertTrue(close.waitForExistence(timeout: 3), "검색 닫기 버튼이 없습니다")
    close.tap()
  }
}
