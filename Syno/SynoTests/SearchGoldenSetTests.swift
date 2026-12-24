import Foundation
import Testing
@testable import Syno

/// 검색 포함 규칙을 정답 세트와 경계값으로 고정합니다 (#182).
/// 임베딩은 테스트 대역으로 고정해, 실제 모델 결과와 상관없이 결정적인 규칙만 확인합니다.
/// 실제 임베딩으로 재는 품질은 `SearchGoldenSetSpikeTests`가 기록합니다.
@MainActor
struct SearchGoldenSetTests {
  @Test("키워드 검색어는 정답 노트만 정확히 나온다", arguments: SearchGoldenSet.queries.filter { $0.kind == .keyword })
  func keywordQuery(_ query: SearchGoldenSet.Query) async throws {
    let outcome = try #require(
      try await SearchGoldenSetRunner.run(queries: [query], embeddingProvider: ScriptedEmbeddingProvider()).first
    )

    #expect(outcome.missed.isEmpty, "\(query.text): 빠진 노트 \(outcome.missed.sorted())")
    #expect(outcome.unexpected.isEmpty, "\(query.text): 나오면 안 되는 노트 \(outcome.unexpected.sorted())")
  }

  /// 의미 점수는 (cosine − 0.6) / 0.4이고, 0.15 이상이면 결과에 넣는다. 실제 기준은 cosine 0.66이다.
  /// 한 글자 검색어는 의미 점수가 1이어야 해서, 사실상 키워드 일치만 나온다.
  @Test(
    "의미 점수 기준 경계",
    arguments: [
      ("회의록", 0.65, false),
      ("회의록", 0.67, true),
      ("회의", 0.9, true),
      ("회", 0.9, false),
    ]
  )
  func semanticThreshold(query: String, cosine: Double, isIncluded: Bool) async throws {
    let content = "분기 실적 정리 미팅 메모"
    let provider = ScriptedEmbeddingProvider(vectors: [
      query: [1, 0],
      content: [cosine, (1 - cosine * cosine).squareRoot()],
    ])

    let outcome = try #require(
      try await SearchGoldenSetRunner.run(
        notes: [SearchGoldenSet.Note(key: "note", content: content)],
        queries: [SearchGoldenSet.Query(text: query, kind: .semantic, relevant: ["note"], purpose: "경계")],
        embeddingProvider: provider
      ).first
    )

    #expect(outcome.returned == (isIncluded ? ["note"] : []))
  }

  /// 공백을 뺀 글자 수가 5 미만인 노트는 임베딩 대신 두 글자 단위(bi-gram) 겹침으로 점수를 매긴다.
  /// "식비 정산"과 "회식비"는 {식비, 비정, 정산}과 {회식, 식비}가 하나 겹쳐 1/4 = 0.25로 기준 0.15를 넘는다.
  @Test("짧은 노트는 두 글자 단위 겹침으로 찾는다")
  func shortNoteBiGram() async throws {
    let outcome = try #require(
      try await SearchGoldenSetRunner.run(
        notes: [
          SearchGoldenSet.Note(key: "dinnerCost", content: "회식비"),
          SearchGoldenSet.Note(key: "lunch", content: "점심"),
        ],
        queries: [SearchGoldenSet.Query(text: "식비 정산", kind: .semantic, relevant: ["dinnerCost"], purpose: "bi-gram")],
        embeddingProvider: ScriptedEmbeddingProvider()
      ).first
    )

    #expect(outcome.returned == ["dinnerCost"])
  }
}

/// 정해 둔 글에는 정해 둔 벡터를, 나머지 글에는 서로 겹치지 않는 축을 줍니다.
/// 정해 두지 않은 글끼리는 cosine이 0이라 의미 검색으로 서로 찾지 못합니다.
private actor ScriptedEmbeddingProvider: TextEmbeddingProviding {
  private static let dimension = 128
  private let vectors: [String: [Double]]
  private var axes: [String: Int] = [:]

  init(vectors: [String: [Double]] = [:]) {
    self.vectors = vectors
  }

  func embedding(for text: String) async throws -> [Double] {
    var vector = Array(repeating: 0.0, count: Self.dimension)
    if let scripted = vectors[text] {
      vector.replaceSubrange(0..<scripted.count, with: scripted)
      return vector
    }
    // 앞의 두 칸은 정해 둔 벡터가 쓰므로 그 뒤부터 글마다 한 칸씩 준다.
    let axis = axes[text] ?? (2 + axes.count)
    axes[text] = axis
    vector[axis] = 1
    return vector
  }
}
