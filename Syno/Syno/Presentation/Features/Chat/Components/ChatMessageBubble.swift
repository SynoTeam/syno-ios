//
//  ChatMessageBubble.swift
//  Syno
//
//  Created by 이승진 on 7/19/26.
//

import SwiftUI
import UIKit

/// 말풍선에서 사용자가 할 수 있는 동작입니다. 값이 nil이면 그 동작을 제공하지 않습니다.
/// 예를 들어 `onDelete`가 없으면 길게 눌렀을 때 삭제 메뉴가 나타나지 않습니다.
struct ChatMessageActions {
  /// 메시지 내용을 클립보드에 복사한 뒤에 불립니다.
  var onCopied: (() -> Void)?
  var onDelete: (() -> Void)?
  var onShowFullText: (() -> Void)?
  var onShowFile: (() -> Void)?
  var onShowPhoto: (() -> Void)?
  /// 음성 미리보기 화면을 엽니다 (#160).
  var onShowVoiceMemo: (() -> Void)?
  /// 파일 앱에 저장합니다. 파일·음성 말풍선에만 줍니다 (#152).
  var onSaveToFiles: (() -> Void)?
  /// 저장하지 못해 대기 중인 메시지를 다시 저장합니다.
  var onRetryPendingSend: (() -> Void)?
  var onRetryTranscription: (() -> Void)?
  /// 전송에 실패한 음성 메모를 다시 보냅니다.
  var onRetryVoiceSend: (() -> Void)?
  var onRetryFileDownload: (() -> Void)?
  var onRetryFileSend: (() -> Void)?
}

/// 말풍선을 그릴 때 쓰는 서로 독립적인 표시 값입니다.
struct ChatMessageDisplayState {
  var pendingStatus: ChatViewModel.PendingMessage.Status?
  var linkPreview: NoteLinkPreviewResult?
  var voiceMemoState: ChatViewModel.VoiceMemoState?
  var fileDownloadState: ChatViewModel.FileDownloadState?
  var fileTransferURL: URL?
  var fileSendFailed: Bool = false
  var highlightQuery: String?
  /// 검색 결과로 이동해 온 메시지를 튀게 만들 때 true입니다.
  var isHighlighted: Bool = false
  /// 목록을 옆으로 밀었을 때 말풍선 오른쪽에 보여줄 시간입니다. 없으면 표시하지 않습니다.
  var revealedTimeText: String?
  /// 목록을 왼쪽으로 민 거리입니다. 0이면 시간이 숨겨져 있습니다.
  var timeRevealOffset: CGFloat = 0
}

/// 내가 남긴 기록을 오른쪽 말풍선으로 표시하는 채팅 메시지 컴포넌트입니다.
struct ChatMessageBubble: View {
  let note: Note
  var state = ChatMessageDisplayState()
  var actions = ChatMessageActions()

  var body: some View {
    ZStack(alignment: .trailing) {
      // 시간은 화면 오른쪽 끝에 고정하고, 말풍선만 왼쪽으로 밀려나 그 자리를 비운다.
      if let revealedTimeText = state.revealedTimeText {
        Text(revealedTimeText)
          .typeStyle(.caption1)
          .foregroundStyle(.gray400)
          .fixedSize()
          .offset(x: 8)
          .opacity(min(1, state.timeRevealOffset / 40))
      }

      bubbleWithMenu
        .frame(maxWidth: .infinity, alignment: .trailing)
        .offset(x: -state.timeRevealOffset)
    }
  }

  private var bubbleWithMenu: some View {
    messageStack
    .contextMenu {
      if note.fileName == nil {
        Button {
          UIPasteboard.general.string = note.content
          actions.onCopied?()
        } label: {
          Label("복사하기", icon: .copy)
        }
      }

      if let onSaveToFiles = actions.onSaveToFiles {
        Button(action: onSaveToFiles) {
          Label("저장하기", icon: .download)
        }
      }

      shareLink

      if let onDelete = actions.onDelete {
        Button(role: .destructive, action: onDelete) {
          Label("삭제하기", destructiveIcon: .trash)
        }
      }
    }
  }

  private var messageStack: some View {
    VStack(alignment: .trailing, spacing: 4) {
      messageContent

      if let linkPreview = state.linkPreview {
        LinkPreviewCard(preview: linkPreview)
          .frame(width: 228)
      }
      if let voiceMemoState = state.voiceMemoState { voiceTranscriptView(voiceMemoState) }
      if state.fileSendFailed { transferFailedView(title: "전송 실패", onRetry: actions.onRetryFileSend) }

      if let pendingStatus = state.pendingStatus {
        pendingStatusView(pendingStatus)
      }
    }
    .frame(maxWidth: 298, alignment: .trailing)
    .contentShape(Rectangle())
    // 검색 결과로 이동해 온 메시지가 통통 튀어 위치를 알려준다.
    .scaleEffect(state.isHighlighted ? 1.08 : 1, anchor: .trailing)
    .animation(.spring(duration: 0.45, bounce: 0.6), value: state.isHighlighted)
  }

