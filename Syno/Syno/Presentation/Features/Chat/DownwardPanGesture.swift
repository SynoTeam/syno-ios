import SwiftUI
import UIKit

/// 아래로 미는 세로 드래그에서만 시작하는 제스처입니다 (#150).
/// SwiftUI `DragGesture`는 방향과 상관없이 드래그를 잡아가서 사진 좌우 넘기기를 막을 수 있습니다.
/// 이 제스처는 아래 방향이 확실할 때만 시작해 좌우 넘기기와 겹치지 않습니다(`LeftwardPanGesture`와 같은 방식).
struct DownwardPanGesture: UIGestureRecognizerRepresentable {
  /// 세로로 움직인 거리(위로 끌면 음수)를 전달합니다.
  let onChanged: (CGFloat) -> Void
  /// 끝난 거리와 손을 뗄 때 세로 속도(pt/s, 아래가 양수)를 전달합니다.
  let onEnded: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

  func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
    Coordinator()
  }

  func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
    let recognizer = UIPanGestureRecognizer()
    recognizer.delegate = context.coordinator
    recognizer.cancelsTouchesInView = false
    return recognizer
  }

  func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
    let translation = recognizer.translation(in: recognizer.view).y
    switch recognizer.state {
    case .began, .changed:
      onChanged(translation)
    case .ended:
      onEnded(translation, recognizer.velocity(in: recognizer.view).y)
    case .cancelled, .failed:
      onEnded(0, 0)
    default:
      break
    }
  }

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return false }
      // 아래 방향이면서 가로보다 확실히 세로일 때만 시작한다.
      let velocity = pan.velocity(in: view)
      return velocity.y > 0 && abs(velocity.y) > abs(velocity.x) * 1.3
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      true
    }
  }
}
