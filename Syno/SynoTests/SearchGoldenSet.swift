import Foundation
import SwiftData
import Testing
@testable import Syno

/// 검색 품질을 재는 정답 세트입니다 (#182).
/// 검색어마다 "나와야 할 노트"를 사람이 정해 두고, 실제 검색 결과와 비교합니다.
/// 노트 내용은 모두 지어낸 것이며 실제 개인 데이터를 쓰지 않습니다.
enum SearchGoldenSet {
  struct Note: Sendable {
    let key: String
    var contactName = "골든 연락처"
    var content = ""
    /// 사진 노트의 이미지 분석 결과입니다. nil이면 사진 노트가 아닙니다.
    var imageLabels: [String]?
    var ocrText = ""
    /// 음성 노트의 전사입니다. nil이면 음성 노트가 아닙니다.
    var transcript: String?
    var fileName: String?
  }

  enum Kind: String, Sendable {
    /// 키워드 일치만으로 정답이 나와야 하는 검색어입니다. 단위 테스트가 정확히 확인합니다.
    case keyword
    /// 의미 검색(임베딩)이 있어야 정답이 나오는 검색어입니다. 측정 하네스에서 기록만 합니다.
    case semantic
  }

  struct Query: Sendable, CustomTestStringConvertible {
    let text: String
    let kind: Kind
    /// 이 검색어로 나와야 할 노트입니다. 여기에 없는 노트가 나오면 정밀도가 떨어집니다.
    /// 지금 검색이 찾을 수 있는지가 아니라 사용자가 기대하는 결과로 정합니다. 못 찾으면 그대로 빈틈으로 기록됩니다.
    let relevant: Set<String>
    let purpose: String

    var testDescription: String { "\(text) (\(purpose))" }
  }

  /// 사진 라벨을 한국어로 바꾸는 사전입니다. 앱 사전 대신 고정해서 결과가 사전 변경에 흔들리지 않게 합니다.
  static let labelTranslations = [
    "cafe": "카페",
    "coffee": "커피",
    "document": "문서",
  ]

  static let notes: [Note] = [
    Note(key: "meeting", contactName: "김민수", content: "다음 주 화요일 오후 3시에 분기 실적 회의, 발표 자료 준비하기"),
    Note(key: "allergy", contactName: "김민수", content: "민수는 땅콩 알레르기가 있음. 회식 장소 고를 때 주의"),
    Note(key: "birthday", contactName: "이지은", content: "지은이 생일 3월 14일, 선물은 향초를 좋아함"),
    Note(key: "cafePhoto", contactName: "이지은", imageLabels: ["cafe", "coffee"], ocrText: "블루문 커피 강남점"),
    Note(key: "receiptPhoto", imageLabels: ["document"], ocrText: "합계 32,000원 영수증"),
    Note(key: "voiceDeadline", contactName: "박서준", transcript: "이번 프로젝트 마감은 금요일이고 디자인 시안은 수요일까지 보내기로 했어요"),
    Note(key: "loan", contactName: "박서준", content: "서준에게 5만원 빌려줌, 다음 달 초에 받기로 함"),
    Note(key: "travel", content: "제주도 여행 숙소 예약 완료, 체크인은 오후 4시"),
    Note(key: "recipe", content: "주말에 토마토 파스타를 만들었는데 마늘을 더 넣으면 좋겠다"),
    Note(key: "workout", content: "헬스장 PT 등록, 화요일과 목요일 저녁 7시"),
    Note(key: "dentist", content: "치과 정기검진 예약 1월 9일 오전 10시"),
    Note(key: "businessPlan", fileName: "2026_사업계획서_최종.pdf"),
    Note(key: "shortDinner", content: "회식"),
  ]

