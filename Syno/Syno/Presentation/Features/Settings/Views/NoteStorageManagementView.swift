//
//  NoteStorageManagementView.swift
//  Syno
//
//  Created by Codex on 7/28/26.
//

import SwiftUI

/// iCloud 동기화 설정과, 노트 미디어(사진·음성·파일 원본)의 전체 및 연락처별 삭제를 관리하는 시트입니다.
/// 미디어를 지워도 노트 글과 음성 전사는 남습니다 (#176, #180).
struct NoteStorageManagementView: View {
  @Environment(\.dismiss) private var dismiss

  let accountResetService: AccountResetService

  @State private var cloudSyncViewModel: CloudSyncSettingsViewModel

  @State private var totalUsage = "-"
  /// 연락처에 연결되지 않은 노트의 미디어까지 포함한 전체 미디어 용량입니다.
  /// 조회에 실패하면 0이 아니라 nil로 두어, 실제로 비어 있는 상태와 구분합니다.
  @State private var totalBytes: Int64?
  @State private var mediaUsages: [(contact: Contact, bytes: Int64)] = []
  @State private var confirmationAlert: DestructiveConfirmationAlert?
  @State private var toast: Toast?
  @State private var isDeleting = false

  init(accountResetService: AccountResetService, cloudSyncService: CloudSyncService) {
    self.accountResetService = accountResetService
    _cloudSyncViewModel = State(initialValue: CloudSyncSettingsViewModel(service: cloudSyncService))
  }

