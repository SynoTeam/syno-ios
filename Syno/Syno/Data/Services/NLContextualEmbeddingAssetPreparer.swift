import NaturalLanguage
import OSLog

/// 한국어 NLContextualEmbedding 자산을 확인하고, 없으면 시스템에 내려받기를 요청합니다 (#184).
/// 요청하지 않으면 자산이 없는 기기에서 의미 검색이 아무 표시 없이 키워드 + bi-gram으로만 동작합니다.
struct NLContextualEmbeddingAssetPreparer: EmbeddingAssetPreparing {
  private let logger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "Syno",
    category: "EmbeddingAssets"
  )

  func prepareAssets() async -> Bool {
    guard let model = NLContextualEmbedding(language: .korean) else {
      logger.notice("Korean contextual embedding model is unsupported")
      return false
    }
    if model.hasAvailableAssets { return true }

    do {
      let result = try await model.requestAssets()
      switch result {
      case .available:
        logger.notice("Korean contextual embedding assets became available")
        return true
      case .notAvailable:
        logger.notice("Korean contextual embedding assets are not available")
        return false
      case .error:
        logger.notice("Korean contextual embedding assets request returned an error")
        return false
      @unknown default:
        return false
      }
    } catch {
      // 시뮬레이터에서는 모델 컴파일이 실패한다(NLNaturalLanguageErrorDomain 7).
      logger.notice(
        "Korean contextual embedding assets request failed: \(error.localizedDescription, privacy: .public)"
      )
      return false
    }
  }
}
