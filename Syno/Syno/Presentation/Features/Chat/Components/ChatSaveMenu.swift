/// 채팅 말풍선 길게 누르기 메뉴의 "저장하기" 규칙입니다 (#152).
enum ChatSaveMenu {
  /// 파일 앱에 저장할 수 있는 말풍선인지입니다.
  /// 음성 메모와, 기기에 받아 둔 파일만 저장할 수 있습니다. 아직 iCloud에서 받지 않은 파일은 받은 뒤 보여 줍니다.
  /// 사진은 사진 미리보기에서 저장하고, 텍스트·링크는 복사로 충분해 보여 주지 않습니다.
  static func canSaveToFiles(_ note: Note) -> Bool {
    note.voiceMemoData != nil || (note.fileName != nil && note.fileData != nil)
  }
}
