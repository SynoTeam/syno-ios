//
//  ChatView.swift
//  Syno
//
//  Created by 이승진 on 7/19/26.
//

import SwiftUI
import UniformTypeIdentifiers

/// 연락처별로 나에게 보내는 형식의 기록을 남기는 채팅 화면입니다.
struct ChatView: View {
  @State private var viewModel: ChatViewModel
  @State private var timeRevealOffset: CGFloat = 0
  /// 검색 결과에서 들어왔을 때 처음 보여줄 메시지입니다. 이동을 마치면 비웁니다.
  @State private var pendingInitialMessageID: Note.ID?
  @State private var highlightedMessageID: Note.ID?
  /// 목록이 처음 채워진 뒤인지 여부입니다. 처음에는 스크롤뷰의 하단 초기 앵커가 위치를 잡도록 두고,
  /// 그 뒤에 최신 메시지가 바뀌면 애니메이션 없이 곧바로 맨 아래로 이동합니다.
  @State private var hasPositionedInitialScroll = false
  @State private var isShowingPhotosPicker = false
  @State private var isShowingCamera = false
  @State private var isShowingFilePicker = false
  @State private var isShowingVoiceMemoPicker = false
  @State private var isMessageSearchPresented = false
  @State private var currentMatchIndex = 0
  @State private var isShowingArchive = false
  @State private var deniedPermission: PermissionKind?
  /// 채팅 안에서 여러 메시지를 골라 삭제하는 선택 모드입니다.
  @State private var selection = ChatSelectionState()
  @State private var deletionAlert: DestructiveConfirmationAlert?
  @State private var toast: Toast?
  @State private var fullTextNote: Note?
  @State private var photoPreviewNoteID: Note.ID?
  @State private var filePreviewNoteID: Note.ID?
  @State private var voicePreviewNoteID: Note.ID?
  /// 파일 앱 저장 위치 선택 화면에 넘길 파일입니다 (#152).
  @State private var fileAppExportURL: URL?
  /// 임시 파일을 만드는 중입니다. 이 동안 다른 저장하기는 무시해 두 요청이 저장 화면을 덮어쓰지 않게 합니다.
  @State private var isPreparingFileAppExport = false
  @State private var toastedFailedFileDownloadIds: Set<Note.ID> = []
  @State private var voiceRecorder = VoiceRecorder()
  @FocusState private var isInputFocused: Bool

  init(
    contact: Contact,
    initialMessageID: Note.ID? = nil,
    repository: any NoteRepository,
    imageAnalyzer: any NoteImageAnalyzing,
    imageAnalysisRepository: any NoteImageAnalysisRepository,
    linkPreviewFetcher: any NoteLinkPreviewFetching = NoopNoteLinkPreviewFetcher(),
    linkPreviewRepository: any NoteLinkPreviewRepository = NoopNoteLinkPreviewRepository(),
    labelTranslator: any LabelTranslating,
    voiceTranscriber: any NoteVoiceTranscribing,
    voiceTranscriptRepository: any NoteVoiceTranscriptRepository,
    analytics: any AnalyticsTracking = NoopAnalyticsTracking()
  ) {
    _pendingInitialMessageID = State(initialValue: initialMessageID)
    _viewModel = State(
      initialValue: ChatViewModel(
        contact: contact,
        repository: repository,
        imageAnalyzer: imageAnalyzer,
        imageAnalysisRepository: imageAnalysisRepository,
        linkPreviewFetcher: linkPreviewFetcher,
        linkPreviewRepository: linkPreviewRepository,
        labelTranslator: labelTranslator,
        voiceTranscriber: voiceTranscriber,
        voiceTranscriptRepository: voiceTranscriptRepository,
        analytics: analytics
      )
    )
  }

  var body: some View {
    navigationContent
      .chatPhotoAttachment(
        isShowingPhotosPicker: $isShowingPhotosPicker,
        isShowingCamera: $isShowingCamera,
        onSend: { datas in
          Task { await viewModel.sendImages(datas) }
        },
        onToast: { toast = $0 }
      )
      .sheet(isPresented: $isShowingFilePicker) {
        FileDocumentPicker { url in
          Task { await viewModel.sendFile(url: url) }
        }
      }
      .modifier(presentedModifier)
  }

