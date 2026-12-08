import Foundation
import Testing
@testable import Syno

/// 음성 변환에 넘기는 임시 파일 규칙입니다 (#148).
/// 가져온 파일은 형식이 제각각이라, 항상 .m4a로 만들면 mp3·wav 등을 읽지 못할 수 있습니다.
struct SpeechNoteVoiceTranscriberTests {
  private static let samples: [(Data, String)] = [
    (Data([0, 0, 0, 0x20]) + Data("ftypM4A ".utf8), "m4a"),
    (Data("ID3".utf8) + Data([4, 0]), "mp3"),
    (Data("RIFF".utf8) + Data([0, 0, 0, 0]) + Data("WAVE".utf8), "wav"),
    (Data("caff".utf8) + Data([0, 1]), "caf"),
    (Data([0x00]), "m4a"),
  ]

  @Test("임시 파일 확장자는 실제 오디오 형식을 따른다", arguments: samples)
  func temporaryFileExtension(data: Data, expected: String) {
    #expect(SpeechNoteVoiceTranscriber.temporaryAudioURL(for: data).pathExtension == expected)
  }

  @Test("임시 파일은 매번 다른 이름이다(동시에 여러 메모를 변환해도 겹치지 않음)")
  func temporaryFileIsUnique() {
    let data = Data([0x00])
    #expect(SpeechNoteVoiceTranscriber.temporaryAudioURL(for: data) != SpeechNoteVoiceTranscriber.temporaryAudioURL(for: data))
  }
}

/// 어떤 변환기를 어떤 순서로 쓰는지에 대한 규칙입니다 (#148).
/// - 기기 내 변환(SpeechAnalyzer)은 서버로 음성을 보내지 않으므로 음성 인식 권한 없이 먼저 시도한다.
/// - 예전 방식(SFSpeechRecognizer)은 권한을 받은 뒤 한 번만 시도한다.
@MainActor
struct VoiceTranscriptionPipelineTests {
  private final class Calls {
    var analyzer = 0
    var authorize = 0
    var recognizer = 0
  }

  private struct Failure: Error {}

  private func run(
    analyzer: String?,
    analyzerThrows: Bool = false,
    authorized: Bool = true,
    recognizerThrows: Bool = false,
    calls: Calls
  ) async throws -> String {
    try await VoiceTranscriptionPipeline.run(
      analyzer: {
        calls.analyzer += 1
        if analyzerThrows { throw Failure() }
        return analyzer
      },
      authorize: {
        calls.authorize += 1
        return authorized
      },
      recognizer: {
        calls.recognizer += 1
        if recognizerThrows { throw Failure() }
        return "예전 방식 결과"
      }
    )
  }

  @Test("기기 내 변환이 되면 권한을 묻지 않고 그 결과를 쓴다")
  func analyzerSucceeds() async throws {
    let calls = Calls()
    let text = try await run(analyzer: "새 방식 결과", calls: calls)

    #expect(text == "새 방식 결과")
    #expect(calls.authorize == 0, "서버로 보내지 않는 변환에 음성 인식 권한을 요구하면 거부한 사용자는 변환을 못 합니다")
    #expect(calls.recognizer == 0)
  }

  @Test("기기 내 변환을 지원하지 않으면 권한을 받은 뒤 예전 방식을 한 번 쓴다")
  func analyzerUnavailable() async throws {
    let calls = Calls()
    let text = try await run(analyzer: nil, calls: calls)

    #expect(text == "예전 방식 결과")
    #expect(calls.authorize == 1)
    #expect(calls.recognizer == 1)
  }

  @Test("기기 내 변환이 실패하면 예전 방식으로 한 번 다시 시도한다")
  func analyzerFails() async throws {
    let calls = Calls()
    let text = try await run(analyzer: nil, analyzerThrows: true, calls: calls)

    #expect(text == "예전 방식 결과")
    #expect(calls.recognizer == 1)
  }

  @Test("기기 내 변환 결과가 비었거나 공백뿐이면 예전 방식으로 다시 시도한다", arguments: ["", "  \n "])
  func analyzerReturnsEmpty(text: String) async throws {
    let calls = Calls()
    let result = try await run(analyzer: text, calls: calls)

    #expect(result == "예전 방식 결과")
    #expect(calls.recognizer == 1)
  }

  @Test("예전 방식이 실패하면 다시 시도하지 않고 실패를 알린다(같은 음성을 서버로 두 번 보내지 않음)")
  func recognizerFailsOnce() async throws {
    let calls = Calls()
    await #expect(throws: (any Error).self) {
      try await run(analyzer: nil, recognizerThrows: true, calls: calls)
    }
    #expect(calls.recognizer == 1)
  }

  @Test("권한을 거부했으면 예전 방식을 쓰지 않고 거부로 실패한다")
  func denied() async throws {
    let calls = Calls()
    await #expect(throws: SpeechNoteVoiceTranscriber.TranscriptionError.denied) {
      try await run(analyzer: nil, authorized: false, calls: calls)
    }
    #expect(calls.recognizer == 0)
  }
}
