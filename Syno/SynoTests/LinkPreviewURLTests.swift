import Foundation
import Testing
@testable import Syno

/// 메시지에서 미리보기를 가져올 주소를 고르는 규칙입니다 (#146).
/// iOS는 보안 정책(ATS)으로 http 요청을 막으므로, 사용자가 http://를 직접 쓰지 않은 주소는 https로 요청합니다.
struct LinkPreviewURLTests {
  @Test("주소만 붙인 링크는 https로, 사용자가 쓴 scheme은 그대로", arguments: [
    // 주소만 보낸 경우: 인식기가 http를 붙이지만 https로 요청한다
    ("naver.com", "https://naver.com"),
    ("www.naver.com", "https://www.naver.com"),
    ("m.blog.naver.com/abc?x=1", "https://m.blog.naver.com/abc?x=1"),
    ("보세요 naver.com 여기", "https://naver.com"),
    // 쿼리 안의 ://는 사용자가 쓴 scheme이 아니다
    ("example.com/?next=https://other.test", "https://example.com/?next=https://other.test"),
    ("naver.com/a?u=http://b.com", "https://naver.com/a?u=http://b.com"),
    // 사용자가 직접 쓴 scheme은 바꾸지 않는다(https를 지원하지 않는 사이트)
    ("https://naver.com", "https://naver.com"),
    ("http://example.com", "http://example.com"),
    ("HTTP://Example.com/a", "HTTP://Example.com/a"),
    ("링크 http://example.com/page 확인", "http://example.com/page"),
    // 앞에 이메일 주소가 있어도 뒤의 웹 주소로 미리보기를 가져온다
    ("test@naver.com https://example.com", "https://example.com"),
    ("메일 a@b.com 사이트 naver.com", "https://naver.com"),
  ])
  func previewURL(text: String, expected: String) {
    #expect(LinkPreviewURL.previewURL(in: text)?.absoluteString == expected)
  }

  @Test("웹 주소가 아니면 미리보기를 가져오지 않는다", arguments: [
    "안녕하세요",
    "",
    "test@naver.com",
    "010-1234-5678",
  ])
  func noPreviewURL(text: String) {
    #expect(LinkPreviewURL.previewURL(in: text) == nil)
  }

  /// PC용 네이버 블로그 글은 본문이 iframe 안에 있어 바깥 페이지에 og 태그가 없습니다.
  /// 미리보기를 가져올 때만 모바일 글 주소로 바꿔 요청합니다 (#161).
  @Test("PC용 네이버 블로그 글 주소는 모바일 주소로 요청한다", arguments: [
    ("https://blog.naver.com/abc/223456789", "https://m.blog.naver.com/abc/223456789"),
    ("http://blog.naver.com/abc/223456789", "https://m.blog.naver.com/abc/223456789"),
    ("https://blog.naver.com/abc/223456789/", "https://m.blog.naver.com/abc/223456789"),
    ("https://blog.naver.com/abc/223456789?fromRss=true&trackingCode=rss", "https://m.blog.naver.com/abc/223456789?fromRss=true&trackingCode=rss"),
    ("https://BLOG.Naver.com/abc_1-x/223456789", "https://m.blog.naver.com/abc_1-x/223456789"),
  ])
  func naverBlogRequestURL(url: String, expected: String) throws {
    let url = try #require(URL(string: url))
    #expect(LinkPreviewURL.requestURL(for: url).absoluteString == expected)
  }

  @Test("네이버 블로그 글 주소가 아니면 그대로 요청한다", arguments: [
    "https://m.blog.naver.com/abc/223456789",
    "https://blog.naver.com/PostView.naver?blogId=abc&logNo=223456789",
    "https://blog.naver.com/abc",
    "https://blog.naver.com/abc/",
    "https://blog.naver.com/abc/category",
    "https://blog.naver.com/abc/223456789/extra",
    "https://section.blog.naver.com/abc/223456789",
    "https://blog.naver.com.example.com/abc/223456789",
    "https://example.com/abc/223456789",
    "https://naver.com",
    // 사용자 정보나 포트가 붙은 주소는 다른 호스트로 넘기지 않는다
    "https://user:pass@blog.naver.com/abc/223456789",
    "https://blog.naver.com:8080/abc/223456789",
  ])
  func unchangedRequestURL(url: String) throws {
    let url = try #require(URL(string: url))
    #expect(LinkPreviewURL.requestURL(for: url) == url)
  }
}
