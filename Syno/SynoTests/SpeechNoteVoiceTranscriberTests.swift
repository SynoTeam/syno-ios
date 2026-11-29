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
