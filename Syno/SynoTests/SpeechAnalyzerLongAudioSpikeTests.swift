import AVFoundation
import Speech
import XCTest

/// 1분이 넘는 한국어 음성을 SpeechAnalyzer가 끝까지 변환하는지 확인합니다 (#148).
/// 예전 SFSpeechRecognizer는 서버 인식이 약 1분까지만 처리해서 가져온 긴 녹음의 변환이 실패했습니다.
/// 인식 모델을 내려받아야 할 수 있어 네트워크가 필요하므로 Spike 플랜에서만 실행합니다.
/// 음성 파일: macOS `say -v Yuna`로 만든 약 63초 회의 메모(Fixtures/long-korean-voice-memo.m4a).
final class SpeechAnalyzerLongAudioSpikeTests: XCTestCase {
  func testLongKoreanAudioIsTranscribedToTheEnd() async throws {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "long-korean-voice-memo", withExtension: "m4a"))
    let file = try AVAudioFile(forReading: url)
    let seconds = Double(file.length) / file.processingFormat.sampleRate
    XCTAssertGreaterThan(seconds, 60, "1분이 넘는 음성으로 확인해야 합니다")

    try XCTSkipUnless(SpeechTranscriber.isAvailable, "이 기기·시뮬레이터는 SpeechTranscriber를 지원하지 않습니다")
    let locale = try await XCTUnwrapAsync(await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "ko-KR")))
    let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
      try await request.downloadAndInstall()
    }

    let analyzer = SpeechAnalyzer(modules: [transcriber])
    async let text = transcriber.results.reduce(into: "") { $0 += String($1.text.characters) }
    if let lastSample = try await analyzer.analyzeSequence(from: file) {
      try await analyzer.finalizeAndFinish(through: lastSample)
    } else {
      await analyzer.cancelAndFinishNow()
    }
    let result = try await text

    print("SpeechAnalyzer seconds=\(seconds) chars=\(result.count)")
    XCTAssertTrue(result.contains("회의"), "앞부분이 변환되지 않았습니다")
    // 마지막 문장("회의록은 공유 폴더에 올려 두었습니다")까지 변환돼야 1분 넘는 부분도 처리된 것이다.
    XCTAssertTrue(result.contains("공유 폴더"), "1분 이후 부분이 변환되지 않았습니다: …\(result.suffix(40))")
  }

  private func XCTUnwrapAsync<T>(_ value: T?) async throws -> T {
    try XCTUnwrap(value, "한국어 SpeechTranscriber를 지원하지 않습니다")
  }
}
