import Foundation

/// 메시지에서 링크 미리보기를 가져올 주소를 고르는 규칙입니다 (#146).
enum LinkPreviewURL {
  /// 메시지의 첫 웹 주소입니다. 웹 주소(http, https)가 아니면 nil입니다.
  ///
  /// "naver.com"처럼 scheme 없이 쓴 주소는 주소 인식기가 http://를 붙이는데, iOS 보안 정책(ATS)이
  /// http 요청을 막아 미리보기를 가져오지 못합니다. 사용자가 http://를 직접 쓰지 않았다면 https로 요청합니다.
  /// 사용자가 직접 쓴 scheme은 https를 지원하지 않는 사이트일 수 있어 바꾸지 않습니다.
  static func previewURL(in text: String) -> URL? {
    // 이메일(mailto:) 등 웹이 아닌 주소는 건너뛰고, 글 순서대로 첫 웹 주소를 고른다.
    guard
      let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue),
      let (match, url, scheme) = detector
        .matches(in: text, range: NSRange(text.startIndex..., in: text))
        .lazy
        .compactMap({ match -> (NSTextCheckingResult, URL, String)? in
          guard let url = match.url, let scheme = url.scheme?.lowercased(),
                scheme == "http" || scheme == "https" else { return nil }
          return (match, url, scheme)
        })
        .first
    else {
      return nil
    }

    let matchedText = (text as NSString).substring(with: match.range)
    // 주소가 scheme으로 시작하는지만 본다. 쿼리 안의 ://(예: ?next=https://...)는 사용자가 쓴 scheme이 아니다.
    let hasWrittenScheme = matchedText.lowercased().hasPrefix("\(scheme)://")
    guard !hasWrittenScheme, scheme == "http" else { return url }

    var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    components?.scheme = "https"
    return components?.url ?? url
  }

  /// 미리보기를 가져올 때 실제로 요청할 주소입니다. 채팅에 보이는 주소와 카드가 여는 주소는 바꾸지 않습니다.
  ///
  /// PC용 네이버 블로그 글(`blog.naver.com/{아이디}/{글번호}`)은 본문이 iframe 안에 있어 바깥 페이지에
  /// og:title·og:image가 없습니다. 같은 글의 모바일 주소(`m.blog.naver.com/{아이디}/{글번호}`)로 요청합니다 (#161).
  /// 모바일 페이지의 og:url은 원래 PC 주소라 카드가 여는 주소도 그대로입니다.
  static func requestURL(for url: URL) -> URL {
    // 사용자 정보·포트가 붙은 주소는 다른 호스트로 넘기지 않도록 바꾸지 않는다.
    guard url.host?.lowercased() == "blog.naver.com",
          url.user == nil, url.password == nil, url.port == nil,
          var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else { return url }
    let segments = components.path.split(separator: "/", omittingEmptySubsequences: true)
    guard segments.count == 2,
          !segments[0].contains("."),
          segments[1].allSatisfy({ $0.isASCII && $0.isNumber })
    else { return url }
    components.scheme = "https"
    components.host = "m.blog.naver.com"
    components.path = "/\(segments[0])/\(segments[1])"
    return components.url ?? url
  }
}

