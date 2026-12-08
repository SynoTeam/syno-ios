import AVFoundation
import Foundation
import OSLog
import Speech

/// 음성 메모를 한국어 텍스트로 바꿉니다.
///
/// 기기에서 지원하면 iOS 26의 `SpeechAnalyzer`(기기 안에서 긴 음성까지 변환)를 먼저 씁니다.
/// 예전 `SFSpeechRecognizer`는 서버 인식이 약 1분까지만 처리해서, 다른 앱에서 가져온 긴 녹음을 변환하지 못했습니다 (#148).
/// `SpeechAnalyzer`를 쓸 수 없거나 실패하면 예전 방식으로 다시 시도합니다.
/// 예전 방식만 쓸 수 있는 기기에서는 긴 음성이 여전히 1분 안팎까지만 변환될 수 있습니다.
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
    let url = Self.temporaryAudioURL(for: audioData)
    defer { try? FileManager.default.removeItem(at: url) }
    try audioData.write(to: url, options: .atomic)

    let logger = logger
    let text = try await VoiceTranscriptionPipeline.run(
      analyzer: { try await transcribeWithAnalyzer(url: url) },
      authorize: { await requestAuthorization() },
      recognizer: { try await transcribeWithRecognizer(url: url) },
      onAnalyzerFailure: { error in
        // 모델 내려받기 실패 등. 오류 종류만 남기고 음성 내용은 남기지 않는다.
        let nsError = error as NSError
        logger.error("SpeechAnalyzer failed, falling back: \(nsError.domain, privacy: .public) code=\(nsError.code)")
      }
    )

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

/// 어떤 변환기를 어떤 순서로 쓰는지 정합니다 (#148).
enum VoiceTranscriptionPipeline {
  /// - 기기 내 변환(`analyzer`)을 먼저 시도합니다. 음성을 서버로 보내지 않으므로 음성 인식 권한을 묻지 않습니다.
  /// - 지원하지 않거나(nil), 결과가 비었거나, 실패하면 권한을 받은 뒤 예전 방식(`recognizer`)을 한 번만 시도합니다.
  /// - 예전 방식의 실패는 다시 시도하지 않습니다. 같은 음성을 서버로 두 번 보내지 않기 위해서입니다.
  static func run(
    analyzer: () async throws -> String?,
    authorize: () async -> Bool,
    recognizer: () async throws -> String,
    onAnalyzerFailure: (any Error) -> Void = { _ in }
  ) async throws -> String {
    do {
      // 빈 결과도 실패로 보고 예전 방식으로 넘어간다(소리가 작거나 모델이 인식하지 못한 경우).
      if let text = try await analyzer(), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return text
      }
    } catch {
      onAnalyzerFailure(error)
    }
    guard await authorize() else { throw SpeechNoteVoiceTranscriber.TranscriptionError.denied }
    return try await recognizer()
  }
}
