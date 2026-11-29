import AVFoundation
import Foundation
import OSLog
import Speech

/// 음성 메모를 한국어 텍스트로 바꿉니다.
///
/// 기기에서 지원하면 iOS 26의 `SpeechAnalyzer`(기기 안에서 긴 음성까지 변환)를 먼저 씁니다.
/// 예전 `SFSpeechRecognizer`는 서버 인식이 약 1분까지만 처리해서, 다른 앱에서 가져온 긴 녹음을 변환하지 못했습니다 (#148).
/// `SpeechAnalyzer`를 쓸 수 없거나 실패하면 예전 방식으로 다시 시도합니다.
actor SpeechNoteVoiceTranscriber: NoteVoiceTranscribing {
  enum TranscriptionError: LocalizedError {
    case unavailable, denied, emptyResult
    var errorDescription: String? {
      switch self { case .unavailable: "Speech recognition is unavailable"; case .denied: "Speech recognition permission was denied"; case .emptyResult: "Speech recognition returned no text" }
    }
  }

  private static let locale = Locale(identifier: "ko-KR")
  private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Syno", category: "SpeechNoteVoiceTranscriber")

  func transcribe(audioData: Data) async throws -> NoteVoiceTranscriptResult {
    guard await requestAuthorization() else { throw TranscriptionError.denied }
    let url = Self.temporaryAudioURL(for: audioData)
    defer { try? FileManager.default.removeItem(at: url) }
    try audioData.write(to: url, options: .atomic)

    let text: String
    do {
      if let analyzed = try await transcribeWithAnalyzer(url: url) {
        text = analyzed
      } else {
        text = try await transcribeWithRecognizer(url: url)
      }
    } catch {
      // 새 방식이 실패하면(모델 내려받기 실패 등) 예전 방식으로 한 번 더 시도합니다.
      let nsError = error as NSError
      logger.error("SpeechAnalyzer failed, falling back: \(nsError.domain, privacy: .public) code=\(nsError.code)")
      text = try await transcribeWithRecognizer(url: url)
    }

    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw TranscriptionError.emptyResult }
    return NoteVoiceTranscriptResult(text: text)
  }

  /// 변환에 넘길 임시 파일 주소입니다. 확장자를 실제 형식에 맞춰야 mp3·wav 등도 읽을 수 있습니다.
  static func temporaryAudioURL(for audioData: Data) -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension(AudioFileType.fileExtension(for: audioData))
  }

  /// `SpeechAnalyzer`로 파일 전체를 변환합니다. 기기나 언어가 지원하지 않으면 nil입니다.
  private func transcribeWithAnalyzer(url: URL) async throws -> String? {
    guard SpeechTranscriber.isAvailable,
          let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Self.locale)
    else { return nil }

    let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
    // 처음 한 번은 한국어 인식 모델을 내려받습니다(이후에는 기기에 남아 있음).
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
      try await request.downloadAndInstall()
    }

    let file = try AVAudioFile(forReading: url)
    let analyzer = SpeechAnalyzer(modules: [transcriber])
    async let text = transcriber.results.reduce(into: "") { $0 += String($1.text.characters) }
    if let lastSample = try await analyzer.analyzeSequence(from: file) {
      try await analyzer.finalizeAndFinish(through: lastSample)
    } else {
      await analyzer.cancelAndFinishNow()
    }
    return try await text
  }

  /// 예전 방식(`SFSpeechRecognizer`)입니다. 서버 인식은 약 1분까지만 처리합니다.
  private func transcribeWithRecognizer(url: URL) async throws -> String {
    guard let recognizer = SFSpeechRecognizer(locale: Self.locale), recognizer.isAvailable else { throw TranscriptionError.unavailable }
    let request = SFSpeechURLRecognitionRequest(url: url)
    request.shouldReportPartialResults = false
    return try await withCheckedThrowingContinuation { continuation in
      let lock = NSLock()
      var didResume = false
      recognizer.recognitionTask(with: request) { result, error in
        lock.lock()
        defer { lock.unlock() }
        guard !didResume else { return }
        if let error {
          didResume = true
          continuation.resume(throwing: error)
        } else if let result, result.isFinal {
          didResume = true
          continuation.resume(returning: result.bestTranscription.formattedString)
        }
      }
    }
  }

  private func requestAuthorization() async -> Bool {
    await withCheckedContinuation { continuation in
      SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
    }
  }
}