  /// 화면 본체입니다. 메시지 목록과 하단 바(입력창 또는 선택 모드 삭제 바)로 구성합니다.
  private var content: some View {
    VStack(spacing: 0) {
      messagesScrollView
      if selection.isActive {
        ChatSelectionBar(selectedCount: selection.count, onDelete: requestSelectionDeletion)
      } else {
        ChatInputBar(
          text: binding(\.messageText),
          isFocused: $isInputFocused,
          canSend: viewModel.canSend,
          recorder: voiceRecorder,
          onCamera: { Task { await openCamera() } },
          onAlbum: { isShowingPhotosPicker = true },
          onFile: { isShowingFilePicker = true },
          onVoiceMemo: { isShowingVoiceMemoPicker = true },
          onSendTapped: handleSendTapped
        )
      }
    }
    .background(Color.gray50)
    .toast(item: $toast)
    .sheet(isPresented: isShowingFileAppExport) {
      if let fileAppExportURL {
        DocumentExportPicker(urls: [fileAppExportURL]) { didSave in
          self.fileAppExportURL = nil
          if didSave {
            toast = Toast(message: "파일에 저장되었습니다", style: .success)
          }
        }
        .ignoresSafeArea()
      }
    }
    .onChange(of: viewModel.messages.map(\.id)) { _, messageIDs in
      selection.retain(only: Set(messageIDs))
    }
    .onChange(of: viewModel.fileDownloadStates) { _, newStates in
      handleFileDownloadStateChange(newStates)
    }
  }

  /// 제목, 툴바, 검색 등 네비게이션 영역 설정을 붙인 화면입니다.
  private var navigationContent: some View {
    content
      .navigationTitle(selection.isActive ? "\(selection.count)개 선택" : viewModel.contact.name)
      .navigationBarTitleDisplayMode(.inline)
      .synoBackButton(isHidden: selection.isActive)
      .toolbar { toolbarContent }
      .navigationDestination(isPresented: $isShowingArchive) {
        ArchiveView(viewModel: viewModel)
      }
      .background { messageSearchHost }
      .onChange(of: isMessageSearchPresented) { _, isPresented in
        if !isPresented {
          viewModel.messageSearchText = ""
          currentMatchIndex = 0
        }
      }
      .tint(.gray950)
      .trackScreen("chat")
      .scrollDismissesKeyboard(.interactively)
  }

  /// 검색 아이콘을 눌렀을 때만 시스템 검색창을 붙입니다.
  /// 항상 붙여 두면 목록을 맨 위로 당길 때 검색창이 따로 나타나므로, 본체가 다시 만들어지지 않게 background에 둡니다.
  @ViewBuilder
  private var messageSearchHost: some View {
    if isMessageSearchPresented {
      Color.clear
        .searchable(
          text: binding(\.messageSearchText),
          isPresented: $isMessageSearchPresented,
          prompt: "이 채팅에서 검색"
        )
    }
  }

  @ToolbarContentBuilder
  private var toolbarContent: some ToolbarContent {
    if selection.isActive {
      ToolbarItem(placement: .topBarLeading) {
        Button("취소") {
          selection.end()
        }
      }
      ToolbarItem(placement: .topBarTrailing) {
        Button("선택 해제") {
          selection.clearSelection()
        }
        .disabled(selection.isEmpty)
      }
    } else {
      ToolbarItemGroup(placement: .topBarTrailing) {
        Button {
          isInputFocused = false
          isMessageSearchPresented = true
        } label: {
          Image(.search)
            .renderingMode(.template)
        }
        .accessibilityLabel("메시지 검색")

        Button {
          isShowingArchive = true
        } label: {
          Image(.menu)
            .renderingMode(.template)
        }
        .accessibilityLabel("아카이브")
      }
    }
  }

  /// 메시지 로드, 오류 알럿, 전체 보기 시트, 파일 미리보기, 삭제 확인 알럿을 붙이는 modifier입니다.
  private var presentedModifier: some ViewModifier {
    ChatPresentedModifier(
      loadMessages: { await viewModel.loadMessages() },
      persistenceError: persistenceErrorBinding,
      persistenceErrorMessage: viewModel.persistenceError ?? "",
      clearPersistenceError: viewModel.clearPersistenceError,
      fullTextNote: $fullTextNote,
      filePreviewNoteID: $filePreviewNoteID,
      voicePreviewNoteID: $voicePreviewNoteID,
      deletionAlert: $deletionAlert,
      deniedPermission: $deniedPermission,
      photoPreviewNoteID: $photoPreviewNoteID,
      isShowingVoiceMemoPicker: $isShowingVoiceMemoPicker,
      onPickVoiceMemo: { url in Task { await viewModel.sendVoiceMemoFile(url: url) } },
      fullTextView: { note in fullTextView(for: note) },
      filePreviewView: { noteID in FilePreviewView(viewModel: viewModel, noteID: noteID) },
      photoPreviewView: { noteID in PhotoPreviewView(viewModel: viewModel, noteID: noteID) },
      voicePreviewView: { noteID in VoiceMemoPreviewView(viewModel: viewModel, noteID: noteID) }
    )
  }