  @ViewBuilder
  private var messageContent: some View {
    if note.voiceMemoData != nil {
      // 재생 버튼은 말풍선 안에서 바로 재생하고, 나머지 부분을 누르면 미리보기 화면이 열린다 (#160).
      VoiceMemoCard(note: note)
        .contentShape(RoundedRectangle(cornerRadius: 20))
        .onTapGesture {
          actions.onShowVoiceMemo?()
        }
        .accessibilityAction(named: "미리보기 열기") {
          actions.onShowVoiceMemo?()
        }
    } else if note.fileName != nil {
      FileCard(
        note: note,
        downloadState: state.fileDownloadState,
        onRetryDownload: actions.onRetryFileDownload,
        onOpen: actions.onShowFile
      )
    } else if
      let imageData = note.imageData,
      let uiImage = UIImage(data: imageData)
    {
      // 정사각형으로 자르지 않고 원본 비율에 가깝게 보여준다 (#138).
      let size = ChatPhotoLayout.singlePhotoSize(for: uiImage.size)
      Image(uiImage: uiImage)
        .resizable()
        .aspectRatio(contentMode: .fill)
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .contentShape(RoundedRectangle(cornerRadius: 24))
        .onTapGesture {
          actions.onShowPhoto?()
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("사진 크게 보기")
    } else if isLinkOnlyMessage {
      // 링크만 보낸 메시지는 주소 텍스트 없이 아래의 링크 미리보기 카드만 보여준다.
      EmptyView()
    } else {
      VStack(alignment: .leading, spacing: 0) {
        contentText
          .typeStyle(.subheadline)
          .foregroundStyle(.gray900)
          .multilineTextAlignment(.leading)
          .lineLimit(shouldShowFullTextLink ? 10 : nil)

        if shouldShowFullTextLink, let onShowFullText = actions.onShowFullText {
          Divider()
            .padding(.vertical, 10)

          Button(action: onShowFullText) {
            HStack {
              Text("전체보기")
                .typeStyle(.footnoteEmphasized)
                .foregroundStyle(.gray900)

              Spacer()

              Image(.chevronRight)
                .resizable()
                .renderingMode(.template)
                .frame(width: 16, height: 16)
                .foregroundStyle(.gray400)
            }
          }
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(.gray5)
      .clipShape(RoundedRectangle(cornerRadius: 24))
    }
  }

  @ViewBuilder private func voiceTranscriptView(_ state: ChatViewModel.VoiceMemoState) -> some View {
    switch state {
    case .transcribing:
      transcriptBox {
        HStack(spacing: 6) {
          ProgressView().controlSize(.small)
          Text("STT 변환 중")
            .typeStyle(.subheadline)
            .foregroundStyle(.gray500)
        }
      }
    case let .transcribed(result):
      transcriptBox {
        Text(result.text)
          .typeStyle(.subheadline)
          .foregroundStyle(.gray900)
          .multilineTextAlignment(.leading)
      }
    case .transcriptFailed:
      transferFailedView(title: "STT 변환 실패", onRetry: actions.onRetryTranscription)
    case .sendFailed:
      HStack {
        Text("전송에 실패했습니다")
        if let onRetryVoiceSend = actions.onRetryVoiceSend {
          Button("다시 시도", action: onRetryVoiceSend)
            .foregroundStyle(.violet500)
        }
      }
      .typeStyle(.caption1)
      .foregroundStyle(.errorRed)
    }
  }

  /// 음성 메모 아래에 붙는 STT 결과 말풍선입니다. 텍스트 말풍선과 같은 배경과 모서리를 쓰고 위쪽에 작은 라벨을 둡니다. 글이 짧으면 내용 길이에 맞춰지고 최대 폭은 말풍선 폭(298)입니다.
  private func transcriptBox<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("STT")
        .typeStyle(.footnoteEmphasized)
        .foregroundStyle(.gray400)

      content()
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 16)
    .background(.gray5)
    .clipShape(RoundedRectangle(cornerRadius: 24))
  }

  private func transferFailedView(title: String, onRetry: (() -> Void)?) -> some View {
    HStack(spacing: 8) {
      Text(title)
        .typeStyle(.caption1Emphasized)
        .foregroundStyle(.errorRed)

      if let onRetry {
        Button(action: onRetry) {
          Circle()
            .fill(.bgError01)
            .frame(width: 24, height: 24)
            .overlay {
              Image(.refresh)
                .resizable()
                .renderingMode(.template)
                .foregroundStyle(.errorRed)
                .frame(width: 14, height: 14)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("다시 시도")
      }
    }
  }

  private var shouldShowFullTextLink: Bool {
    note.content.count > 180
  }

  /// 미리보기 카드가 있고 내용이 링크 하나뿐일 때 true입니다. 이때 주소 텍스트 말풍선을 숨깁니다.
  private var isLinkOnlyMessage: Bool {
    state.linkPreview != nil && Self.isLinkOnly(note.content)
  }

  /// 앞뒤 공백을 뺀 내용 전체가 링크 하나인지 판정합니다.
  /// 링크와 다른 글이 섞여 있거나 링크가 여러 개면 글이 사라지지 않도록 false입니다.
  static func isLinkOnly(_ content: String) -> Bool {
    let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
    let range = NSRange(trimmed.startIndex..., in: trimmed)
    guard
      !trimmed.isEmpty,
      let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue),
      let match = detector.firstMatch(in: trimmed, range: range)
    else {
      return false
    }
    return match.range == range
  }

  @ViewBuilder
  private var shareLink: some View {
    if let fileTransferURL = state.fileTransferURL {
      ShareLink(item: fileTransferURL, preview: SharePreview(note.fileName ?? "파일")) {
        Label("공유하기", icon: .share)
      }
    } else if let imageData = note.imageData, let uiImage = UIImage(data: imageData) {
      ShareLink(item: Image(uiImage: uiImage), preview: SharePreview("사진", image: Image(uiImage: uiImage))) {
        Label("공유하기", icon: .share)
      }
    } else if let linkPreview = state.linkPreview {
      ShareLink(item: linkPreview.siteURL) {
        Label("공유하기", icon: .share)
      }
    } else {
      ShareLink(item: note.content) {
        Label("공유하기", icon: .share)
      }
    }
  }

  /// 검색어와 일치하는 모든 부분을 하이라이트한 본문입니다. 검색 중이 아니면 일반 텍스트입니다.
  private var contentText: Text {
    Text(highlighting: note.content, query: state.highlightQuery)
  }

  @ViewBuilder
  private func pendingStatusView(_ status: ChatViewModel.PendingMessage.Status) -> some View {
    switch status {
    case .sending:
      HStack(spacing: 6) {
        ProgressView()
          .controlSize(.small)
        Text("전송 중")
      }
      .typeStyle(.caption1)
      .foregroundStyle(.gray500)
    case .failed:
      HStack(spacing: 8) {
        Text("전송에 실패했습니다")
          .typeStyle(.caption1)
          .foregroundStyle(.errorRed)

        if let onRetry = actions.onRetryPendingSend {
          Button("다시 시도", action: onRetry)
            .typeStyle(.caption1)
            .foregroundStyle(.violet500)
        }
      }
    }
  }
}

struct LinkPreviewCard: View {
  let preview: NoteLinkPreviewResult
  /// 카드 전체 높이입니다. 주면 글 영역 높이를 고정하고 남는 높이를 이미지가 채워, 제목 길이나 글꼴과
  /// 관계없이 모든 카드 높이가 같아집니다(아카이브). 없으면 이미지 영역이 120입니다(채팅 말풍선).
  var height: CGFloat?
  /// 카드 바탕색입니다. 흰 화면에 놓이는 아카이브에서는 gray50을 씁니다.
  var background: Color = .white

  /// 제목 두 줄과 주소 한 줄, 안쪽 여백이 들어가는 글 영역 높이입니다.
  private static let textAreaHeight: CGFloat = 74

  var body: some View {
    Link(destination: preview.siteURL) {
      VStack(alignment: .leading, spacing: 0) {
        // 채우기(fill) 이미지는 원본 비율대로 커지려 해서 카드 폭을 밀어내므로,
        // 크기는 바탕 색이 정하고 이미지는 overlay로 얹어 바깥에서 준 폭을 넘지 않게 한다.
        Color.gray100
          .frame(height: height.map { $0 - Self.textAreaHeight } ?? 120)
          .overlay {
            if let imageURL = preview.imageURL {
              // 실패하면 다시 시도하고, 끝내 불러오지 못하면 빈 회색 대신 링크 아이콘을 보여 준다 (#161).
              RemoteImage(url: imageURL) { image in
                image.resizable().aspectRatio(contentMode: .fill)
              } placeholder: {
                Color.gray100
              } failure: {
                linkIcon
              }
            } else {
              linkIcon
            }
          }
          .clipped()

        VStack(alignment: .leading, spacing: 4) {
          Text(preview.title)
            .typeStyle(.footnoteEmphasized)
            .foregroundStyle(.gray900)
            // 제목이 한 줄이어도 두 줄 공간을 확보해 카드 높이를 맞춘다.
            .lineLimit(2, reservesSpace: true)
            .multilineTextAlignment(.leading)
          Text(preview.siteURL.host ?? preview.siteURL.absoluteString)
            .typeStyle(.caption1)
            .foregroundStyle(.violet500)
            .underline()
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .frame(height: height == nil ? nil : Self.textAreaHeight, alignment: .topLeading)
      }
      .background(background)
      .clipShape(RoundedRectangle(cornerRadius: 16))
    }
    .buttonStyle(.plain)
  }

  private var linkIcon: some View {
    Image(.link)
      .resizable()
      .renderingMode(.template)
      .frame(width: 28, height: 28)
      .foregroundStyle(.gray400)
  }
}

#Preview("전송 실패 재시도") {
  ChatMessageBubble(
    note: Note(contactName: "테스트", content: "파일.zip", fileName: "파일.zip", fileSize: 27_000_000),
    state: ChatMessageDisplayState(fileSendFailed: true),
    actions: ChatMessageActions(onRetryFileSend: {})
  )
  .padding()
  .background(Color.gray50)
}
