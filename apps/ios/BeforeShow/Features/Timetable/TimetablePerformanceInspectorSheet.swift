import SwiftData
import SwiftUI

/// Compact inspector sheet for inspecting, listening to,
/// switching stage, adjusting time, or deleting a single performance.
/// Changes are staged in local draft state and only committed to the stage
/// when the user confirms via the trailing done control.
struct TimetablePerformanceInspectorSheet: View {
    let performance: TimetablePerformance
    let day: TimetableDay
    let avatarURL: URL?
    let linker: TimetableArtistLinker
    let timeZone: TimeZone
    let onDelete: () -> Void
    var onPerformanceChanged: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var draftArtistName: String
    @State private var draftAppleMusicArtistID: String?
    @State private var draftArtistAvatarURL: String?
    @State private var draftStageID: UUID?
    @State private var draftStartsAt: Date
    @State private var draftEndsAt: Date

    @State private var artistCandidates: [RecognizedArtist] = []
    @State private var isSearchingLoading = false
    @State private var searchFailure: ArtistSearchFailureMessage?
    @State private var searchAttempt = 0
    @State private var isRelinking = false
    @State private var isEditing = false
    @State private var isConfirmingDelete = false
    @State private var saveErrorMessage: String? = nil
    @FocusState private var isNameFocused: Bool

    init(
        performance: TimetablePerformance,
        day: TimetableDay,
        avatarURL: URL?,
        linker: TimetableArtistLinker,
        timeZone: TimeZone,
        onPerformanceChanged: (() -> Void)? = nil,
        onDelete: @escaping () -> Void
    ) {
        self.performance = performance
        self.day = day
        self.avatarURL = avatarURL
        self.linker = linker
        self.timeZone = timeZone
        self.onPerformanceChanged = onPerformanceChanged
        self.onDelete = onDelete
        _draftArtistName = State(initialValue: performance.artistName)
        _draftAppleMusicArtistID = State(initialValue: performance.appleMusicArtistID)
        _draftArtistAvatarURL = State(initialValue: performance.artistAvatarURL)
        _draftStageID = State(initialValue: performance.stage?.id)
        _draftStartsAt = State(initialValue: performance.startsAt)
        _draftEndsAt = State(initialValue: performance.endsAt)
    }

    private var durationMinutes: Int {
        let currentStart = isEditing ? draftStartsAt : performance.startsAt
        let currentEnd = isEditing ? draftEndsAt : performance.endsAt
        let seconds = currentEnd.timeIntervalSince(currentStart)
        return max(0, Int((seconds / 60).rounded()))
    }

    private var activeTrackTitle: String? {
        TimetablePreviewPlayer.shared.currentTrackTitle(for: performance.id)
    }

    private var currentAvatarURL: URL? {
        if draftAppleMusicArtistID != performance.appleMusicArtistID, let draftArtistAvatarURL, let url = URL(string: draftArtistAvatarURL) {
            return url
        }
        if ArtistNameMatching.normalized(draftArtistName) == ArtistNameMatching.normalized(performance.artistName) {
            return avatarURL
        }
        return nil
    }

    private var artistName: Binding<String> {
        Binding(
            get: { draftArtistName },
            set: { name in
                if ArtistNameMatching.normalized(name) != ArtistNameMatching.normalized(draftArtistName) {
                    draftAppleMusicArtistID = nil
                    draftArtistAvatarURL = nil
                }
                draftArtistName = name
            }
        )
    }

