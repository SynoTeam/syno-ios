import Foundation
import Testing
@testable import Syno

/// 채팅 말풍선 길게 누르기 메뉴에 "저장하기"를 보여 줄지에 대한 규칙입니다 (#152).
/// 파일 앱에 저장할 수 있는 파일·음성 메모에만 보여 줍니다.
@MainActor
struct ChatSaveMenuTests {
  private let contactID = UUID()

  enum Kind {
    case text, link, photo, voiceMemo, downloadedFile, notDownloadedFile
  }

  private func makeNote(_ kind: Kind) -> Note {
    switch kind {
    case .text:
      Note(contactId: contactID, contactName: "a", content: "안녕하세요")
    case .link:
      Note(contactId: contactID, contactName: "a", content: "https://naver.com")
    case .photo:
      Note(contactId: contactID, contactName: "a", content: "사진", imageData: Data([1]))
    case .voiceMemo:
      Note(contactId: contactID, contactName: "a", content: "회의", voiceMemoData: Data([1]), voiceMemoDuration: 3)
    case .downloadedFile:
      Note(contactId: contactID, contactName: "a", content: "a.pdf", fileData: Data([1]), fileName: "a.pdf", fileSize: 1)
    case .notDownloadedFile:
      // 다른 기기에서 보낸 파일을 아직 iCloud에서 받지 않은 상태
      Note(contactId: contactID, contactName: "a", content: "a.pdf", fileName: "a.pdf", fileSize: 1)
    }
  }

  @Test("파일 앱에 저장할 수 있는 말풍선에만 저장하기를 보여 준다", arguments: [
    (Kind.voiceMemo, true),
    (Kind.downloadedFile, true),
    (Kind.notDownloadedFile, false),
    (Kind.photo, false),
    (Kind.text, false),
    (Kind.link, false),
  ])
  func canSave(kind: Kind, expected: Bool) {
    #expect(ChatSaveMenu.canSaveToFiles(makeNote(kind)) == expected)
  }
}