  private func fullTextView(for note: Note) -> some View {
    FullTextMessageView(
      note: note,
      onDelete: { note in
        let didDelete = deleteMessage(note)
        if didDelete {
          toast = Toast(message: "메시지가 삭제되었습니다", style: .success, icon: .trash)
        }
        return didDelete
      }
    )
    .presentationDetents([.large])
    .presentationDragIndicator(.visible)
  }

  private var messagesScrollView: some View {
    ScrollViewReader { proxy in
      VStack(spacing: 0) {
        ScrollView {
          if viewModel.messages.isEmpty && viewModel.pendingMessages.isEmpty && !viewModel.isLoadingMessages {
            ChatEmptyStateView()
          } else {
            LazyVStack(alignment: .trailing, spacing: 12) {
              ForEach(viewModel.messageSections) { section in
                ChatDateDivider(title: section.title)

                ForEach(section.items) { item in
                  messageRow(for: item)
                }
              }

              ForEach(viewModel.pendingMessages) { pendingMessage in
                ChatMessageBubble(
                  note: pendingMessage.note,
                  state: ChatMessageDisplayState(pendingStatus: pendingMessage.status),
                  actions: ChatMessageActions(
                    onRetryPendingSend: {
                      viewModel.retryPendingMessage(id: pendingMessage.id)
                    }
                  )
                )
                .id(pendingMessage.id)
              }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 24)
          }
        }
        // 목록이 처음 생길 때 맨 위에서 내려가지 않고 처음부터 맨 아래 위치로 그려진다.
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        // 그린 뒤에 말풍선 높이가 바뀌어도(지연 렌더링되는 행의 실제 높이, 이미지 로드 등) 맨 아래 기준 위치를 유지한다.
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        // 빈 화면에서 메시지가 생기면 스크롤뷰를 새로 만들어 위의 초기 위치가 다시 적용되게 한다.
        .id(viewModel.messages.isEmpty && viewModel.pendingMessages.isEmpty)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("chat.messageList")
        // 메시지 사이 빈 곳이나 바탕을 누르면 키보드를 내린다. 말풍선 안의 버튼과 탭은 그대로 먼저 동작한다.
        .dismissKeyboardOnTap($isInputFocused)
        .gesture(
          LeftwardPanGesture(
            onChanged: updateTimeReveal,
            onEnded: endTimeReveal
          )
        )
        .overlay(alignment: .bottom) {
          if isMessageSearchPresented, !viewModel.messageSearchResults.isEmpty {
            matchNavigator(with: proxy)
          }
        }
        .onAppear {
          guard !scrollToInitialMessageIfNeeded(with: proxy) else {
            return
          }
          hasPositionedInitialScroll = !viewModel.messages.isEmpty
        }
        .onChange(of: viewModel.messages.last?.id) { oldMessageID, newMessageID in
          guard !scrollToInitialMessageIfNeeded(with: proxy) else {
            return
          }
          guard hasPositionedInitialScroll else {
            // 처음 목록이 채워질 때는 스크롤뷰의 하단 초기 앵커가 위치를 잡는다.
            hasPositionedInitialScroll = true
            return
          }
          guard oldMessageID != nil else {
            // 빈 목록에서 처음 메시지가 생기면 스크롤뷰가 새로 만들어지므로 애니메이션 없이 맞춘다.
            scrollToLatestMessage(with: proxy, animated: false)
            return
          }
          // 이미 있던 목록에 새 메시지가 이어 붙으면 기존처럼 부드럽게 내려간다.
          scrollToMessage(newMessageID, with: proxy)
        }
        .onChange(of: viewModel.pendingMessages.last?.id) { _, pendingMessageID in
          guard let pendingMessageID else {
            return
          }
          withAnimation(.snappy(duration: 0.2)) {
            proxy.scrollTo(pendingMessageID, anchor: .bottom)
          }
        }
        .onChange(of: isInputFocused) { _, isFocused in
          if isFocused {
            scrollToLatestMessageAfterKeyboardAppears(with: proxy)
          }
        }
        .onChange(of: viewModel.messageSearchText) { _, _ in
          currentMatchIndex = max(0, viewModel.messageSearchResults.count - 1)
          scrollToCurrentMatch(with: proxy)
        }
      }
    }
  }

