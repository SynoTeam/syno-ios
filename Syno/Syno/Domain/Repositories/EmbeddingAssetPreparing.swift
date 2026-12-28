/// 의미 검색에 쓰는 임베딩 모델 자산을 준비합니다 (#184).
/// 자산은 시스템이 내려받아 관리하므로, 기기에 없을 수 있습니다.
nonisolated protocol EmbeddingAssetPreparing: Sendable {
  /// 자산이 있으면 true를 돌려줍니다. 없으면 내려받기를 요청하고, 받았을 때만 true를 돌려줍니다.
  func prepareAssets() async -> Bool
}

#if DEBUG
/// 테스트 호스트 앱용입니다. 자산을 요청하지 않고 준비되지 않은 것으로 답합니다.
/// 시뮬레이터에서는 자산을 받을 수 없어, 요청해도 시스템 작업만 늘고 결과는 같습니다.
struct UnavailableEmbeddingAssetPreparer: EmbeddingAssetPreparing {
  func prepareAssets() async -> Bool { false }
}
#endif