  var body: some View {
    VStack(spacing: 0) {
      AddContactSheetHeader(
        title: "노트 저장공간 관리",
        onCancel: { dismiss() },
        onApply: { dismiss() }
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          cloudSyncSection
          allMediaSection
          contactMediaSection
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 32)
      }
    }
    .padding(.top, 16)
    .background(Color.gray50)
    .task { refreshUsage() }
    .task { await cloudSyncViewModel.refresh() }
    .destructiveConfirmationAlert(item: $confirmationAlert)
    .toast(item: $toast)
    .overlay {
      if isDeleting {
        DeletionLoadingOverlay()
      }
    }
  }

  private var cloudSyncSection: some View {
    settingsCard(title: nil) {
      Toggle(isOn: Binding(
        get: { cloudSyncViewModel.isToggleOn },
        set: { cloudSyncViewModel.setSyncEnabled($0) }
      )) {
        Text("iCloud 자동 동기화")
          .typeStyle(.calloutEmphasized)
          .foregroundStyle(.gray800)
      }
      .tint(.violet500)
      .disabled(!cloudSyncViewModel.canToggle)

      Text(cloudSyncViewModel.descriptionText)
        .typeStyle(.caption1)
        .foregroundStyle(.gray500)
        .fixedSize(horizontal: false, vertical: true)

      if let accountMessage = cloudSyncViewModel.accountMessage {
        Text(accountMessage)
          .typeStyle(.caption1)
          .foregroundStyle(.errorRed)
          .fixedSize(horizontal: false, vertical: true)
      }

      if let restartMessage = cloudSyncViewModel.restartMessage {
        Text(restartMessage)
          .typeStyle(.caption1)
          .foregroundStyle(.violet500)
      }

      Divider()
        .padding(.vertical, 8)

      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text("마지막 동기화")
            .typeStyle(.callout)
            .foregroundStyle(.gray950)
          Text(cloudSyncViewModel.lastSyncText)
            .typeStyle(.caption1)
            .foregroundStyle(.gray500)
        }

        Spacer()

        Button {
          Task { await cloudSyncViewModel.refresh() }
        } label: {
          Image(systemName: "arrow.clockwise")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.gray600)
            .frame(width: 36, height: 36)
            .background(.gray100)
            .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(cloudSyncViewModel.isRefreshing)
        .accessibilityLabel("동기화 상태 새로고침")
      }
    }
  }

  private var allMediaSection: some View {
    settingsCard(title: "미디어 데이터 삭제") {
      Text("미디어 데이터는 글을 제외한 사진, 동영상, 음성, 파일을 의미합니다. iCloud에 백업되지 않은 데이터는 복구할 수 없습니다.")
        .typeStyle(.caption1)
        .foregroundStyle(.gray500)
        .fixedSize(horizontal: false, vertical: true)

      Button {
        requestConfirmation(for: .allMedia)
      } label: {
        Text("전체 미디어 데이터 삭제 (\(totalUsage))")
          .typeStyle(.calloutEmphasized)
          .foregroundStyle(.gray600)
          .frame(maxWidth: .infinity, minHeight: 45)
          .background(.gray100)
          .clipShape(RoundedRectangle(cornerRadius: 999, style: .continuous))
      }
      .buttonStyle(.plain)
      // 지울 미디어 데이터가 없는 것이 확실할 때만 누를 수 없게 한다. 전체 삭제는 연락처가 없는 노트도
      // 지우므로 연락처별 목록이 아니라 전체 용량으로 판단하고, 조회에 실패한 경우(nil)는 막지 않는다.
      .disabled(totalBytes == 0)
      .opacity(totalBytes == 0 ? 0.4 : 1)
      .padding(.top, 12)
    }
  }

  @ViewBuilder
  private var contactMediaSection: some View {
    settingsCard(title: "연락처 데이터 삭제") {
      if mediaUsages.isEmpty {
        Text("삭제할 연락처별 미디어 데이터가 없습니다.")
          .typeStyle(.caption1)
          .foregroundStyle(.gray500)
      } else {
        ForEach(mediaUsages.indices, id: \.self) { index in
          let usage = mediaUsages[index]

          Button {
            requestConfirmation(for: .contact(usage.contact, usage.bytes))
          } label: {
            HStack(spacing: 12) {
              Image(.logo)
                .profileImage(data: usage.contact.profileImageData, size: 44)

              Text(usage.contact.name)
                .typeStyle(.callout)
                .foregroundStyle(.gray950)
                .lineLimit(1)

              Spacer()

              Text(accountResetService.formattedStorageUsage(for: usage.bytes))
                .typeStyle(.subheadline)
                .foregroundStyle(.gray500)
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
    }
  }

  private func settingsCard<Content: View>(
    title: String?,
    @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      if let title {
        Text(title)
          .typeStyle(.calloutEmphasized)
          .foregroundStyle(.gray800)
      }

      content()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(20)
    .background(.white)
    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
  }

  private func requestConfirmation(for action: MediaDeletionAction) {
    confirmationAlert = DestructiveConfirmationAlert(
      title: action.title,
      message: action.message,
      acknowledgementText: nil,
      confirmTitle: "삭제"
    ) {
      perform(action)
    }
  }

  private func perform(_ action: MediaDeletionAction) {
    isDeleting = true

    Task { @MainActor in
      defer { isDeleting = false }

      do {
        try await Task.sleep(for: .milliseconds(1200))

        switch action {
        case .allMedia:
          try accountResetService.deleteAllNoteMedia()
          toast = Toast(message: "전체 미디어 데이터가 삭제되었습니다", style: .success)
        case let .contact(contact, _):
          try accountResetService.deleteNoteMedia(forContactId: contact.id)
          toast = Toast(message: "해당 연락처의 미디어 데이터가 삭제되었습니다", style: .success)
        }
        refreshUsage()
      } catch {
        toast = Toast(message: "미디어 데이터를 삭제하지 못했습니다. 다시 시도해주세요.", style: .failure)
      }
    }
  }

  private func refreshUsage() {
    do {
      let bytes = try accountResetService.noteStorageUsage()
      totalBytes = bytes
      totalUsage = accountResetService.formattedStorageUsage(for: bytes)
    } catch {
      totalBytes = nil
      totalUsage = "-"
      toast = Toast(message: "저장공간을 확인하지 못했습니다. 다시 시도해주세요.", style: .failure)
    }
    mediaUsages = (try? accountResetService.mediaUsageByContact()) ?? []
  }
}

private enum MediaDeletionAction {
  case allMedia
  case contact(Contact, Int64)

  var title: String {
    switch self {
    case .allMedia:
      "전체 미디어 데이터를\n삭제하겠습니까?"
    case .contact:
      "해당 연락처의 미디어 데이터를\n모두 삭제하겠습니까?"
    }
  }

  var message: String {
    switch self {
    case .allMedia:
      "모든 노트의 미디어 데이터를 삭제합니다. iCloud에 백업되지 않는 데이터는 복원 할 수 없습니다."
    case .contact:
      "글 메모를 제외한 모든 미디어 데이터 (사진, 동영상, 음성, 파일)이 삭제됩니다. 이 작업은 되돌릴 수 없습니다."
    }
  }
}

#Preview {
  NoteStorageManagementView(
    accountResetService: PreviewRepositories.accountReset,
    cloudSyncService: PreviewRepositories.cloudSync
  )
}