  /// 목록을 왼쪽으로 밀면 말풍선이 따라 밀리며 시간이 나타나고, 손을 떼면 돌아옵니다.
  /// 왼쪽 드래그에서만 시작해서 오른쪽으로 미는 뒤로가기 스와이프와 겹치지 않습니다.
  private func updateTimeReveal(distance: CGFloat) {
    guard !selection.isActive else {
      return
    }
    // 최대 거리에 가까워질수록 저항이 생기도록 줄인다.
    let limit = Self.maxTimeRevealOffset
    timeRevealOffset = distance <= limit ? distance : limit + (distance - limit) * 0.2
  }

  private func endTimeReveal() {
    withAnimation(.snappy(duration: 0.25)) {
      timeRevealOffset = 0
    }
  }

  private static let maxTimeRevealOffset: CGFloat = 64

  private func matchNavigator(with proxy: ScrollViewProxy) -> some View {
    HStack(spacing: 16) {
      Text("\(currentMatchIndex + 1)/\(viewModel.messageSearchResults.count)")
        .typeStyle(.footnoteEmphasized)
        .foregroundStyle(.white)

      HStack(spacing: 4) {
        Button {
          goToPreviousMatch(with: proxy)
        } label: {
          Image(.chevronUp)
            .resizable()
            .renderingMode(.template)
            .frame(width: 20, height: 20)
            .frame(width: 28, height: 28)
        }
        .disabled(currentMatchIndex <= 0)

        Button {
          goToNextMatch(with: proxy)
        } label: {
          Image(.chevronDown)
            .resizable()
            .renderingMode(.template)
            .frame(width: 20, height: 20)
            .frame(width: 28, height: 28)
        }
        .disabled(currentMatchIndex >= viewModel.messageSearchResults.count - 1)
      }
      .foregroundStyle(.white)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
    .background(Color.gray900)
    .clipShape(Capsule())
    .padding(.bottom, 12)
  }

  private func goToPreviousMatch(with proxy: ScrollViewProxy) {
    guard currentMatchIndex > 0 else {
      return
    }
    currentMatchIndex -= 1
    scrollToCurrentMatch(with: proxy)
  }

  private func goToNextMatch(with proxy: ScrollViewProxy) {
    guard currentMatchIndex < viewModel.messageSearchResults.count - 1 else {
      return
    }
    currentMatchIndex += 1
    scrollToCurrentMatch(with: proxy)
  }

  private func scrollToCurrentMatch(with proxy: ScrollViewProxy) {
    guard viewModel.messageSearchResults.indices.contains(currentMatchIndex) else {
      return
    }
    scrollToMessage(viewModel.messageSearchResults[currentMatchIndex].id, with: proxy)
  }

  private func scrollToMessage(_ messageId: Note.ID?, with proxy: ScrollViewProxy) {
    guard let messageId else {
      return
    }

    withAnimation(.snappy(duration: 0.2)) {
      proxy.scrollTo(rowAnchorID(for: messageId), anchor: .bottom)
    }
  }

  /// 검색 결과에서 지정한 메시지가 로드되어 있으면 그 위치로 이동하고 잠깐 강조합니다.
  /// 이동했으면 true를 반환해 최신 메시지로 가는 기본 스크롤을 건너뛰게 합니다.
  private func scrollToInitialMessageIfNeeded(with proxy: ScrollViewProxy) -> Bool {
    guard
      let targetID = pendingInitialMessageID,
      viewModel.messages.contains(where: { $0.id == targetID })
    else {
      return false
    }

    pendingInitialMessageID = nil
    Task { @MainActor in
      // 지연 로딩되는 목록이 먼저 배치된 뒤 이동해야 먼 위치도 정확히 맞는다.
      try? await Task.sleep(for: .milliseconds(100))
      proxy.scrollTo(rowAnchorID(for: targetID), anchor: .center)
      hasPositionedInitialScroll = true
      // 스크롤이 자리를 잡은 뒤에 튀어야 눈에 보인다.
      try? await Task.sleep(for: .milliseconds(250))
      highlightedMessageID = targetID
      try? await Task.sleep(for: .milliseconds(180))
      highlightedMessageID = nil
    }
    return true
  }

  private func scrollToLatestMessage(with proxy: ScrollViewProxy, animated: Bool) {
    guard let messageId = viewModel.messages.last?.id else {
      return
    }

    if animated {
      withAnimation(.snappy(duration: 0.2)) {
        proxy.scrollTo(rowAnchorID(for: messageId), anchor: .bottom)
      }
    } else {
      proxy.scrollTo(rowAnchorID(for: messageId), anchor: .bottom)
    }
  }

  private func scrollToLatestMessageAfterKeyboardAppears(with proxy: ScrollViewProxy) {
    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(250))
      scrollToLatestMessage(with: proxy, animated: true)
    }
  }

  /// 채팅 목록의 한 줄입니다. 일반 메시지와 같이 보낸 사진 묶음을 구분해서 그립니다.
  @ViewBuilder
  private func messageRow(for item: ChatMessageItem) -> some View {
    switch item {
    case let .single(note):
      selectableRow(ids: [note.id]) { singleBubble(for: note) }
    case let .photoGroup(notes):
      selectableRow(ids: notes.map(\.id)) { photoGroupBubble(for: notes) }
    }
  }

  /// 선택 가능한 줄입니다. 묶음은 안의 모든 사진이 함께 선택되고 해제됩니다.
  private func selectableRow<Content: View>(
    ids: [Note.ID],
    @ViewBuilder content: () -> Content
  ) -> some View {
    ChatSelectableRow(
      isSelectionActive: selection.isActive,
      isSelected: selection.isSelected(ids),
      onToggle: { selection.toggle(ids) },
      content: content
    )
    .id(ids[0])
  }

  private func singleBubble(for message: Note) -> some View {
    ChatMessageBubble(
      note: message,
      state: messageDisplayState(for: message),
      actions: messageActions(for: message)
    )
  }

  private func messageDisplayState(for message: Note) -> ChatMessageDisplayState {
    ChatMessageDisplayState(
      linkPreview: viewModel.linkPreviews[message.id],
      voiceMemoState: viewModel.voiceMemoStates[message.id],
      fileDownloadState: viewModel.fileDownloadStates[message.id],
      fileTransferURL: viewModel.fileTransferURLs[message.id],
      fileSendFailed: viewModel.fileSendFailedIds.contains(message.id),
      highlightQuery: isMessageSearchPresented ? viewModel.messageSearchText : nil,
      isHighlighted: highlightedMessageID == message.id,
      revealedTimeText: message.chatTimeText,
      timeRevealOffset: selection.isActive ? 0 : timeRevealOffset
    )
  }

  private func messageActions(for message: Note) -> ChatMessageActions {
    ChatMessageActions(
      onCopied: {
        // 메뉴가 닫힐 때 입력창으로 포커스가 돌아가 키보드가 올라오지 않게 한다.
        isInputFocused = false
        toast = Toast(message: "노트가 복사되었습니다", style: .success, icon: .copy)
      },
      onDelete: { requestDelete(ids: [message.id]) },
      onShowFullText: { fullTextNote = message },
      onShowFile: { filePreviewNoteID = message.id },
      onShowPhoto: { photoPreviewNoteID = message.id },
      onShowVoiceMemo: { voicePreviewNoteID = message.id },
      onSaveToFiles: ChatSaveMenu.canSaveToFiles(message) ? { saveToFiles(message) } : nil,
      onRetryTranscription: { Task { await viewModel.retryTranscription(for: message) } },
      onRetryVoiceSend: { Task { await viewModel.retrySend(for: message) } },
      onRetryFileDownload: { viewModel.retryFileDownload(for: message) },
      onRetryFileSend: { viewModel.retrySendFile(for: message) }
    )
  }

  /// 파일 앱 저장 위치 선택 화면을 띄웁니다. 임시 파일을 만든 뒤 띄웁니다.
  private func saveToFiles(_ note: Note) {
    isInputFocused = false
    guard !isPreparingFileAppExport, fileAppExportURL == nil else { return }
    isPreparingFileAppExport = true
    Task {
      defer { isPreparingFileAppExport = false }
      switch await viewModel.fileAppExportURL(for: note.id) {
      case let .ready(url):
        fileAppExportURL = url
      case .removed:
        break
      case .failed:
        toast = Toast(message: "저장할 파일을 준비하지 못했습니다. 잠시 후 다시 시도해주세요.", style: .failure)
      }
    }
  }

  private var isShowingFileAppExport: Binding<Bool> {
    Binding(get: { fileAppExportURL != nil }, set: { if !$0 { fileAppExportURL = nil } })
  }

  private func photoGroupBubble(for notes: [Note]) -> some View {
    ChatPhotoGroupBubble(
      notes: notes,
      onDelete: { requestDelete(ids: notes.map(\.id)) },
      onShowPhoto: { photoPreviewNoteID = $0.id },
      isHighlighted: notes.contains { $0.id == highlightedMessageID },
      revealedTimeText: notes.last?.chatTimeText,
      timeRevealOffset: selection.isActive ? 0 : timeRevealOffset
    )
  }

  /// 메시지 id가 같이 보낸 사진 묶음 안에 있으면 목록에서 그 줄을 가리키는 첫 사진의 id로 바꿉니다.
  private func rowAnchorID(for messageID: Note.ID) -> Note.ID {
    for section in viewModel.messageSections {
      for item in section.items {
        if case let .photoGroup(notes) = item, notes.contains(where: { $0.id == messageID }) {
          return item.id
        }
      }
    }
    return messageID
  }

  /// 길게 눌러 고른 메시지를 먼저 선택한 상태로 선택 모드를 시작합니다.
  private func requestDelete(ids: [Note.ID]) {
    isInputFocused = false
    selection.begin(with: ids)
  }

  private func requestSelectionDeletion() {
    let count = selection.count
    guard count > 0 else {
      return
    }

    deletionAlert = DestructiveConfirmationAlert(
      title: count > 1 ? "\(count)개의 노트를 삭제하시겠습니까?" : "이 노트를 삭제하시겠습니까?",
      message: "삭제한 노트는 복구할 수 없어요",
      acknowledgementText: nil
    ) {
      deleteSelectedMessages()
    }
  }

  private func deleteSelectedMessages() {
    let deletedCount = selection.count
    guard viewModel.deleteMessages(ids: selection.selectedIDs) else {
      toast = Toast(message: "메시지 삭제 실패했습니다", style: .failure)
      return
    }

    selection.end()
    toast = Toast(
      message: "메시지 \(deletedCount)개가 삭제되었습니다",
      style: .success,
      icon: .trash
    )
  }

  private func openCamera() async {
    switch await PermissionChecker.requestCameraAccess() {
    case .granted:
      isShowingCamera = true
    case .declinedInPrompt:
      break
    case .previouslyDenied:
      deniedPermission = .camera
    }
  }

  /// 전송 버튼의 동작은 상태에 따라 다릅니다. 녹음 중이면 멈추고 보내고, 보낼 글이 있으면 텍스트를 보내고, 아니면 녹음을 시작합니다.
  private func handleSendTapped() {
    if voiceRecorder.isRecording, let memo = voiceRecorder.stop() {
      Task { await viewModel.sendVoiceMemo(audioData: memo.data, duration: memo.duration, waveform: memo.waveform) }
    } else if viewModel.canSend {
      viewModel.sendMessage()
    } else { Task { await startVoiceRecording() } }
  }

  private func startVoiceRecording() async {
    switch await voiceRecorder.start() {
    case .started:
      // 녹음은 계속 진행하되, 음성 인식 권한이 없으면 텍스트 변환이 안 된다는 점을 안내한다.
      if await PermissionChecker.requestSpeechRecognitionAccess() == .previouslyDenied {
        deniedPermission = .speechRecognition
      }
    case .permissionDenied:
      deniedPermission = .microphone
    case .declinedInPrompt:
      break
    case .failed:
      toast = Toast(message: "녹음을 시작하지 못했습니다", style: .failure)
    }
  }

  private func deleteMessage(_ note: Note) -> Bool {
    viewModel.deleteMessage(id: note.id)
  }

  /// 다운로드 실패는 특정 버블에 계속 붙어있는 텍스트가 아니라 토스트로 한 번만 알려줍니다.
  private func handleFileDownloadStateChange(_ states: [Note.ID: ChatViewModel.FileDownloadState]) {
    for (id, state) in states {
      guard state == .failed else {
        toastedFailedFileDownloadIds.remove(id)
        continue
      }
      guard !toastedFailedFileDownloadIds.contains(id) else { continue }
      toastedFailedFileDownloadIds.insert(id)

      toast = Toast(
        message: "파일 다운로드 실패했습니다",
        style: .failure,
        action: Toast.Action(title: "다시 시도") {
          if let note = viewModel.messages.first(where: { $0.id == id }) {
            viewModel.retryFileDownload(for: note)
          }
        }
      )
    }
  }

  private func binding<Value>(
    _ keyPath: ReferenceWritableKeyPath<ChatViewModel, Value>
  ) -> Binding<Value> {
    Binding(
      get: { viewModel[keyPath: keyPath] },
      set: { viewModel[keyPath: keyPath] = $0 }
    )
  }

  private var persistenceErrorBinding: Binding<Bool> {
    Binding(
      get: { viewModel.persistenceError != nil },
      set: { isPresented in
        if !isPresented {
          viewModel.clearPersistenceError()
        }
      }
    )
  }
}

