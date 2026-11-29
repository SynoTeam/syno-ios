import ObjectiveC
import SwiftUI
import UIKit

/// 시스템 뒤로가기 버튼 대신 앱 아이콘 에셋(24×24)의 뒤로가기 버튼을 보여줍니다.
private struct SynoBackButtonModifier: ViewModifier {
  @Environment(\.dismiss) private var dismiss
  let isHidden: Bool

  func body(content: Content) -> some View {
    content
      .navigationBarBackButtonHidden(true)
      .toolbar {
        if !isHidden {
          ToolbarItem(placement: .topBarLeading) {
            Button {
              dismiss()
            } label: {
              Image(.chevronLeft)
                .resizable()
                .renderingMode(.template)
                .frame(width: 24, height: 24)
                // `<`는 꼭짓점이 왼쪽이라 정중앙에 두면 오른쪽으로 쏠려 보여, 시스템 뒤로가기처럼 살짝 왼쪽으로 보정한다.
                .offset(x: -1)
            }
            .accessibilityLabel("뒤로")
          }
        }
      }
      // 뒤로가기 버튼을 숨긴 동안(선택 모드 등)은 밀어서 뒤로 가기도 막는다 (#150).
      .background(PopGestureBlocker(isBlocked: isHidden))
  }
}

extension View {
  /// 시스템 뒤로가기 버튼을 숨기고 앱 아이콘의 뒤로가기 버튼을 붙입니다.
  /// 선택 모드처럼 뒤로가기를 막아야 할 때는 `isHidden`을 `true`로 둡니다. 이때 밀어서 뒤로 가기도 막힙니다.
  func synoBackButton(isHidden: Bool = false) -> some View {
    modifier(SynoBackButtonModifier(isHidden: isHidden))
  }
}

/// 이 화면이 보이는 동안 내비게이션 컨트롤러의 밀어서 뒤로 가기를 막거나 풉니다.
private struct PopGestureBlocker: UIViewControllerRepresentable {
  let isBlocked: Bool

  func makeUIViewController(context: Context) -> Controller {
    Controller()
  }

  func updateUIViewController(_ controller: Controller, context: Context) {
    controller.isBlocked = isBlocked
  }

  final class Controller: UIViewController {
    var isBlocked = false {
      didSet { apply() }
    }

    override func viewWillAppear(_ animated: Bool) {
      super.viewWillAppear(animated)
      apply()
    }

    override func viewWillDisappear(_ animated: Bool) {
      super.viewWillDisappear(animated)
      navigationController?.isPopGestureBlocked = false
    }

    private func apply() {
      navigationController?.isPopGestureBlocked = isBlocked
    }
  }
}

private var popGestureBlockedKey: UInt8 = 0

extension UINavigationController {
  /// 밀어서 뒤로 가기를 잠시 막을지입니다. 뒤로가기 버튼을 숨긴 화면이 켜고 끕니다.
  fileprivate var isPopGestureBlocked: Bool {
    get { (objc_getAssociatedObject(self, &popGestureBlockedKey) as? Bool) ?? false }
    set { objc_setAssociatedObject(self, &popGestureBlockedKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
  }
}

/// 시스템 뒤로가기 버튼을 숨겨도 밀어서 뒤로 가는 제스처가 계속 동작하게 합니다.
/// 버튼을 숨기면 iOS가 가장자리 스와이프와 iOS 26의 화면 가운데 스와이프를 모두 끄므로 둘 다 다시 켭니다 (#150).
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
  override open func viewDidLoad() {
    super.viewDidLoad()
    interactivePopGestureRecognizer?.delegate = self
    interactiveContentPopGestureRecognizer?.delegate = self
  }

  /// 시스템이 하던 기본 판단을 대신합니다.
  /// - 돌아갈 화면이 있을 때만
  /// - 화면 전환이 진행 중이 아닐 때만(전환 중에 다시 밀면 화면이 꼬임)
  /// - 뒤로가기 버튼을 숨긴 화면(선택 모드 등)이 아닐 때만
  public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    viewControllers.count > 1 && transitionCoordinator == nil && !isPopGestureBlocked
  }
}
