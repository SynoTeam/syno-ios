import XCTest
@testable import Syno

/// 연락처 편집 화면이 기존 연락처의 ID와 추가 필드를 유지하는 규칙입니다 (#30).
final class AddContactViewModelTests: XCTestCase {
  // 동기 테스트에서는 @MainActor ViewModel 해제 시 런타임 크래시가 나서 async로 실행합니다.
  @MainActor
  func testEditModePreservesOriginalIdentityAndAdditionalFields() async {
    let original = Contact(
      id: UUID(),
      name: "김 테스트",
      role: "Product Designer",
      company: "Syno",
      email: "test@syno.app",
      phone: "+82 01012345678",
      url: "https://syno.app",
      address: "서울특별시 중구",
      birthday: Date(timeIntervalSince1970: 1_000_000),
      anniversary: Date(timeIntervalSince1970: 2_000_000),
      socialLinks: [ContactSocialLink(platform: "Instagram", handle: "@syno")],
      group: "디자인",
      note: "기존 메모",
      isFavorite: true,
      isMe: true
    )
    let viewModel = AddContactViewModel(contact: original)

    let editedContact = viewModel.makeContact()

    XCTAssertEqual(editedContact.id, original.id)
    XCTAssertEqual(editedContact.isFavorite, true)
    XCTAssertEqual(editedContact.isMe, true)
    XCTAssertEqual(editedContact.role, original.role)
    XCTAssertEqual(editedContact.company, original.company)
    XCTAssertEqual(editedContact.address, original.address)
    XCTAssertEqual(editedContact.birthday, original.birthday)
    XCTAssertEqual(editedContact.anniversary, original.anniversary)
    XCTAssertEqual(editedContact.socialLinks, original.socialLinks)
  }
}