private struct ChatDateDivider: View {
  let title: String

  var body: some View {
    Text(title)
      .typeStyle(.caption1)
      .foregroundStyle(.gray400)
      .frame(maxWidth: .infinity)
      .padding(.vertical, 8)
  }
}

/// ChatView의 body가 길어져 타입 체크가 느려지지 않도록 시트와 알럿 관련 modifier를 따로 묶었습니다.
private struct ChatPresentedModifier<FullText: View, FilePreview: View, PhotoPreview: View, VoicePreview: View>: ViewModifier {
  let loadMessages: () async -> Void
  let persistenceError: Binding<Bool>
  let persistenceErrorMessage: String
  let clearPersistenceError: () -> Void
  let fullTextNote: Binding<Note?>
  let filePreviewNoteID: Binding<Note.ID?>
  let voicePreviewNoteID: Binding<Note.ID?>
  let deletionAlert: Binding<DestructiveConfirmationAlert?>
  let deniedPermission: Binding<PermissionKind?>
  let photoPreviewNoteID: Binding<Note.ID?>
  let isShowingVoiceMemoPicker: Binding<Bool>
  let onPickVoiceMemo: (URL) -> Void
  let fullTextView: (Note) -> FullText
  let filePreviewView: (Note.ID) -> FilePreview
  let photoPreviewView: (Note.ID) -> PhotoPreview
  let voicePreviewView: (Note.ID) -> VoicePreview

