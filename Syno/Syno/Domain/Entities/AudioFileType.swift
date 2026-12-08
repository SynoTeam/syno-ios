import Foundation

/// 오디오 데이터의 머리 부분으로 형식을 판단합니다.
/// 가져온 음성 파일은 형식이 제각각이라 저장·변환할 때 맞는 확장자를 붙이는 데 씁니다 (#144, #148).
enum AudioFileType {
  nonisolated static func fileExtension(for data: Data) -> String {
    let bytes = [UInt8](data.prefix(12))
    func ascii(_ range: Range<Int>) -> String? {
      guard bytes.count >= range.upperBound else { return nil }
      return String(bytes: bytes[range], encoding: .ascii)
    }
    if ascii(4..<8) == "ftyp" { return "m4a" }
    if ascii(0..<3) == "ID3" { return "mp3" }
    if bytes.count >= 2, bytes[0] == 0xFF, bytes[1] & 0xE0 == 0xE0 { return "mp3" }
    if ascii(0..<4) == "RIFF", ascii(8..<12) == "WAVE" { return "wav" }
    if ascii(0..<4) == "caff" { return "caf" }
    if ascii(0..<4) == "FORM", ascii(8..<12) == "AIFF" { return "aiff" }
    // 앱에서 녹음한 형식(AAC)으로 봅니다.
    return "m4a"
  }
}
