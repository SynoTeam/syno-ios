import CoreTransferable
import Foundation
import UIKit
import UniformTypeIdentifiers

/// 아카이브에서 음성 메모를 기기에 저장할 때 쓰는 파일 이름 규칙입니다 (#144).
enum VoiceMemoExport {
  /// 제목에 오디오 형식에 맞는 확장자를 붙입니다. 가져온 파일은 형식이 제각각이라 데이터 머리 부분으로 판단합니다.
  nonisolated static func fileName(title: String, audioData: Data) -> String {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let base = trimmed.isEmpty ? "음성 메모" : trimmed
      .replacingOccurrences(of: "/", with: "-")
      .replacingOccurrences(of: ":", with: "-")
    let ext = fileExtension(for: audioData)
    return "\(truncated(base, maxUTF8Bytes: maxFileNameBytes - ext.utf8.count - 1)).\(ext)"
  }

  /// 파일 이름 길이 상한입니다. 파일 시스템 한도(255바이트)보다 여유를 둡니다.
  /// 전사 첫 줄이 제목이 되면 아주 길 수 있어, 그대로 쓰면 파일을 만들지 못합니다.
  private nonisolated static let maxFileNameBytes = 200

  /// 화면에 보이는 글자 단위로 앞에서부터 담아 UTF-8 바이트 상한을 넘지 않게 자릅니다.
  private nonisolated static func truncated(_ text: String, maxUTF8Bytes: Int) -> String {
    guard text.utf8.count > maxUTF8Bytes else { return text }
    var result = ""
    var bytes = 0
    for character in text {
      let size = String(character).utf8.count
      guard bytes + size <= maxUTF8Bytes else { break }
      result.append(character)
      bytes += size
    }
    return result
  }

  /// 데이터 머리 부분으로 판단한 오디오 확장자입니다. 복사할 때 형식을 알리는 데도 씁니다.
  nonisolated static func fileExtension(for data: Data) -> String {
    AudioFileType.fileExtension(for: data)
  }
}

/// 공유 글에 들어가는 음성 메모 하나입니다.
struct VoiceMemoShareEntry: Sendable {
  let title: String
  /// 변환 텍스트입니다. 아직 변환하지 않았거나 실패했으면 nil입니다.
  let transcript: String?
}

extension VoiceMemoExport {
  /// 음성 메모 공유는 오디오 대신 변환 텍스트로 합니다 (#144).
  /// 한 개면 변환 텍스트만, 여러 개면 메모마다 "제목\n변환 텍스트"를 빈 줄로 나눠 잇습니다.
  /// 변환 텍스트가 없으면 제목을 씁니다.
  nonisolated static func shareText(_ entries: [VoiceMemoShareEntry]) -> String {
    func transcript(of entry: VoiceMemoShareEntry) -> String? {
      guard let text = entry.transcript?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
      return text
    }
    if entries.count == 1, let entry = entries.first {
      return transcript(of: entry) ?? entry.title
    }
    return entries
      .map { entry in [entry.title, transcript(of: entry)].compactMap { $0 }.joined(separator: "\n") }
      .joined(separator: "\n\n")
  }
}

/// 음성 메모 공유 항목입니다. 공유할 앱을 고르면 그때 `VoiceMemoExport.shareText`로 글을 만듭니다 (#144).
struct VoiceMemoShareItem: Transferable {
  let entries: [VoiceMemoShareEntry]

  var text: String { VoiceMemoExport.shareText(entries) }

  static var transferRepresentation: some TransferRepresentation {
    ProxyRepresentation(exporting: \.text)
  }
}

/// 복사할 음성 메모 파일 정보입니다. 붙여 넣는 순간에 임시 파일을 만듭니다 (#144).
struct VoiceMemoTransferItem {
  let noteID: UUID
  let audioData: Data
  let fileName: String

  init(note: Note) {
    noteID = note.id
    audioData = note.voiceMemoData ?? Data()
    fileName = VoiceMemoExport.fileName(title: note.content, audioData: audioData)
  }
}

/// 음성 메모 복사입니다. 음성 목록의 길게 누르기 메뉴와 음성 미리보기 화면이 함께 씁니다 (#144, #160).
enum VoiceMemoPasteboard {
  /// 음성 파일을 이름이 붙은 파일로 복사합니다. 메시지·메일·파일 앱처럼 파일을 받는 곳에는 음성 파일이,
  /// 글만 받는 입력창에는 변환 텍스트가 붙여 넣어집니다.
  /// 오디오 데이터만 복사하면 이름·형식 정보가 없어 대부분의 앱이 붙여넣기를 받지 않습니다.
  /// 파일은 붙여 넣는 순간에 임시 파일로 만들어 넘깁니다.
  /// 복사한 내용은 다른 앱처럼 원본 메모를 지운 뒤에도 붙여 넣을 수 있습니다. 대신 노트 폴더가 아닌
  /// 복사 전용 폴더에 만들어, 지운 메모의 임시 파일이 다시 생기지 않고 복사할 때마다 앞의 파일은 지워집니다.
  /// 음성 데이터가 없으면 아무것도 하지 않고 false입니다.
  @MainActor
  @discardableResult
  static func copy(_ note: Note, transcript: String?) -> Bool {
    guard let data = note.voiceMemoData else { return false }
    let item = VoiceMemoTransferItem(note: note)
    let type = UTType(filenameExtension: VoiceMemoExport.fileExtension(for: data)) ?? .audio
    let provider = NSItemProvider()
    provider.suggestedName = (item.fileName as NSString).deletingPathExtension
    provider.registerFileRepresentation(forTypeIdentifier: type.identifier, fileOptions: [], visibility: .all) { completion in
      Task {
        let url = await FileTransferURL.prepare(data: item.audioData, name: item.fileName, noteID: FileTransferURL.clipboardFolderID, overwrite: true)
        completion(url, false, url == nil ? CocoaError(.fileWriteUnknown) : nil)
      }
      return nil
    }
    if let transcript, !transcript.isEmpty {
      provider.registerObject(transcript as NSString, visibility: .all)
    }
    UIPasteboard.general.setItemProviders([provider], localOnly: false, expirationDate: nil)
    return true
  }
}