    private var needsArtistSearch: Bool {
        draftAppleMusicArtistID == nil
            && !draftArtistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && draftArtistName != BSLocalization.text("新演出")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if isEditing {
                    editingContent
                } else {
                    inspectionContent
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .overlay(alignment: .top) {
                TimetableErrorBanner(message: $saveErrorMessage)
            }
            .task(id: "\(isEditing)|\(draftArtistName)|\(draftAppleMusicArtistID ?? "")|\(searchAttempt)") {
                guard isEditing else { return }
                await searchArtists()
            }
            .onChange(of: "\(draftArtistName)|\(draftAppleMusicArtistID ?? "")") { _, _ in
                if TimetablePreviewPlayer.shared.activePerformanceID == performance.id {
                    TimetablePreviewPlayer.shared.stop()
                }
            }
            .navigationTitle(isEditing ? BSLocalization.text("编辑演出") : BSLocalization.text("演出详情"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .bsClearNavigationContainer()
            .toolbar {
                if isEditing {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(BSLocalization.text("取消"), systemImage: "arrow.uturn.backward") {
                            resetDraft()
                            withAnimation(TimetableStyle.pressSpring) { isEditing = false }
                        }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(TimetableStyle.foreground)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        let isNameEmpty = draftArtistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        Button(action: commitAndReturn) {
                            Image(systemName: "checkmark")
                        }
                            .accessibilityLabel(BSLocalization.text("保存"))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(TimetableStyle.foreground)
                            .disabled(isNameEmpty)
                            .opacity(isNameEmpty ? 0.35 : 1)
                    }
                } else {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(BSLocalization.text("完成"), systemImage: "checkmark") { dismiss() }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(TimetableStyle.foreground)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(BSLocalization.text("编辑"), systemImage: "pencil") {
                            withAnimation(TimetableStyle.pressSpring) { isEditing = true }
                        }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(TimetableStyle.foreground)
                    }
                }
            }
            .alert(
                BSLocalization.text("删除此演出"),
                isPresented: $isConfirmingDelete
            ) {
                Button(BSLocalization.text("删除"), role: .destructive) {
                    onDelete()
                    dismiss()
                }
                Button(BSLocalization.text("取消"), role: .cancel) {}
            } message: {
                Text(BSLocalization.text("确定要从时刻表中移除这场演出吗？"))
            }
        }
    }

    // MARK: - Inspection Content (Read-only Details)

