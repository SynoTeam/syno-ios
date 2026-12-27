/// 의미 검색에 쓰는 임베딩 모델 자산을 준비합니다 (#184).
/// 자산은 시스템이 내려받아 관리하므로, 기기에 없을 수 있습니다.
nonisolated protocol EmbeddingAssetPreparing: Sendable {
  /// 자산이 있으면 true를 돌려줍니다. 없으면 내려받기를 요청하고, 받았을 때만 true를 돌려줍니다.
  func prepareAssets() async -> Bool
}