  static let queries: [Query] = [
    // 키워드 일치
    Query(text: "회의", kind: .keyword, relevant: ["meeting"], purpose: "본문 단어"),
    Query(text: "제주", kind: .keyword, relevant: ["travel"], purpose: "단어의 앞부분"),
    Query(text: "치과", kind: .keyword, relevant: ["dentist"], purpose: "본문 단어"),
    Query(text: "숙소", kind: .keyword, relevant: ["travel"], purpose: "본문 단어"),
    Query(text: "김민수", kind: .keyword, relevant: ["meeting", "allergy"], purpose: "연락처 이름"),
    Query(text: "카페", kind: .keyword, relevant: ["cafePhoto"], purpose: "사진 라벨(한국어로 바꾼 것)"),
    Query(text: "영수증", kind: .keyword, relevant: ["receiptPhoto"], purpose: "사진 속 글자(OCR)"),
    Query(text: "디자인 시안", kind: .keyword, relevant: ["voiceDeadline"], purpose: "음성 전사"),
    Query(text: "사업계획서", kind: .keyword, relevant: ["businessPlan"], purpose: "파일 이름"),
    Query(text: "회식", kind: .keyword, relevant: ["allergy", "shortDinner"], purpose: "짧은 노트와 긴 노트"),
    Query(text: "회", kind: .keyword, relevant: ["meeting", "allergy", "shortDinner"], purpose: "한 글자 검색어는 키워드 일치만"),
    // 의미 검색
    Query(text: "땅콩알레르기", kind: .semantic, relevant: ["allergy"], purpose: "띄어쓰기 차이"),
    // meeting은 연락처 이름(김민수)으로만 민수와 이어진다. 의미 검색은 연락처 이름을 보지 않아 지금은 찾지 못한다.
    Query(text: "민수랑", kind: .semantic, relevant: ["meeting", "allergy"], purpose: "조사가 붙은 이름"),
    Query(text: "마감일", kind: .semantic, relevant: ["voiceDeadline"], purpose: "음성 전사의 다른 형태"),
    Query(text: "미팅 일정", kind: .semantic, relevant: ["meeting"], purpose: "동의어"),
    Query(text: "선물 아이디어", kind: .semantic, relevant: ["birthday"], purpose: "바꿔 말하기"),
    Query(text: "돈 빌려준 거", kind: .semantic, relevant: ["loan"], purpose: "바꿔 말하기"),
    Query(text: "운동", kind: .semantic, relevant: ["workout"], purpose: "상위 개념"),
    Query(text: "요리", kind: .semantic, relevant: ["recipe"], purpose: "상위 개념"),
    Query(text: "병원 예약", kind: .semantic, relevant: ["dentist"], purpose: "상위 개념"),
    Query(text: "커피 마신 곳", kind: .semantic, relevant: ["cafePhoto"], purpose: "사진 라벨과 바꿔 말하기"),
    Query(text: "우주선 발사", kind: .semantic, relevant: [], purpose: "관계없는 검색어는 아무것도 나오지 않아야 함"),
  ]
}

/// 골든 세트를 실제 검색 흐름(SearchViewModel)으로 돌려, 검색어마다 나온 노트를 모읍니다.
@MainActor
enum SearchGoldenSetRunner {
  struct Outcome {
    let query: SearchGoldenSet.Query
    let returned: Set<String>

    var missed: Set<String> { query.relevant.subtracting(returned) }
    var unexpected: Set<String> { returned.subtracting(query.relevant) }
    /// 나와야 할 노트 중 나온 비율입니다. 나와야 할 노트가 없으면 1입니다.
    var recall: Double {
      query.relevant.isEmpty ? 1 : Double(query.relevant.intersection(returned).count) / Double(query.relevant.count)
    }
    /// 나온 노트 중 나와야 할 노트의 비율입니다. 아무것도 안 나왔으면 1입니다.
    var precision: Double {
      returned.isEmpty ? 1 : Double(query.relevant.intersection(returned).count) / Double(returned.count)
    }
  }