    private var inspectionContent: some View {
        VStack(spacing: 16) {
            // 1. Artist & Audio Preview Card
            HStack(spacing: 14) {
                TimetableInspectorArtistHeader(
                    performance: performance,
                    avatarURL: currentAvatarURL,
                    activeTrackTitle: activeTrackTitle
                )

                Spacer()

                previewPlayButton
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(TimetableStyle.card)
            )

            // 2. Schedule & Stage Card
            VStack(spacing: 12) {
                // Stage row
                HStack {
                    Label {
                        Text(BSLocalization.text("所属舞台"))
                            .foregroundStyle(TimetableStyle.muted)
                    } icon: {
                        Image(systemName: "music.mic")
                            .foregroundStyle(TimetableStyle.muted)
                    }
                    .font(.system(size: 14))

                    Spacer()

                    if let stage = performance.stage {
                        HStack(spacing: 6) {
                            TimetableStageLight.marker(stage.sortOrder)
                                .fill(TimetableStageLight.color(stage.sortOrder))
                                .frame(width: 8, height: 8)
                            Text(stage.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(TimetableStyle.foreground)
                        }
                    }
                }

                Divider().overlay(Color.white.opacity(0.06))

                // Time range row
                HStack {
                    Label {
                        Text(BSLocalization.text("演出时段"))
                            .foregroundStyle(TimetableStyle.muted)
                    } icon: {
                        Image(systemName: "clock")
                            .foregroundStyle(TimetableStyle.muted)
                    }
                    .font(.system(size: 14))

                    Spacer()

                    HStack(spacing: 8) {
                        Text(TimetableTimeFormat.range(performance.startsAt, performance.endsAt, timeZone: timeZone))
                            .font(TimetableStyle.mono(14, weight: .semibold))
                            .foregroundStyle(TimetableStyle.foreground)

                        Text(BSLocalization.format("%d 分钟", durationMinutes))
                            .font(TimetableStyle.mono(12))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                            .foregroundStyle(TimetableStyle.dim)
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(TimetableStyle.card)
            )

            // 3. Interested Action Button
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                withAnimation(TimetableStyle.pressSpring) {
                    performance.isInterested.toggle()
                    day.timetable?.show?.updatedAt = Date()
                    try? modelContext.save()
                    onPerformanceChanged?()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: performance.isInterested ? "heart.fill" : "heart")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(performance.isInterested ? TimetableStyle.mine : TimetableStyle.foreground)
                    Text(performance.isInterested ? BSLocalization.text("已设为想看") : BSLocalization.text("设为想看"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(performance.isInterested ? TimetableStyle.mine : TimetableStyle.foreground)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(performance.isInterested ? TimetableStyle.cardMine : TimetableStyle.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(performance.isInterested ? TimetableStyle.mine.opacity(0.5) : Color.white.opacity(0.08), lineWidth: 1)
                )
            }
            .buttonStyle(TimetablePressStyle())
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 28)
    }

    private var previewPlayButton: some View {
        TimetablePreviewPlayButton(
            performanceID: performance.id,
            artistName: isEditing ? draftArtistName : performance.artistName,
            artistID: isEditing ? draftAppleMusicArtistID : performance.appleMusicArtistID
        )
    }

    // MARK: - Editing Content (Editable Form)

    private var editingContent: some View {
        VStack(spacing: 16) {
            editHeader
            stageSection
            timeSection
            deleteButton
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 28)
    }

    // MARK: - Edit Header (Artist, Avatar & Direct Preview)

    private var editHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                TimetableArtistAvatar(name: draftArtistName, url: currentAvatarURL, size: 52)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        TextField(BSLocalization.text("艺人名称"), text: artistName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(TimetableStyle.foreground)
                            .focused($isNameFocused)
                            .submitLabel(.done)
                            .onSubmit {
                                isNameFocused = false
                            }

                        if !isNameFocused {
                            Image(systemName: "pencil")
                                .font(.system(size: 12))
                                .foregroundStyle(TimetableStyle.dim)
                        }
                    }

                    if let trackTitle = activeTrackTitle {
                        Label(BSLocalization.format("正在试听 · %@", trackTitle), systemImage: "music.note")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(TimetableStyle.mine)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else if let id = draftAppleMusicArtistID, !id.isEmpty {
                        Menu {
                            Button(role: .destructive) {
                                isRelinking = true
                                draftAppleMusicArtistID = nil
                                draftArtistAvatarURL = nil
                            } label: {
                                Label(BSLocalization.text("断开 Apple Music 关联"), systemImage: "link.badge.plus")
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.seal.fill")
                                Text(BSLocalization.text("已关联 Apple Music"))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                            .font(.system(size: 12))
                            .foregroundStyle(TimetableStyle.mine)
                        }
                    } else {
                        Text(BSLocalization.text("未关联音乐库"))
                            .font(.system(size: 12))
                            .foregroundStyle(TimetableStyle.dim)
                    }
                }

                Spacer()

                previewPlayButton
            }

            if TimetablePreviewPlayer.shared.failedPerformanceID == performance.id,
               let message = TimetablePreviewPlayer.shared.failureMessage {
                Text(BSLocalization.text(key: message))
                    .font(.system(size: 12))
                    .foregroundStyle(TimetableStyle.muted)
            }

            if needsArtistSearch {
                Divider()
                    .overlay(Color.white.opacity(0.08))

                ArtistSearchPicker(
                    options: artistCandidates,
                    isLoading: isSearchingLoading,
                    failure: searchFailure,
                    onRecovery: { searchAttempt += 1 },
                    onPick: connectArtist
                )
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(TimetableStyle.card)
        )
    }

    private func connectArtist(_ artist: RecognizedArtist) {
        draftArtistName = artist.canonicalName
        draftAppleMusicArtistID = artist.id
        draftArtistAvatarURL = artist.avatarURL?.absoluteString
        linker.rememberConnectedArtist(artist)
        isRelinking = false
        isNameFocused = false
    }

    private func searchArtists() async {
        artistCandidates = []
        searchFailure = nil
        isSearchingLoading = false
        guard needsArtistSearch else { return }
        let name = draftArtistName
        isSearchingLoading = true
        await TimetableArtistSearchHelper.search(
            query: name,
            linker: linker,
            shouldContinue: { draftArtistName == name && draftAppleMusicArtistID == nil },
            allowsAutoConnect: !isRelinking,
            onSavedCandidates: { artistCandidates = $0 },
            onResults: { artistCandidates = $0; isSearchingLoading = false },
            onAutoConnect: { match in
                draftArtistName = match.canonicalName
                draftAppleMusicArtistID = match.id
                draftArtistAvatarURL = match.avatarURL?.absoluteString
                linker.rememberConnectedArtist(match)
            },
            onFailure: { searchFailure = $0; isSearchingLoading = false }
        )
    }

    // MARK: - Stage Selector

    private var stageSection: some View {
        TimetableStagePickerSection(
            stages: day.orderedStages,
            selectedStageID: draftStageID,
            enclosedInCard: true
        ) { draftStageID = $0 }
    }

    // MARK: - Time Section

    private var timeSection: some View {
        let range = day.performanceEditingRange(timeZone: timeZone)
        return VStack(alignment: .leading, spacing: 8) {
            Text(BSLocalization.text("演出时段"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(TimetableStyle.muted)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                timePickerRow(title: BSLocalization.text("开始"), systemImage: "clock", selection: $draftStartsAt, in: range)
                Divider().padding(.leading, 16).overlay(Color.white.opacity(0.06))
                timePickerRow(title: BSLocalization.text("结束"), systemImage: "clock.badge.checkmark", selection: $draftEndsAt, in: range)
                Divider().padding(.leading, 16).overlay(Color.white.opacity(0.06))
                HStack {
                    Text(BSLocalization.text("总时长")).font(.system(size: 14)).foregroundStyle(TimetableStyle.muted)
                    Text(BSLocalization.format("%d 分钟", durationMinutes))
                        .font(TimetableStyle.mono(14, weight: .semibold)).foregroundStyle(TimetableStyle.mine)
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(TimetableStyle.card))
        }
    }

    private func timePickerRow(title: String, systemImage: String, selection: Binding<Date>, in range: ClosedRange<Date>) -> some View {
        HStack {
            Label(title, systemImage: systemImage).font(.system(size: 15)).foregroundStyle(TimetableStyle.foreground)
            Spacer()
            DatePicker("", selection: selection, in: range, displayedComponents: [.date, .hourAndMinute])
                .labelsHidden().datePickerStyle(.compact).environment(\.timeZone, timeZone)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    // MARK: - Confirmation & Committing

    private func commitAndReturn() {
        let trimmedName = draftArtistName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                saveErrorMessage = BSLocalization.text("请输入艺人名称")
            }
            return
        }

        guard draftStartsAt < draftEndsAt else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                saveErrorMessage = BSLocalization.text("保存失败，请检查演出时间")
            }
            return
        }

        do {
            var didChange = false

            if performance.artistName != trimmedName
                || performance.appleMusicArtistID != draftAppleMusicArtistID
                || performance.artistAvatarURL != draftArtistAvatarURL
                || performance.startsAt != draftStartsAt
                || performance.endsAt != draftEndsAt {
                try performance.updateDetails(
                    artistName: trimmedName,
                    startsAt: draftStartsAt,
                    endsAt: draftEndsAt,
                    appleMusicArtistID: draftAppleMusicArtistID,
                    artistAvatarURL: draftArtistAvatarURL
                )
                didChange = true
            }

            if let draftStageID,
               draftStageID != performance.stage?.id,
               let targetStage = day.stages.first(where: { $0.id == draftStageID }) {
                performance.moveTo(stage: targetStage)
                didChange = true
            }

            if didChange {
                day.timetable?.show?.updatedAt = Date()
                try modelContext.save()
                onPerformanceChanged?()
            }

            saveErrorMessage = nil
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(TimetableStyle.pressSpring) {
                isEditing = false
            }
        } catch {
            modelContext.rollback()
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                saveErrorMessage = BSLocalization.text("保存失败，请检查演出时间")
            }
        }
    }

    private func resetDraft() {
        draftArtistName = performance.artistName
        draftAppleMusicArtistID = performance.appleMusicArtistID
        draftArtistAvatarURL = performance.artistAvatarURL
        draftStageID = performance.stage?.id
        draftStartsAt = performance.startsAt
        draftEndsAt = performance.endsAt
        saveErrorMessage = nil
        isNameFocused = false
    }

    // MARK: - Delete

    private var deleteButton: some View {
        Button(role: .destructive) {
            isConfirmingDelete = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "trash")
                    .font(.system(size: 14, weight: .medium))
                Text(BSLocalization.text("删除此演出"))
                    .font(.system(size: 15, weight: .medium))
            }
            .foregroundStyle(TimetableStyle.now)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(TimetableStyle.card)
            )
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }
}
