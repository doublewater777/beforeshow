import PhotosUI
import SwiftUI
import UIKit

// MARK: - Unified Add Show Entry (Search / Link / Screenshot / Manual / Catalog)

/// 粘贴进来的是受支持平台的完整链接时直接开始解析；逐字输入不会触发。
enum AddShowLinkPasteDetection {
    static func shouldAutoParse(previous: String, current: String) -> Bool {
        previous.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && AddShowPasteboardLinkSuggestion.resolve(from: current) != nil
    }
}

/// 从购票平台回来时，剪贴板换过内容且还没填链接，就去读一次（系统会询问是否允许粘贴）。
enum AddShowLinkReturnPaste {
    static func shouldRequest(seenChangeCount: Int, changeCount: Int, hasPasteable: Bool, linkText: String, isParsing: Bool) -> Bool {
        changeCount != seenChangeCount
            && hasPasteable
            && linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isParsing
    }
}

/// 区分统一输入框里的内容是「购票/分享链接」还是「演出库搜索词」。
enum AddShowInputClassifier {
    static func looksLikeLink(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if AddShowPasteboardLinkSuggestion.resolve(from: trimmed) != nil {
            return true
        }
        let lower = trimmed.lowercased()
        if lower.contains("http://") || lower.contains("https://") || lower.contains("beforeshow://") {
            return true
        }
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let matches = detector?.matches(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) ?? []
        return matches.contains { match in
            guard let url = match.url, let host = url.host() else { return false }
            return host.contains(".")
        }
    }
}

struct AddShowUnifiedEntryView: View {
    @Binding var linkText: String
    @Binding var selectedScreenshotItem: PhotosPickerItem?
    @Bindable var catalog: AddShowCatalogController
    let isParsingLink: Bool
    let isImportingDraft: Bool
    let failure: AddShowLinkFailurePresentation?
    let onParse: () -> Void
    let onRetry: () -> Void
    let onManual: () -> Void
    let onPickDraft: (ShowDraft) -> Void

    @State private var showsEmptyClipboardHint = false
    @State private var showsGuide = false
    @State private var seenPasteboardChange = UIPasteboard.general.changeCount

    private var detectedLinkSource: String? {
        AddShowPasteboardLinkSuggestion.resolve(from: linkText)?.platform
    }

    private var hasText: Bool {
        !linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isLinkMode: Bool {
        isParsingLink || failure != nil || AddShowInputClassifier.looksLikeLink(linkText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.md) {
            unifiedInputBar

            if isLinkMode {
                linkActionPanel
            } else {
                quickActionsRow

                if showsEmptyClipboardHint {
                    emptyClipboardRow
                }

                AddShowCatalogSectionView(
                    catalog: catalog,
                    searchQuery: linkText,
                    isDisabled: isImportingDraft,
                    onSelectDraft: onPickDraft,
                    onManual: onManual,
                    onOpenGuide: openGuide
                )
            }
        }
        .sheet(isPresented: $showsGuide, onDismiss: pasteLinkCopiedElsewhere) {
            AddShowLinkGuideView()
        }
        // 在 sheet 里 scenePhase 不可靠，回到前台以应用通知为准。
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            guard !showsGuide else { return }
            pasteLinkCopiedElsewhere()
        }
    }