  static func run(
    notes: [SearchGoldenSet.Note] = SearchGoldenSet.notes,
    queries: [SearchGoldenSet.Query] = SearchGoldenSet.queries,
    embeddingProvider: any TextEmbeddingProviding
  ) async throws -> [Outcome] {
    let container = try ModelContainer(
      for: SynoSchema.schema,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
    var keysById: [UUID: String] = [:]
    var analyses: [UUID: NoteImageAnalysisResult] = [:]
    var transcripts: [UUID: NoteVoiceTranscriptResult] = [:]
    for note in notes {
      let id = UUID()
      keysById[id] = note.key
      if let labels = note.imageLabels {
        analyses[id] = NoteImageAnalysisResult(labels: labels, ocrText: note.ocrText)
      }
      if let transcript = note.transcript {
        transcripts[id] = NoteVoiceTranscriptResult(text: transcript)
      }
      container.mainContext.insert(
        StoredNote(
          id: id,
          contactId: nil,
          contactName: note.contactName,
          content: note.content,
          imageData: note.imageLabels == nil ? nil : Data([0x01]),
          voiceMemoData: note.transcript == nil ? nil : Data([0x02]),
          fileName: note.fileName,
          profileImageData: nil,
          isFavorite: false
        )
      )
    }
    try container.mainContext.save()

    // 병렬로 도는 테스트끼리 최근 검색어 기록을 나눠 쓰지 않도록 실행마다 다른 suite를 쓰고, 끝나면 지운다.
    let suiteName = "SearchGoldenSetRunner.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suiteName) else {
      throw GoldenSetError.userDefaultsUnavailable
    }
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let viewModel = SearchViewModel(
      noteRepository: SwiftDataNoteRepository(modelContext: container.mainContext),
      contactRepository: SwiftDataContactRepository(modelContext: container.mainContext),
      searchIndex: LocalSearchIndex(
        repository: SwiftDataSearchEmbeddingRepository(modelContainer: container),
        embeddingProvider: embeddingProvider
      ),
      noteImageAnalysisRepository: GoldenImageAnalysisRepository(analyses: analyses),
      noteVoiceTranscriptRepository: GoldenVoiceTranscriptRepository(transcripts: transcripts),
      labelTranslator: StaticLabelDictionary(translations: SearchGoldenSet.labelTranslations),
      userDefaults: defaults
    )

    var outcomes: [Outcome] = []
    for query in queries {
      viewModel.updateQuery(query.text)
      // 검색 작업이 끝날 때까지 기다린다(최근 검색어 기록도 함께 남지만 이 테스트와 관계없다).
      _ = await viewModel.commitCurrentQuery()
      let returned = Set(viewModel.results.compactMap { result in
        keysById.first { "note-\($0.key.uuidString)" == result.id }?.value
      })
      outcomes.append(Outcome(query: query, returned: returned))
    }
    viewModel.clearQuery()
    return outcomes
  }

  enum GoldenSetError: Error {
    case userDefaultsUnavailable
  }
}

private struct GoldenImageAnalysisRepository: NoteImageAnalysisRepository {
  let analyses: [Note.ID: NoteImageAnalysisResult]

  func fetch(noteId: Note.ID) async throws -> NoteImageAnalysisResult? { analyses[noteId] }
  func fetchAll() async throws -> [Note.ID: NoteImageAnalysisResult] { analyses }
  func save(noteId: Note.ID, result: NoteImageAnalysisResult, analyzedAt: Date) async throws {}
}

private struct GoldenVoiceTranscriptRepository: NoteVoiceTranscriptRepository {
  let transcripts: [Note.ID: NoteVoiceTranscriptResult]

  func fetch(noteId: Note.ID) async throws -> NoteVoiceTranscriptResult? { transcripts[noteId] }
  func fetchAll() async throws -> [Note.ID: NoteVoiceTranscriptResult] { transcripts }
  func save(noteId: Note.ID, result: NoteVoiceTranscriptResult, transcribedAt: Date) async throws {}
}
