import CoreGraphics

/// 사진 미리보기를 아래로 끌어 닫는 규칙입니다(카카오톡처럼) (#150).
/// 끄는 동안 사진은 손을 따라 내려오며 조금 작아지고, 배경과 버튼은 흐려집니다.
enum PhotoDismissDrag {
  /// 이만큼 끌고 놓으면 닫습니다.
  static let dismissDistance: CGFloat = 120
  /// 짧게 끌어도 이 속도(pt/s) 이상으로 내리면 닫습니다.
  static let dismissVelocity: CGFloat = 1_000
  /// 흐려짐·작아짐이 끝까지 진행되는 거리입니다.
  private static let fullEffectDistance: CGFloat = 300

  static func shouldDismiss(translation: CGFloat, velocity: CGFloat) -> Bool {
    // 위로 되돌리며 놓으면 닫지 않는다.
    guard translation > 0, velocity >= 0 else { return false }
    return translation >= dismissDistance || velocity >= dismissVelocity
  }

  /// 배경과 아래 버튼의 불투명도입니다. 완전히 사라지지 않게 0.2에서 멈춥니다.
  static func chromeOpacity(translation: CGFloat) -> Double {
    max(0.2, 1 - Double(progress(translation)))
  }

  /// 사진 크기 비율입니다. 끝까지 끌면 85%가 됩니다.
  static func photoScale(translation: CGFloat) -> Double {
    1 - 0.15 * Double(progress(translation))
  }

  /// 사진이 움직이는 거리입니다. 위로 끌면 닫히지 않는다는 걸 알 수 있게 조금만 따라갑니다.
  static func offset(translation: CGFloat) -> CGFloat {
    translation >= 0 ? translation : translation * 0.2
  }

  private static func progress(_ translation: CGFloat) -> CGFloat {
    min(max(translation, 0) / fullEffectDistance, 1)
  }
}
