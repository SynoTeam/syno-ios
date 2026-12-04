import XCTest

/// 아카이브 첫 화면에서 항목을 눌러 바로 여는 동작을 고정합니다 (#156).
/// 샘플 채팅에는 사진 4장과 변환 텍스트가 있는 음성 메모 3개가 있습니다(UITestFixtureSeeder). 파일은 없습니다.
final class ArchivePreviewTapUITests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchArguments = ["-UITestFixtures"]
    app.launch()
  }

  @MainActor
  func testTappingPhotoOpensPreview() throws {
    openArchive()

    let photo = app.buttons.matching(identifier: "archive.preview.photo").firstMatch
    XCTAssertTrue(photo.waitForExistence(timeout: 5), "첫 화면 사진을 누를 수 없습니다")
    photo.tap()

    XCTAssertTrue(app.buttons["삭제"].waitForExistence(timeout: 5), "사진 미리보기가 열리지 않았습니다")
  }

  @MainActor
  func testTappingVoiceMemoOpensListWithCardExpanded() throws {
    openArchive()

    let voiceMemo = app.buttons.matching(identifier: "archive.preview.voice").firstMatch
    if !voiceMemo.waitForExistence(timeout: 3) || !voiceMemo.isHittable { app.swipeUp() }
    XCTAssertTrue(voiceMemo.waitForExistence(timeout: 5), "첫 화면 음성 메모를 누를 수 없습니다")
    // 샘플 음성 메모는 제목이 모두 같아 날짜로 구분한다. 첫 화면 첫 행은 가장 최근 메모(날짜가 하나뿐)다.
    let tappedDate = try XCTUnwrap(dateText(in: voiceMemo.label), "음성 행에서 날짜를 읽지 못했습니다: \(voiceMemo.label)")
    voiceMemo.tap()

    // 음성 목록으로 이동하고, 누른 그 메모의 재생 카드가 펼쳐져 보인다.
    XCTAssertTrue(app.buttons["재생"].waitForExistence(timeout: 5), "재생 카드가 펼쳐지지 않았습니다")
    XCTAssertTrue(app.buttons["재생"].isHittable, "펼친 재생 카드가 화면에 보이지 않습니다")
    let card = app.otherElements["archive.voice.card"]
    XCTAssertTrue(card.staticTexts[tappedDate].exists, "누른 메모(\(tappedDate))가 아닌 다른 메모가 펼쳐졌습니다")
    XCTAssertEqual(app.buttons.matching(identifier: "archive.voice.row").count, 2)
  }

  /// 처음 한 번만 펼친다. 다른 탭에 갔다 돌아오면 다시 펼치지 않는다.
  @MainActor
  func testFocusedVoiceMemoIsNotReexpandedAfterSwitchingTabs() throws {
    openArchive()
    let voiceMemo = app.buttons.matching(identifier: "archive.preview.voice").firstMatch
    if !voiceMemo.waitForExistence(timeout: 3) || !voiceMemo.isHittable { app.swipeUp() }
    voiceMemo.tap()
    XCTAssertTrue(app.buttons["재생"].waitForExistence(timeout: 5))

    app.buttons["사진"].tap()
    app.buttons["음성"].tap()

    XCTAssertTrue(app.buttons.matching(identifier: "archive.voice.row").firstMatch.waitForExistence(timeout: 3))
    XCTAssertFalse(app.buttons["재생"].exists, "다른 탭에 갔다 왔는데 처음 메모가 다시 펼쳐졌습니다")
    XCTAssertEqual(app.buttons.matching(identifier: "archive.voice.row").count, 3)
  }

  /// "10월 28일 (수)" 같은 날짜 부분을 꺼낸다.
  private func dateText(in label: String) -> String? {
    guard let range = label.range(of: #"\d+월 \d+일 \(.\)"#, options: .regularExpression) else { return nil }
    return String(label[range])
  }

  @MainActor
  private func openArchive() {
    let notesTab = app.tabBars.buttons["Notes"].exists ? app.tabBars.buttons["Notes"] : app.buttons["Notes"]
    XCTAssertTrue(notesTab.waitForExistence(timeout: 5))
    notesTab.tap()
    let contactRow = app.buttons["테스트 연락처"].firstMatch
    XCTAssertTrue(contactRow.waitForExistence(timeout: 5))
    contactRow.tap()
    let archiveButton = app.buttons["아카이브"]
    XCTAssertTrue(archiveButton.waitForExistence(timeout: 5))
    archiveButton.tap()
  }
}
