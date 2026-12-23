# Syno 테스트 현황

상태: 점검 중 (#170)
마지막 검토: 2026-12-17

테스트가 무엇을 지키는지, 실제로 버그를 잡는지 기록합니다. 실행 명령과 작성 규칙은 루트 [AGENTS.md](../AGENTS.md)의 Commands, 명세와 테스트 절을 따릅니다.

## 구성

| 플랜 | 대상 | 규모 | 실행 |
| --- | --- | --- | --- |
| `Unit` | `SynoTests` (Spike 제외) | 40개 파일, 216개 | PR마다 CI |
| `UI` | `SynoUITests` | 14개 파일, 38개 | PR마다 CI |
| `Spike` | 실제 프레임워크 확인 | 3개 | 직접 실행 |

- 테스트 대역: `GroupRepositorySpy`, `VoiceTranscriptTestDoubles`
- UI 테스트는 `-UITestFixtures`로 메모리 저장소와 고정 샘플 데이터를 씁니다.

## 영역별로 지키는 것

이슈 번호는 파일 주석에 적힌 번호와, 그 파일을 만들거나 고친 커밋에 적힌 번호를 모은 것입니다. 파일의 모든 테스트가 그 이슈에서 생겼다는 뜻은 아닙니다. 테스트 하나의 출처는 `git log -- <파일>`로 확인합니다.

| 영역 | 테스트 파일 | 관련 이슈 |
| --- | --- | --- |
| 저장소 · 중복 행 | `SwiftDataNoteRepositoryTests`, `SwiftDataContactRepositoryTests`, `SwiftDataDuplicateRowTests`, `SwiftDataNoteImageAnalysisRepositoryTests`, `ContactProfileIdentityTests` | #14, #22, #74, #88 |
| 공유 확장 스키마 | `ShareExtensionStoreCompatibilityTests`, `ShareContactListTests` | #124, #128 |
| 검색 | `LocalSearchIndexTests`, `SearchViewModelImageKeywordTests`, `StaticLabelDictionaryTests` | #16, #18, #20, #88 |
| 데이터 초기화 · 저장공간 | `AccountResetServiceTests`, `CloudSyncPreferenceTests`, `CloudSyncSettingsViewModelTests`, `NoteStorageMediaDeletionUITests` | #28, #34, #130, #136, #176, #180 |
| 채팅 · 링크 미리보기 | `ChatViewModelTests`, `ChatLinkOnlyMessageTests`, `ChatLinkPreviewBackfillTests`, `ChatPhotoLayoutTests`, `ChatSaveMenuTests`, `LinkPreviewURLTests`, `OpenGraphMetadataTests`, `RemoteImageLoaderTests` | #63, #116, #126, #138, #146, #152, #161, #178 |
| 음성 메모 | `SpeechNoteVoiceTranscriberTests`, `VoiceMemoArchiveFormatTests`, `VoiceMemoPlaybackControllerTests`, `FileTransferURLTests` | #144, #148 |
| 사진 | `PhotoDismissDragTests`, `PhotoSaveFeedbackTests`, `VisionNoteImageAnalyzerTests` | #18, #140, #150 |
| 연락처 · 그룹 | `AddContactViewModelTests`, `ContactsViewModelDeleteTests`, `ContactsViewModelFavoriteTests`, `ContactPhoneNumberFormatterTests`, `CountryCodeSearchTests`, `GroupOptionsTests`, `GroupServiceTests`, `GroupManagementViewModelTests`, `GroupSelectionViewModelTests` | #24, #26, #30, #120, #122 |
| 노트 목록 | `NotesViewModelTests`, `NoteTimeTextTests` | #14, #32, #63 |
| UI 흐름 | `SynoUITests` 13개 파일 | #116, #120, #122, #130, #134, #136, #142, #144, #150, #152, #156, #158, #160, #168 |

## 변이 검사

원본 코드를 하나씩 일부러 망가뜨리고 `Unit` 플랜을 돌려, 실패하는 테스트가 있는지 확인했습니다. 실패하면 "잡음", 그대로 통과하면 "못 잡음"입니다.

### 1차 (2026-12-17, 20개)

| 영역 | 변이 | 결과 | 잡은 테스트 |
| --- | --- | --- | --- |
| 검색 | 질의 임베딩 실패 시 bi-gram 대신 빈 결과 | 잡음 | `testScoresFallBackToCharacterNGramWhenEmbeddingFails` |
| 검색 | 내용이 같아도 임베딩을 다시 계산 | 잡음 | `testIndexDoesNotRecalculateUnchangedContent` |
| 검색 | 중복 키 문서 중 마지막 것을 남김 | 잡음 | `testBackfillUsesOnlyFirstDocumentWhenKeyIsDuplicated` |
| 검색 | bi-gram → tri-gram | 잡음 | `testScoresFallBackToCharacterNGramWhenEmbeddingFails` |
| 검색 | 의미 점수 정규화 기준 0.6 → 0.5 | 못 잡음 | 아래 "남은 빈틈" |
| 스키마 | 공유 스키마에서 음성 전사 모델 제외 | 잡음 | `ShareExtensionStoreCompatibilityTests` 2개 |
| 중복 행 | 노트 삭제 시 중복 행 중 첫 행만 삭제 | 잡음 | `testDeleteRemovesEveryRowWithTheSameId` |
| 중복 행 | 임베딩 중복 행 중 오래된 것을 사용 | 잡음 | `testNoteEmbeddingsToleratesDuplicateRowsAndKeepsNewest` |
| 중복 행 | 임베딩 저장 시 중복 행을 정리하지 않음 | 잡음 | `testSaveRemovesOlderDuplicateEmbeddingRows` |
| 중복 행 | 같은 배치의 같은 노트를 두 번 삽입 | 잡음 | `testSaveDoesNotInsertTwiceForSameNoteInOneBatch` |
| 중복 행 | 임베딩 삭제 시 첫 행만 삭제 | 잡음 | `testDeleteNoteEmbeddingRemovesEveryDuplicateRow` |
| 삭제 | 노트 삭제 시 음성 전사를 남김 | 못 잡음 → 보강 | `testDeleteRemovesDerivedDataOfDeletedNoteOnly` 외 1개 |
| 삭제 | 노트 삭제 시 검색 임베딩을 남김 | 못 잡음 → 보강 | 같음 |
| 삭제 | 노트 삭제 시 링크 미리보기·이미지 분석을 남김 | 못 잡음 → 보강 | 같음 |
| 삭제 | 연락처 삭제 시 음성 전사를 남김 | 잡음 | `testDeleteRemovesVoiceTranscriptsOfDeletedContactNotes` |
| 삭제 | 연락처 삭제 시 노트·연락처 임베딩을 남김 | 못 잡음 → 보강 | `testDeleteRemovesAllDerivedDataOfDeletedContactOnly` |
| 삭제 | 연락처 삭제 시 이미지 분석·링크 미리보기를 남김 | 못 잡음 → 보강 | 같음 |
| 초기화 | 전체 초기화 시 음성 전사를 남김 | 못 잡음 → 보강 | `testResetAllDataDeletesVoiceTranscriptsAndLinkPreviews` |
| 초기화 | 전체 초기화 시 그룹을 남김 | 잡음 | `testResetAllDataDeletesAccountAndOriginalData` |
| 초기화 | 임시 데이터 정리 시 링크 미리보기를 남김 | 못 잡음 → 보강 | `testClearTemporaryDataDeletesLinkPreviews` |

결과: 20개 중 12개를 잡았습니다. 못 잡은 8개 중 7개는 "원본을 지울 때 파생 데이터도 지우는가"였고, 테스트 5개를 추가해 7개 모두 잡는 것을 확인했습니다. 파생 데이터 삭제 누락은 이전에도 반복된 버그(#46, #74)인데, 그동안은 버그가 난 경로에만 테스트가 있었습니다.

### 2차 (2026-12-17, 17개)

| 영역 | 변이 | 결과 | 잡은 테스트 |
| --- | --- | --- | --- |
| 링크 | scheme 없이 쓴 주소를 https로 바꾸지 않음 | 잡음 | `LinkPreviewURLTests` |
| 링크 | 네이버 블로그 모바일 변환을 경로 3단 이상에도 적용 | 잡음 | `LinkPreviewURLTests` |
| 링크 | og:image의 http를 https로 바꾸지 않음 | 잡음 | `OpenGraphMetadataTests` |
| 링크 | 제목에서 og:title보다 `<title>`을 먼저 씀 | 못 잡음 → 보강(#178) | `OpenGraphMetadataTests.previewTitle` |
| 링크 | 채팅을 다시 열 때 같은 미리보기를 또 요청 | 잡음 | `ChatLinkPreviewBackfillTests` |
| 음성 | 음수 위치로 이동을 막지 않음 | 잡음 | `VoiceMemoPlaybackControllerTests` |
| 음성 | 멈춘 플레이어의 늦은 종료 알림을 무시하지 않음 | 못 잡음 (같은 동작) | 아래 설명 |
| 음성 | 목록에 남아 있는 메모의 재생을 멈춤 | 잡음 | `VoiceMemoPlaybackControllerTests` |
| 음성 | 파일 이름 자르기가 200바이트를 1바이트 넘김 | 잡음 | `VoiceMemoArchiveFormatTests` |
| 그룹 | 새 그룹 이름 20자 제한을 21자로 | 잡음 | `GroupSelectionViewModelTests` |
| 그룹 | 그룹 이름 비교에서 대소문자 구분 | 잡음 | `GroupServiceTests` 4개 |
| 그룹 | 순서 저장 시 중복 그룹 행을 지우지 않음 | 잡음 | `testUpdateSortOrderMergesDuplicateRowsIntoTheShownName` |
| 공유 | 목록에 내 프로필 포함 | 잡음 | `ShareContactListTests` |
| 공유 | 연락처별 최근 노트로 오래된 노트를 고름 | 잡음 | `ShareContactListTests` |
| 공유 | 목록에서 숨겨진 연락처도 선택된 것으로 봄 | 잡음 | `ShareContactListTests` |
| iCloud | 설정한 적 없으면 동기화 꺼짐 | 잡음 | `CloudSyncPreferenceTests`, `CloudSyncSettingsViewModelTests` |
| iCloud | 켜기/끄기 재시작 안내 문구가 반대 | 잡음 | `CloudSyncSettingsViewModelTests` 2개 |

결과: 17개 중 15개를 잡았습니다. 못 잡은 제목 순서 변이는 #178에서 고르는 부분을 `OpenGraphMetadata.previewResult(for:pageURL:)`로 떼어내 테스트를 붙였습니다. 이때 카드 주소(og:url)와 썸네일 기준 주소 변이도 함께 넣어 모두 잡는 것을 확인했습니다. 늦은 종료 알림 변이는 플레이어를 바꿀 때 앞 플레이어의 알림을 먼저 끊기(`reset`) 때문에 동작이 달라지지 않습니다. 같은 동작을 두 번 막는 방어 코드라 테스트를 더하지 않았습니다.

## 남은 빈틈

- **검색 품질**: "이 검색어로 이 노트가 나와야 한다"를 확인하는 테스트가 없습니다. 의미 점수 기준값(0.6)을 바꿔도 아무 테스트도 실패하지 않습니다. 골든 쿼리 세트와 측정 하네스로 다룹니다.
- **실제 Vision 사용**: `VisionNoteImageAnalyzerTests`는 테스트 대역 없이 실제 OCR을 돌립니다. Vision 연결 확인용으로 두되, 결과가 흔들리면 Spike로 옮깁니다.
- **검색 색인 제거 호출**: 저장소 테스트는 검색 색인 없이(`searchIndex: nil`) 만들어서, 삭제할 때 색인에서 문서를 빼는 비동기 호출은 확인하지 않습니다. 저장된 임베딩 행이 지워지는 것은 확인합니다.
- **아직 변이 검사를 하지 않은 영역**: 사진 미리보기, 연락처 편집, 노트 목록, 화면(View) 코드

## 정리한 테스트

- `TranslationFrameworkSpikeTests` (#170에서 삭제): 사진 라벨(영어)을 Apple Translation으로 한국어로 바꿀 수 있는지 보던 Spike입니다. 검증 없이 결과만 출력했고, 시뮬레이터에서는 번역 API가 동작하지 않아 CI에서 확인할 수 없었습니다. 실기기에서는 언어 쌍이 설치돼 있지 않으면 사용자의 다운로드 승인이 필요합니다. 라벨 번역은 앱에 넣은 고정 사전(`StaticLabelDictionary`, #20)으로 구현돼 있습니다. 코드는 git 기록에 남아 있습니다.

## 새 테스트를 추가할 때

- 원본을 지우는 경로를 만들거나 바꾸면, 파생 데이터(음성 전사, 검색 임베딩, 링크 미리보기, 이미지 분석)가 남지 않는다는 테스트를 같이 둡니다.
  - 예외: 저장공간 관리의 미디어 삭제는 노트를 남기고 원본만 지우므로, 이미지 분석과 분석이 들어간 검색 임베딩은 지우고 음성 전사는 남깁니다(#176).
- 테스트를 쓴 뒤 그 테스트가 지키는 코드를 잠깐 망가뜨려, 실제로 실패하는지 확인합니다.
- UI 테스트는 고정 시간(`sleep`) 대신 화면 상태를 기다립니다(`XCUIElement+Waiting.swift`). "일정 시간 동안 바뀌지 않는다"를 확인할 때만 시간을 기다리고, 그 이유를 주석으로 남깁니다.
