import NaturalLanguage
import XCTest
@testable import Syno

/// 골든 세트로 검색 품질을 기록합니다 (#182).
/// 결과가 기기·OS·모델 자산에 따라 달라지므로 통과·실패 기준을 두지 않고 기록만 합니다.
/// Spike 플랜에서만 실행합니다: `-testPlan Spike -only-testing:SynoTests/SearchGoldenSetSpikeTests`
final class SearchGoldenSetSpikeTests: XCTestCase {
  /// 실제 임베딩(NLContextualTextEmbedding)으로 잽니다. 자산이 없으면 먼저 내려받기를 요청합니다.
  @MainActor
  func testMeasureSearchQualityWithContextualEmbedding() async throws {
    guard let model = NLContextualEmbedding(language: .korean) else {
      throw XCTSkip("한국어 임베딩 모델이 없어 측정하지 않습니다")
    }
    // 시뮬레이터에서는 모델 컴파일이 실패해(NLNaturalLanguageErrorDomain 7) 실기기에서만 잴 수 있다.
    if !model.hasAvailableAssets {
      do {
        let result = try await model.requestAssets()
        print("SearchGoldenSet contextual assets request result=\(result)")
      } catch {
        throw XCTSkip("한국어 임베딩 자산을 받지 못해 측정하지 않습니다: \(error)")
      }
    }
    let provider = NLContextualTextEmbeddingProvider()
    // 자산이 없으면 검색 색인이 조용히 bi-gram으로 바뀌어 의미 검색을 잰 것처럼 보이므로, 먼저 확인한다.
    do {
      _ = try await provider.embedding(for: "임베딩 자산 확인")
    } catch {
      throw XCTSkip("한국어 임베딩을 쓸 수 없어 측정하지 않습니다: \(error)")
    }

    try await measure(title: "contextual \(model.modelIdentifier)", provider: provider)
  }

  /// 임베딩 자산이 없는 기기가 쓰는 경로(키워드 + bi-gram)를 잽니다.
  @MainActor
  func testMeasureSearchQualityWithoutEmbeddingAssets() async throws {
    try await measure(title: "bi-gram fallback", provider: UnavailableEmbeddingProvider())
  }

  @MainActor
  private func measure(title: String, provider: any TextEmbeddingProviding) async throws {
    let outcomes = try await SearchGoldenSetRunner.run(embeddingProvider: provider)

    var lines = ["종류\t재현율\t정밀도\t검색어\t빠진 노트\t더 나온 노트"]
    for outcome in outcomes {
      lines.append([
        outcome.query.kind.rawValue,
        String(format: "%.2f", outcome.recall),
        String(format: "%.2f", outcome.precision),
        outcome.query.text,
        outcome.missed.sorted().joined(separator: ","),
        outcome.unexpected.sorted().joined(separator: ","),
      ].joined(separator: "\t"))
    }
    for kind in [SearchGoldenSet.Kind.keyword, .semantic] {
      let group = outcomes.filter { $0.query.kind == kind }
      guard !group.isEmpty else { continue }
      // 정답이 없는 검색어는 재현율에서, 아무것도 안 나온 검색어는 정밀도에서 뺀다. 넣으면 1로 쳐져 평균이 부풀려진다.
      let withRelevant = group.filter { !$0.query.relevant.isEmpty }
      let withResults = group.filter { !$0.returned.isEmpty }
      let exact = group.filter { $0.missed.isEmpty && $0.unexpected.isEmpty }.count
      lines.append(
        "합계 \(kind.rawValue): 검색어 \(group.count)개, 정확히 맞힘 \(exact)개, "
          + "평균 재현율 \(average(withRelevant.map(\.recall))) (정답 있는 검색어 \(withRelevant.count)개), "
          + "평균 정밀도 \(average(withResults.map(\.precision))) (결과 있는 검색어 \(withResults.count)개)"
      )
    }
    let report = lines.joined(separator: "\n")
    print("SearchGoldenSet report [\(title)]\n\(report)\nSearchGoldenSet report end")
    add(XCTAttachment(string: report))
  }
}

private func average(_ values: [Double]) -> String {
  values.isEmpty ? "-" : String(format: "%.2f", values.reduce(0, +) / Double(values.count))
}

private struct UnavailableEmbeddingProvider: TextEmbeddingProviding {
  func embedding(for text: String) async throws -> [Double] {
    throw TextEmbeddingError.assetsUnavailable
  }
}
