import SwiftUI
import UIKit

/// 웹 이미지를 불러와 보여 줍니다. 링크 미리보기 썸네일에 씁니다 (#161).
///
/// `AsyncImage`는 한 번 실패하면 다시 시도하지 않고, 불러온 이미지를 기억하지 않아 스크롤할 때마다 새로 받습니다.
/// 채팅처럼 스크롤 목록 안에서는 받는 도중 화면 밖으로 나가 취소되면 빈 채로 남기도 했습니다.
/// 이 뷰는 화면에 다시 보일 때 이어서 불러오고(`task(id:)`), 잠깐의 실패는 다시 시도하며, 불러온 이미지는 기억합니다.
///
/// `AsyncImage`처럼 화면 표시용 로더라 공용 로더(`RemoteImageLoader.shared`)를 직접 씁니다(생성자 주입 규칙의 예외).
/// 저장·데이터 접근은 하지 않고, 테스트는 로더에 대역 fetch를 넣어 규칙을 확인합니다.
struct RemoteImage<Content: View, Placeholder: View, Failure: View>: View {
  let url: URL
  @ViewBuilder let content: (Image) -> Content
  @ViewBuilder let placeholder: () -> Placeholder
  /// 끝내 불러오지 못했을 때 보여 줍니다.
  @ViewBuilder let failure: () -> Failure

  /// 불러온 이미지와 그 주소입니다. 같은 뷰가 다른 주소로 재사용되면 주소가 달라 쓰지 않습니다.
  @State private var loaded: (url: URL, image: UIImage)?
  /// 끝내 불러오지 못한 주소입니다.
  @State private var failedURL: URL?

  init(
    url: URL,
    @ViewBuilder content: @escaping (Image) -> Content,
    @ViewBuilder placeholder: @escaping () -> Placeholder,
    @ViewBuilder failure: @escaping () -> Failure
  ) {
    self.url = url
    self.content = content
    self.placeholder = placeholder
    self.failure = failure
  }

  /// 지금 주소의 이미지입니다. 이미 불러온 이미지는 기억해 둔 것을 바로 보여 줘 스크롤할 때 깜빡이지 않게 한다.
  private var image: UIImage? {
    if let loaded, loaded.url == url { return loaded.image }
    return RemoteImageLoader.shared.cachedImage(for: url)
  }

  var body: some View {
    Group {
      if let image {
        content(Image(uiImage: image))
      } else if failedURL == url {
        failure()
      } else {
        placeholder()
      }
    }
    // 화면에서 사라지면 취소되고, 다시 보이면 다시 불러온다. 주소가 바뀌어도 새로 불러온다.
    // 끝내 실패한 주소도 다시 보이면 다시 요청한다. 그사이 네트워크가 돌아왔을 수 있고, 오프라인이면 바로 실패해 부담이 작다.
    .task(id: url) {
      if loaded?.url == url { return }
      // 기억해 둔 이미지를 찾았으면 이 뷰에도 담아 둔다. 나중에 NSCache가 비워도 회색 칸으로 돌아가지 않게 한다.
      if let cached = RemoteImageLoader.shared.cachedImage(for: url) {
        loaded = (url, cached)
        return
      }
      let requestedURL = url
      let result = await RemoteImageLoader.shared.load(requestedURL)
      guard !Task.isCancelled, requestedURL == url else { return }
      if let result {
        loaded = (requestedURL, result)
        failedURL = nil
      } else {
        failedURL = requestedURL
      }
    }
  }
}

/// 웹 이미지를 받아 기억해 두는 곳입니다. 화면 표시용이라 메모리에만 기억합니다.
/// 받은 응답은 URLSession의 기본 캐시에도 남습니다.
@MainActor
final class RemoteImageLoader {
  static let shared = RemoteImageLoader()

  private let cache = NSCache<NSURL, UIImage>()
  private let maxAttempts: Int
  private let retryDelay: Duration
  private let fetch: (URL) async throws -> Data

  /// - Parameters:
  ///   - maxAttempts: 처음 시도를 포함한 최대 시도 횟수입니다.
  ///   - retryDelay: 다시 시도하기 전 기다리는 시간입니다. 시도할 때마다 이만큼씩 늘어납니다.
  init(
    maxAttempts: Int = 3,
    retryDelay: Duration = .seconds(1),
    fetch: @escaping (URL) async throws -> Data = { try await URLSession.shared.data(from: $0).0 }
  ) {
    self.maxAttempts = maxAttempts
    self.retryDelay = retryDelay
    self.fetch = fetch
    cache.countLimit = 200
  }

  func cachedImage(for url: URL) -> UIImage? {
    cache.object(forKey: url as NSURL)
  }

  /// 이미지를 불러옵니다. 끝내 불러오지 못했거나 취소되면 nil입니다.
  /// - 네트워크 실패는 다시 시도합니다.
  /// - 이미지가 아닌 응답(만료·차단 안내 페이지 등)은 다시 받아도 같으므로 다시 시도하지 않습니다.
  /// - 취소되면(카드가 화면 밖으로 나감) 바로 멈춥니다. 다시 보이면 화면이 새로 부릅니다.
  func load(_ url: URL) async -> UIImage? {
    if let cached = cachedImage(for: url) { return cached }
    for attempt in 1...max(maxAttempts, 1) {
      do {
        let data = try await fetch(url)
        guard let image = UIImage(data: data) else { return nil }
        // 그리기 전에 메인 스레드 밖에서 미리 풀어 둔다. 큰 이미지가 스크롤 중에 풀리며 끊기지 않게 한다.
        let prepared = await image.byPreparingForDisplay() ?? image
        cache.setObject(prepared, forKey: url as NSURL)
        return prepared
      } catch {
        if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { return nil }
        guard attempt < maxAttempts else { return nil }
        try? await Task.sleep(for: retryDelay * attempt)
        if Task.isCancelled { return nil }
      }
    }
    return nil
  }
}
