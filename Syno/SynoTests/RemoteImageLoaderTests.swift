import Foundation
import Testing
import UIKit
@testable import Syno

/// 링크 미리보기 썸네일을 불러오는 규칙입니다 (#161).
/// 네트워크가 잠깐 실패하면 다시 시도하고, 이미지가 아닌 응답은 다시 시도하지 않습니다.
@MainActor
struct RemoteImageLoaderTests {
  private let url = URL(string: "https://example.com/thumb.png")!

  private static let pngData: Data = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2))
    .pngData { context in
      UIColor.red.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
    }

  @Test("처음에 실패해도 다시 시도해서 불러온다")
  func retriesAfterFailure() async {
    let fetcher = FetcherStub(results: [.failure(URLError(.timedOut)), .success(Self.pngData)])
    let loader = RemoteImageLoader(maxAttempts: 3, retryDelay: .zero, fetch: fetcher.fetch)

    let image = await loader.load(url)

    #expect(image != nil)
    #expect(fetcher.callCount == 2)
  }

  @Test("정해진 횟수만큼 실패하면 포기한다")
  func givesUpAfterMaxAttempts() async {
    let fetcher = FetcherStub(results: Array(repeating: .failure(URLError(.notConnectedToInternet)), count: 5))
    let loader = RemoteImageLoader(maxAttempts: 3, retryDelay: .zero, fetch: fetcher.fetch)

    let image = await loader.load(url)

    #expect(image == nil)
    #expect(fetcher.callCount == 3)
  }

  @Test("이미지가 아닌 응답(만료 안내 페이지 등)은 다시 시도하지 않는다")
  func doesNotRetryNonImageData() async {
    let fetcher = FetcherStub(results: [.success(Data("<html>403</html>".utf8)), .success(Self.pngData)])
    let loader = RemoteImageLoader(maxAttempts: 3, retryDelay: .zero, fetch: fetcher.fetch)

    let image = await loader.load(url)

    #expect(image == nil)
    #expect(fetcher.callCount == 1)
  }

  @Test("한 번 불러온 이미지는 다시 받지 않는다(스크롤로 카드가 다시 보일 때)")
  func reusesLoadedImage() async {
    let fetcher = FetcherStub(results: [.success(Self.pngData), .success(Self.pngData)])
    let loader = RemoteImageLoader(maxAttempts: 3, retryDelay: .zero, fetch: fetcher.fetch)

    _ = await loader.load(url)
    let cached = loader.cachedImage(for: url)
    let image = await loader.load(url)

    #expect(cached != nil)
    #expect(image != nil)
    #expect(fetcher.callCount == 1)
  }

  @Test("불러오기가 취소되면 다시 시도하지 않는다(카드가 화면에서 사라진 경우)")
  func stopsWhenCancelled() async {
    let fetcher = FetcherStub(results: Array(repeating: .failure(URLError(.cancelled)), count: 5))
    let loader = RemoteImageLoader(maxAttempts: 3, retryDelay: .zero, fetch: fetcher.fetch)

    let image = await loader.load(url)

    #expect(image == nil)
    #expect(fetcher.callCount == 1)
  }
}

@MainActor
private final class FetcherStub {
  private var results: [Result<Data, Error>]
  private(set) var callCount = 0

  init(results: [Result<Data, Error>]) {
    self.results = results
  }

  func fetch(_ url: URL) async throws -> Data {
    callCount += 1
    return try results.removeFirst().get()
  }
}
