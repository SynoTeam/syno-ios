import SwiftUI

/// 음성 메모 하나를 크게 보여 주는 미리보기 화면입니다 (#160).
/// 사진·파일 미리보기처럼 채팅과 아카이브에서 음성을 누르면 열립니다.
/// 가운데 재생 카드에서 재생·구간 이동·변환 텍스트·파일 앱 저장을 하고, 아래 바로 저장·공유·복사·삭제를 합니다.
struct VoiceMemoPreviewView: View {
  @Environment(\.dismiss) private var dismiss
  let viewModel: ChatViewModel
  let noteID: Note.ID

  @State private var playback = VoiceMemoPlaybackController()
  @State private var isTranscriptPresented = false
  @State private var confirmationAlert: DestructiveConfirmationAlert?
  @State private var toast: Toast?
  /// 파일 앱 저장 위치 선택 화면에 넘길 임시 파일입니다.
  @State private var exportURL: URL?
  /// 임시 파일을 만드는 동안 저장 버튼을 다시 눌러 두 번 열리지 않게 막습니다.
  @State private var isPreparingExport = false

  private var note: Note? {
    viewModel.messages.first { $0.id == noteID }
  }

  var body: some View {
    Group {
      if let note {
        content(for: note)
      } else {
        // 메모가 목록에서 사라지면 닫습니다. 이 화면에서 지운 경우도 여기서 한 번만 닫습니다
        // (삭제 처리에서도 dismiss를 부르면 두 번 불려 한 단계 더 닫힐 수 있습니다).
        Color.clear.onAppear { dismiss() }
      }
    }
    .background(Color.white)
    .navigationTitle("미리보기")
    .navigationBarTitleDisplayMode(.inline)
    .synoBackButton()
    .toolbar(.hidden, for: .tabBar)
    .destructiveConfirmationAlert(item: $confirmationAlert)
    .toast(item: $toast)
    .sheet(isPresented: $isTranscriptPresented) {
      if let note {
        VoiceMemoTranscriptSheet(
          title: note.content,
          state: viewModel.voiceMemoStates[note.id],
          onRetry: { retry(note) }
        )
      }
    }
    .sheet(isPresented: exportPickerBinding) {
      if let exportURL {
        DocumentExportPicker(urls: [exportURL]) { didSave in
          self.exportURL = nil
          if didSave {
            viewModel.markVoiceMemosSaved([noteID])
            toast = Toast(message: "파일에 저장되었습니다", style: .success)
          }
        }
        .ignoresSafeArea()
      }
    }
    // 화면을 벗어나면 재생을 멈춘다.
    .onDisappear { playback.stop() }
  }

  private func content(for note: Note) -> some View {
    let isSaved = viewModel.savedVoiceMemoIDs.contains(note.id)
    return VStack(spacing: 0) {
      Spacer(minLength: 16)

      VoiceMemoPlayerCard(
        note: note,
        isPlaying: playback.isPlaying(note.id),
        elapsed: { playback.elapsed(for: note.id) },
        onTogglePlayback: { togglePlayback(note) },
        onSeek: { time in
          guard let data = note.voiceMemoData else { return }
          playback.seek(noteID: note.id, audioData: data, to: time)
        },
        isSaved: isSaved,
        onShowTranscript: { showTranscript(note) },
        onDownload: { export(note) }
      )
      .padding(.horizontal, 16)

      Spacer(minLength: 16)

      actionBar(for: note, isSaved: isSaved)
        .padding(.bottom, 16)
    }
  }

  /// 시안: 저장(파일 앱), 공유(변환 텍스트), 복사, 삭제
  private func actionBar(for note: Note, isSaved: Bool) -> some View {
    PreviewActionBar {
      Button { export(note) } label: { PreviewActionIcon(.download) }
        .buttonStyle(.plain)
        .disabled(isSaved || isPreparingExport)
        .opacity(isSaved ? 0.4 : 1)
        .accessibilityLabel(isSaved ? "파일에 저장함" : "파일에 저장")

      ShareLink(item: viewModel.voiceMemoShareItem(for: [note]), preview: SharePreview(note.content)) {
        PreviewActionIcon(.share)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("공유하기")

      Button { copy(note) } label: { PreviewActionIcon(.copy) }
        .buttonStyle(.plain)
        .accessibilityLabel("복사하기")

      // 확인창의 "삭제" 버튼과 구분되도록 이름을 다르게 둔다.
      Button { requestDelete(note) } label: { PreviewActionIcon(.trash) }
        .buttonStyle(.plain)
        .accessibilityLabel("음성 메모 삭제")
    }
  }

  private var exportPickerBinding: Binding<Bool> {
    Binding(get: { exportURL != nil }, set: { if !$0 { exportURL = nil } })
  }

  private func togglePlayback(_ note: Note) {
    guard let data = note.voiceMemoData, playback.toggle(noteID: note.id, audioData: data) else {
      toast = Toast(message: "음성 메모를 재생하지 못했습니다.", style: .failure)
      return
    }
  }

  /// 변환 텍스트 모달을 엽니다. 아직 변환 결과가 없으면 변환을 시작합니다.
  private func showTranscript(_ note: Note) {
    isTranscriptPresented = true
    if viewModel.voiceMemoStates[note.id] == nil {
      Task { await viewModel.retryTranscription(for: note) }
    }
  }

  /// 저장부터 실패한 메모는 다시 저장한 뒤 변환하고, 변환만 실패한 메모는 변환만 다시 한다.
  private func retry(_ note: Note) {
    if viewModel.voiceMemoStates[note.id] == .sendFailed {
      Task { await viewModel.retrySend(for: note) }
    } else {
      Task { await viewModel.retryTranscription(for: note) }
    }
  }

  /// 파일 앱 저장 위치 선택 화면을 띄웁니다. 저장하는 순간에 임시 파일을 만듭니다.
  private func export(_ note: Note) {
    guard !isPreparingExport, exportURL == nil else { return }
    isPreparingExport = true
    Task {
      defer { isPreparingExport = false }
      switch await viewModel.fileAppExportURL(for: note.id) {
      case let .ready(url):
        exportURL = url
      case .removed:
        break
      case .failed:
        toast = Toast(message: "저장할 음성 파일을 준비하지 못했습니다. 잠시 후 다시 시도해주세요.", style: .failure)
      }
    }
  }

  private func copy(_ note: Note) {
    guard VoiceMemoPasteboard.copy(note, transcript: viewModel.voiceMemoTranscript(for: note.id)) else { return }
    toast = Toast(message: "음성 메모를 복사했습니다", style: .success)
  }

  private func requestDelete(_ note: Note) {
    confirmationAlert = DestructiveConfirmationAlert(
      title: "이 음성 메모를\n삭제하시겠습니까?",
      message: "삭제한 음성 메모는 복구할 수 없습니다.",
      acknowledgementText: nil
    ) {
      playback.stop()
      // 지우면 메모가 목록에서 빠지고, 위의 note == nil 분기가 화면을 닫는다.
      if !viewModel.deleteMessage(id: note.id) {
        toast = Toast(message: "음성 메모를 삭제하지 못했습니다", style: .failure)
      }
    }
  }
}
