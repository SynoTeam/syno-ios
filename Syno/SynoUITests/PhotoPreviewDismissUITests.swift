import XCTest

/// 사진 미리보기를 아래로 끌어 닫는 동작을 고정합니다 (#150, QA 피드백 5번).
/// 아카이브 사진 목록에서 엽니다. 채팅에서 여는 미리보기도 같은 화면(PhotoPreviewView)입니다.
final class PhotoPreviewDismissUITests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchArguments = ["-UITestFixtures"]
    app.launch()
  }

  @MainActor
  func testDraggingPhotoDownClosesPreview() throws {
    openPhotoPreview()

    dragPhoto(toY: 0.85)

    XCTAssertTrue(app.buttons["삭제"].waitForNonExistence(timeout: 3), "아래로 끌었는데 사진 미리보기가 닫히지 않았습니다")
    XCTAssertTrue(app.buttons.matching(identifier: "사진 크게 보기").firstMatch.exists, "사진 목록으로 돌아오지 않았습니다")
  }

  @MainActor
  func testShortDragKeepsPreview() throws {
    openPhotoPreview()

    dragPhoto(toY: 0.47, velocity: .slow)

    XCTAssertTrue(app.buttons["삭제"].waitForExistence(timeout: 2), "조금만 끌었는데 사진 미리보기가 닫혔습니다")
  }

  /// 사진 가운데(화면 40% 높이)에서 아래로 끈다.
  @MainActor
  private func dragPhoto(toY endY: CGFloat, velocity: XCUIGestureVelocity = .default) {
    let window = app.windows.firstMatch
    window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
      .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: endY)), withVelocity: velocity, thenHoldForDuration: 0)
  }

  /// 노트 탭 → 샘플 채팅 → 아카이브 → 사진 "더 보기" → 첫 사진
  @MainActor
  private func openPhotoPreview() {
    let notesTab = app.tabBars.buttons["Notes"].exists ? app.tabBars.buttons["Notes"] : app.buttons["Notes"]
    XCTAssertTrue(notesTab.waitForExistence(timeout: 5))
    notesTab.tap()
    let contactRow = app.buttons["테스트 연락처"].firstMatch
    XCTAssertTrue(contactRow.waitForExistence(timeout: 5))
    contactRow.tap()
    let archiveButton = app.buttons["아카이브"]
    XCTAssertTrue(archiveButton.waitForExistence(timeout: 5))
    archiveButton.tap()
    let morePhotos = app.buttons["archive.more.photos"]
    XCTAssertTrue(morePhotos.waitForExistence(timeout: 5))
    if !morePhotos.isHittable { app.swipeUp() }
    morePhotos.tap()
    let photo = app.buttons.matching(identifier: "사진 크게 보기").firstMatch
    XCTAssertTrue(photo.waitForExistence(timeout: 5))
    photo.tap()
    XCTAssertTrue(app.buttons["삭제"].waitForExistence(timeout: 5), "사진 미리보기가 열리지 않았습니다")
  }
}
