# Spike: 긴 음성 파일 변환 (SpeechAnalyzer)

이슈 #148. 앱에서 녹음한 짧은 메모는 변환되지만, 다른 앱에서 가져온 음성 파일은 변환에 실패하는 문제를 조사했습니다.

## 가설
- 예전 `SFSpeechRecognizer`의 서버 인식은 약 1분까지만 처리합니다. 가져온 녹음은 대개 이보다 깁니다.
- 변환용 임시 파일을 형식과 상관없이 항상 `.m4a`로 만들어, mp3·wav 등을 읽지 못할 수 있습니다.

## 확인한 것 (2026-11-29)
| 환경 | 음성 | 결과 |
|---|---|---|
| macOS 26, `SpeechAnalyzer` + `SpeechTranscriber`(ko_KR) | 2초 | 전체 변환 |
| macOS 26, 같은 방식 | 63초 회의 메모(`say -v Yuna`) | 처음부터 마지막 문장까지 변환(485자) |
| iOS 26.2 시뮬레이터 | 같은 63초 파일 | `SpeechTranscriber.isAvailable == false`라 확인 불가 |

- 맥 명령줄에서는 `SFSpeechRecognizer` 권한을 받을 수 없어 예전 방식과 직접 비교하지 못했습니다.
- 처음 한 번은 한국어 인식 모델을 내려받습니다(`AssetInventory`).

## 결정
- 기기가 지원하면 `SpeechAnalyzer`로 변환하고, 지원하지 않거나 실패하면 예전 방식으로 다시 시도합니다.
- 임시 파일 확장자는 데이터 머리로 판단한 실제 형식을 씁니다(`AudioFileType`).

## 남은 확인 (실기기)
- [ ] 1분이 넘는 음성 메모 앱 녹음을 가져와 끝까지 변환되는지
- [ ] mp3·wav 파일 변환
- [ ] 모델을 처음 내려받을 때 걸리는 시간과 네트워크가 없을 때 동작
- [ ] `SpeechAnalyzerLongAudioSpikeTests`를 실기기에서 Spike 플랜으로 실행
