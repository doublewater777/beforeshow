import Foundation
import SwiftUI

// MARK: - Show Draft Editor

enum ShowDraftEditorExitPolicy {
    static func requiresDiscardConfirmation(current: ShowDraft, initial: ShowDraft) -> Bool {
        current != initial
    }
}

struct ShowDraftEditorView: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let saveTitle: String
    /// 摘要卡右上角的状态胶囊文案（如「即将开场」「已延期」），nil 则不显示。
    var statusPillText: String? = nil
    /// 延期现场：摘要卡下方追加紫金横幅，说明这里编辑的是原定信息。
    var isPostponed: Bool = false
    let onSave: @MainActor (ShowDraft) async throws -> Void
    private let initialDraft: ShowDraft
    private let originalCoverURL: String

    @State private var draft: ShowDraft
    @State private var message: String?
    @State private var isSaving = false
    @State private var showsDiscardConfirmation = false
    @State private var coverLifecycle = ShowCoverLifecycle()
    @State private var didSave = false
    /// 编辑现场时无 import 流程,这个 binding 留空集合即可。
    @State private var userEditedFields: Set<ShowDraftField> = []
    @State private var artistSearch: any ArtistSearchServicing = AppleMusicArtistSearchService()

    init(
        title: String,
        draft: ShowDraft,
        saveTitle: String,
        statusPillText: String? = nil,
        isPostponed: Bool = false,
        onSave: @escaping @MainActor (ShowDraft) async throws -> Void
    ) {
        self.title = title
        _draft = State(initialValue: draft)
        self.saveTitle = saveTitle
        self.statusPillText = statusPillText
        self.isPostponed = isPostponed
        self.onSave = onSave
        initialDraft = draft
        originalCoverURL = draft.coverImageURL
    }

    private var hasUnsavedChanges: Bool {
        ShowDraftEditorExitPolicy.requiresDiscardConfirmation(current: draft, initial: initialDraft)
    }

    private var isEndTimeRangeValid: Bool {
        draft.startTime == nil || draft.hasValidEndTime()
    }

    var body: some View {
        NavigationStack {
        ZStack {
            CurrentShowStageBackground()
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: BSSpacing.md) {
                        editorSummaryCard
                        if isPostponed {
                            postponedBanner
                        }

                        ShowDraftFormFields(
                            draft: $draft,
                            onCoverImported: { coverLifecycle.register(previous: $0, new: $1) },
                            artistSearch: artistSearch,
                            userEditedFields: $userEditedFields
                        )
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)

                saveBar
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(hasUnsavedChanges || isSaving)
        .onChange(of: draft) { _, _ in
            message = nil
        }
        .alert("放弃修改？", isPresented: $showsDiscardConfirmation) {
            Button("继续编辑", role: .cancel) {}
            Button("放弃修改", role: .destructive) {
                coverLifecycle.cancel()
                dismiss()
            }
        } message: {
            Text("尚未保存的现场信息会丢失。")
        }
        .onDisappear {
            guard !didSave else { return }
            coverLifecycle.cancel()
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            BSChromeToolbarCloseButton(accessibilityLabel: "取消编辑") { requestDismiss() }
        }
        }
    }

    private func requestDismiss() {
        dismissKeyboard()
        if hasUnsavedChanges {
            showsDiscardConfirmation = true
        } else {
            coverLifecycle.cancel()
            dismiss()
        }
    }

    // MARK: - 摘要卡：滚动时始终知道在编辑哪一场

    private var editorSummaryCard: some View {
        HStack(spacing: 14) {
            ShowCoverImageView(
                urlString: draft.coverImageURL,
                aspectRatio: 3.0 / 4.0,
                contentMode: .fill,
                cornerRadius: 10
            )
            .frame(width: 45, height: 60)

            VStack(alignment: .leading, spacing: 4) {
                Text(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名现场" : draft.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(BSColor.textPrimary)
                    .lineLimit(2)

                Text(summaryDateText)
                    .font(.system(size: 12))
                    .foregroundStyle(BSColor.textTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if let statusPillText {
                editorStatusPill(text: statusPillText)
            }
        }
        .padding(14)
        .background(BSColor.Stage.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(BSColor.Stage.border, lineWidth: 1)
        )
    }

    private var summaryDateText: String {
        let calendar = draft.timingCalendar()
        var dateStyle = Date.FormatStyle.dateTime.month(.defaultDigits).day()
        dateStyle.timeZone = calendar.timeZone
        var text = (isPostponed ? BSLocalization.text("原定 ") : "") + draft.date.formatted(dateStyle)
        if let startTime = draft.startTime {
            text += " " + BSDateFormat.clock(startTime, timeZone: calendar.timeZone)
        }
        let venue = draft.venueName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !venue.isEmpty {
            text += " · \(venue)"
        }
        return text
    }

    private func editorStatusPill(text: String) -> some View {
        let tint = isPostponed
            ? Color(red: 0.84, green: 0.76, blue: 1.0)
            : BSColor.Stage.accent
        return HStack(spacing: 5) {
            Circle()
                .fill(tint)
                .frame(width: 5, height: 5)
            Text(text)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.10))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(tint.opacity(0.32), lineWidth: 1)
        )
    }

    // MARK: - 延期横幅

    private var postponedBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(BSColor.Accent.violet)

            Text("这场已延期。这里编辑的是原定信息。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color(red: 0.80, green: 0.74, blue: 0.92))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(
            LinearGradient(
                colors: [
                    BSColor.Accent.violet.opacity(0.12),
                    BSColor.Stage.accent.opacity(0.07)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(BSColor.Accent.violet.opacity(0.28), lineWidth: 1)
        )
    }

    // MARK: - 吸底保存栏

    private var saveBar: some View {
        VStack(spacing: 10) {
            saveBarStatus
                .font(.system(size: 12))
                .frame(maxWidth: .infinity)

            Button {
                Task { @MainActor in
                    await save()
                }
            } label: {
                HStack(spacing: BSSpacing.sm) {
                    if isSaving {
                        ProgressView()
                            .tint(BSColor.Stage.background)
                    }
                    Text(isSaving ? "正在保存" : saveTitle)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(EditShowSaveButtonStyle())
            .disabled(!draft.isReadyToSave || isSaving)
            .accessibilityLabel(isSaving ? "正在保存" : saveTitle)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(.bar)
    }

    @ViewBuilder
    private var saveBarStatus: some View {
        if let message {
            Text(message)
                .foregroundStyle(BSColor.Accent.danger)
        } else if !isEndTimeRangeValid {
            Text("结束时间需晚于开始时间，请修正后保存")
                .foregroundStyle(BSColor.Stage.muted)
        } else if hasUnsavedChanges {
            HStack(spacing: 7) {
                Circle()
                    .fill(BSColor.Stage.accent)
                    .frame(width: 6, height: 6)
                    .shadow(color: BSColor.Stage.accent.opacity(0.7), radius: 4)
                Text("有未保存的修改")
                    .foregroundStyle(BSColor.Stage.muted)
            }
        } else {
            Text("所有修改已保存")
                .foregroundStyle(BSColor.Stage.dim)
        }
    }

    @MainActor
    private func save() async {
        guard !isSaving else { return }
        guard draft.hasValidEndTime() else {
            message = BSLocalization.text("结束时间需晚于开始时间，请修正后保存")
            return
        }

        isSaving = true
        message = nil
        dismissKeyboard()

        do {
            try await onSave(draft)
            coverLifecycle.finalize(keeping: draft.coverImageURL, additionalDiscards: [originalCoverURL])
            didSave = true
            dismiss()
        } catch {
            message = BSLocalization.text("没有保存成功，请重试。你的修改仍保留在这里。")
            isSaving = false
        }
    }

}