  func body(content: Content) -> some View {
    content
      .task { await loadMessages() }
      .alert("오류", isPresented: persistenceError) {
        Button("확인", action: clearPersistenceError)
      } message: {
        Text(persistenceErrorMessage)
      }
      .sheet(item: fullTextNote) { note in
        fullTextView(note)
      }
      .navigationDestination(item: filePreviewNoteID) { noteID in
        filePreviewView(noteID)
      }
      .navigationDestination(item: voicePreviewNoteID) { noteID in
        voicePreviewView(noteID)
      }
      .destructiveConfirmationAlert(item: deletionAlert)
      .permissionDeniedAlert(deniedPermission)
      .photoPreviewCover(noteID: photoPreviewNoteID) { noteID in
        photoPreviewView(noteID)
      }
      .sheet(isPresented: isShowingVoiceMemoPicker) {
        FileDocumentPicker(contentTypes: [.audio], onPick: onPickVoiceMemo)
      }
  }
}

#Preview {
  NavigationStack {
    ChatView(
      contact: Contact(
        name: "Sample User",
        role: "Product Designer",
        company: "@syno"
      ),
      repository: PreviewRepositories.note,
      imageAnalyzer: PreviewRepositories.noteImageAnalyzer,
      imageAnalysisRepository: PreviewRepositories.noteImageAnalysis,
      linkPreviewFetcher: PreviewRepositories.linkPreviewFetcher,
      linkPreviewRepository: PreviewRepositories.noteLinkPreview,
      labelTranslator: PreviewRepositories.labelTranslator,
      voiceTranscriber: PreviewRepositories.noteVoiceTranscriber,
      voiceTranscriptRepository: PreviewRepositories.noteVoiceTranscript
    )
  }
}
