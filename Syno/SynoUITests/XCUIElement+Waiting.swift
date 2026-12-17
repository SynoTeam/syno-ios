import XCTest

/// UI 테스트에서 고정 시간 대신 화면 상태를 기다리는 데 쓰는 도구입니다 (#170).
extension XCUIElement {
  func waitUntilHittable(timeout: TimeInterval) -> Bool {
    let predicate = NSPredicate(format: "exists == true AND hittable == true")
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
    return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
  }

  /// 0.3초 간격으로 위치를 재서 두 번 연속 같으면 멈춘 것으로 보고 그 위치를 돌려줍니다.
  func settledFrame(timeout: TimeInterval) -> CGRect? {
    let deadline = Date().addingTimeInterval(timeout)
    var previousFrame = frame
    while Date() < deadline {
      Thread.sleep(forTimeInterval: 0.3)
      let currentFrame = frame
      if abs(currentFrame.minY - previousFrame.minY) < 0.5 {
        return currentFrame
      }
      previousFrame = currentFrame
    }
    return nil
  }

  /// 소프트웨어 키보드 표시 여부는 시뮬레이터 설정에 따라 달라서, 입력창 포커스로 판정합니다.
  func waitForKeyboardFocus(_ hasFocus: Bool, timeout: TimeInterval) -> Bool {
    let predicate = NSPredicate(format: "hasKeyboardFocus == %@", NSNumber(value: hasFocus))
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
    return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
  }
}