    private var unifiedInputBar: some View {
        HStack(spacing: BSSpacing.sm) {
            Image(systemName: isLinkMode ? "link" : "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(detectedLinkSource != nil ? BSColor.Stage.accent : BSColor.Stage.muted)

            TextField(
                BSLocalization.text("搜演出、艺人、城市，或粘贴链接"),
                text: $linkText
            )
            .font(BSFont.body)
            .foregroundStyle(BSColor.Stage.foreground)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(isLinkMode ? .go : .search)
            .disabled(isParsingLink)
            .onSubmit {
                if AddShowInputClassifier.looksLikeLink(linkText) {
                    onParse()
                }
            }
            .accessibilityIdentifier("addShow.unifiedSearchOrLink")

            if hasText && !isParsingLink {
                Button {
                    linkText = ""
                    showsEmptyClipboardHint = false
                    onRetry()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(BSColor.Stage.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(BSLocalization.text("清除"))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: BSRadius.md))
        .overlay(
            RoundedRectangle(cornerRadius: BSRadius.md)
                .strokeBorder(BSColor.Stage.border, lineWidth: 1)
        )
        .opacity(isParsingLink ? 0.65 : 1)
    }

    @ViewBuilder
    private var linkActionPanel: some View {
        VStack(alignment: .leading, spacing: BSSpacing.compact) {
            if let detectedLinkSource {
                Label(
                    BSLocalization.format("已识别来源：%@", detectedLinkSource),
                    systemImage: "checkmark"
                )
                .font(BSFont.caption)
                .foregroundStyle(BSColor.Stage.muted)
            }

            if hasText {
                Button(action: onParse) {
                    HStack(spacing: BSSpacing.sm) {
                        if isParsingLink {
                            ProgressView()
                                .tint(BSColor.Stage.background)
                        }
                        Text(isParsingLink ? BSLocalization.text("正在识别…") : BSLocalization.text("识别链接"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(EditShowSaveButtonStyle())
                .disabled(isParsingLink)
            }

            if let failure, !isParsingLink {
                AddShowLinkFailureCard(
                    failure: failure,
                    onRetry: {
                        linkText = ""
                        onRetry()
                    },
                    onManual: onManual
                )
            }
        }
    }

    private var quickActionsRow: some View {
        HStack(spacing: BSSpacing.xs) {
            Button(action: pasteFromClipboard) {
                AddShowQuickActionLabel(title: BSLocalization.text("粘贴链接"), systemImage: "doc.on.clipboard")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addShow.pasteLink")

            PhotosPicker(selection: $selectedScreenshotItem, matching: .images) {
                AddShowQuickActionLabel(title: BSLocalization.text("截图识别"), systemImage: "photo")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addShow.screenshot")

            Button(action: onManual) {
                AddShowQuickActionLabel(title: BSLocalization.text("手动填写"), systemImage: "square.and.pencil")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addShow.manual")

            if !ListenerMarket.isMainland {
                AddShowCalendarImportChip(onPick: onPickDraft)
            }
        }
        .disabled(isImportingDraft)
    }

    private var emptyClipboardRow: some View {
        HStack(spacing: BSSpacing.sm) {
            Text(BSLocalization.text("剪贴板里还没有链接"))
                .font(BSFont.caption)
                .foregroundStyle(BSColor.Stage.muted)
            Spacer(minLength: 4)
            Button(action: openGuide) {
                HStack(spacing: 4) {
                    Text(BSLocalization.text("去购票平台找"))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .font(BSFont.caption.weight(.semibold))
                .foregroundStyle(BSColor.Stage.foreground)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: BSRadius.sm))
    }

    private func openGuide() {
        dismissKeyboard()
        showsGuide = true
    }

    private func pasteLinkCopiedElsewhere() {
        let pasteboard = UIPasteboard.general
        guard AddShowLinkReturnPaste.shouldRequest(
            seenChangeCount: seenPasteboardChange,
            changeCount: pasteboard.changeCount,
            hasPasteable: pasteboard.hasStrings || pasteboard.hasURLs,
            linkText: linkText,
            isParsing: isParsingLink
        ) else { return }
        seenPasteboardChange = pasteboard.changeCount
        guard let copied = AddShowPasteboardLinkSuggestion.resolve(
            from: pasteboard.string ?? pasteboard.url?.absoluteString
        ) else { return }
        showsEmptyClipboardHint = false
        linkText = copied.link
    }

    private func pasteFromClipboard() {
        let raw = UIPasteboard.general.string ?? UIPasteboard.general.url?.absoluteString
        guard let pasted = AddShowPasteboardLinkSuggestion.pasteableLink(from: raw),
              AddShowInputClassifier.looksLikeLink(pasted) else {
            showsEmptyClipboardHint = true
            return
        }
        showsEmptyClipboardHint = false
        let wasNonEmpty = !linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        linkText = pasted
        if wasNonEmpty && AddShowPasteboardLinkSuggestion.resolve(from: pasted) != nil {
            onParse()
        }
    }
}

private struct AddShowQuickActionLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .semibold))
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(BSColor.Stage.foreground)
        .frame(maxWidth: .infinity)
        .frame(height: 38)
        .padding(.horizontal, 8)
        .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: BSRadius.md))
        .overlay(
            RoundedRectangle(cornerRadius: BSRadius.md)
                .strokeBorder(BSColor.Stage.border, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: BSRadius.md))
    }
}
