import CoreGraphics
import Testing
@testable import Syno

/// 사진 미리보기를 아래로 끌어 닫는 규칙입니다 (#150, QA 피드백 5번).
struct PhotoDismissDragTests {
  @Test("충분히 끌었거나 빠르게 내렸으면 닫고, 아니면 제자리로 돌아간다", arguments: [
    // (끈 거리, 손을 뗄 때 아래 방향 속도, 닫힘)
    (0.0, 0.0, false),
    (119.0, 0.0, false),
    (120.0, 0.0, true),
    (300.0, 0.0, true),
    // 짧게 끌어도 빠르게 튕기면 닫는다
    (40.0, 1_000.0, true),
    (40.0, 999.0, false),
    // 많이 끌었어도 위로 되돌리며 놓으면 닫지 않는다
    (200.0, -300.0, false),
    // 위로 끈 경우는 닫지 않는다
    (-200.0, 0.0, false),
  ] as [(CGFloat, CGFloat, Bool)])
  func shouldDismiss(translation: CGFloat, velocity: CGFloat, expected: Bool) {
    #expect(PhotoDismissDrag.shouldDismiss(translation: translation, velocity: velocity) == expected)
  }

  @Test("배경과 버튼은 끄는 만큼 흐려지되 완전히 사라지지 않는다", arguments: [
    (0.0, 1.0),
    (150.0, 0.5),
    (300.0, 0.2),
    (1_000.0, 0.2),
    (-100.0, 1.0),
  ] as [(CGFloat, Double)])
  func chromeOpacity(translation: CGFloat, expected: Double) {
    #expect(abs(PhotoDismissDrag.chromeOpacity(translation: translation) - expected) < 0.001)
  }

  @Test("사진은 끄는 만큼 조금 작아지고, 위로 끌면 크기가 그대로다", arguments: [
    (0.0, 1.0),
    (300.0, 0.85),
    (1_000.0, 0.85),
    (-100.0, 1.0),
  ] as [(CGFloat, Double)])
  func photoScale(translation: CGFloat, expected: Double) {
    #expect(abs(PhotoDismissDrag.photoScale(translation: translation) - expected) < 0.001)
  }

  @Test("사진은 아래로는 손을 따라가고, 위로는 조금만 따라간다", arguments: [
    (80.0, 80.0),
    (0.0, 0.0),
    (-100.0, -20.0),
  ] as [(CGFloat, CGFloat)])
  func offset(translation: CGFloat, expected: CGFloat) {
    #expect(PhotoDismissDrag.offset(translation: translation) == expected)
  }
}
