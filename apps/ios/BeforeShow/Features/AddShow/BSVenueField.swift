import SwiftUI

/// 场馆选择：一个输入框填场馆名（name），选到场地后把地址（address）作为只读说明展示在下方，
/// 形态类似地图 pin 的 name + address。地址由自动补全填写，不单独输入。
struct BSVenueField: View {
    @Binding var venueName: String
    @Binding var venueAddress: String
    var city: String = ""
    var isRecognized = false
    var provider: any AddressSuggestionProviding = MapKitAddressSuggestionProvider()

    @State private var suggestions: [AddressSuggestion] = []
    @State private var isSearching = false
    @State private var searchMessage: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var searchRevision = 0
    @State private var appliedVenueName: String?
    @FocusState private var isFocused: Bool

    private var trimmedCity: String {
        city.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedAddress: String {
        venueAddress.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(BSLocalization.text("场馆"))
                .font(BSFont.caption)
                .foregroundStyle(BSColor.textTertiary)

            TextField(BSLocalization.text("上海体育场"), text: $venueName, axis: .vertical)
                .lineLimit(1...3)
                .textInputAutocapitalization(.never)
                .bsInputField()
                .focused($isFocused)
                .accessibilityLabel(BSLocalization.text("场馆"))
                .overlay {
                    if isRecognized {
                        RoundedRectangle(cornerRadius: BSRadius.md)
                            .stroke(BSColor.Accent.prepare.opacity(0.30), lineWidth: 1)
                    }
                }
                .onChange(of: venueName) { _, newValue in
                    let isApplyingSuggestion = appliedVenueName == newValue
                    appliedVenueName = nil
                    if !isApplyingSuggestion {
                        venueAddress = ""
                    }
                    scheduleSearch(for: newValue)
                }
                .onChange(of: city) { _, _ in
                    venueAddress = ""
                    scheduleSearch(for: venueName)
                }
                .onChange(of: isFocused) { _, focused in
                    if !focused { searchTask?.cancel() }
                }

            if !trimmedAddress.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 11, weight: .semibold))
                    Text(venueAddress)
                        .lineLimit(2)
                }
                .font(.system(size: 12))
                .foregroundStyle(BSColor.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            }

            if isSearching {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(BSLocalization.text("正在用地图查找地址…"))
                        .font(BSFont.caption)
                        .foregroundStyle(BSColor.textTertiary)
                }
            } else if let searchMessage {
                Text(searchMessage)
                    .font(BSFont.caption)
                    .foregroundStyle(BSColor.textTertiary)
            }

            if !suggestions.isEmpty {
                VStack(spacing: 0) {
                    ForEach(suggestions) { suggestion in
                        Button {
                            applySuggestion(suggestion)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(suggestion.name)
                                    .font(BSFont.body)
                                    .foregroundStyle(BSColor.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if !suggestion.subtitle.isEmpty {
                                    Text(suggestion.subtitle)
                                        .font(BSFont.caption)
                                        .foregroundStyle(BSColor.textTertiary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(.horizontal, BSSpacing.sm)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)

                        if suggestion.id != suggestions.last?.id {
                            Divider()
                                .overlay(BSColor.border)
                        }
                    }
                }
                .background(Color.white.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius: BSRadius.md))
                .overlay(
                    RoundedRectangle(cornerRadius: BSRadius.md)
                        .stroke(BSColor.borderProminent, lineWidth: 1)
                )
            }
        }
    }

    private func scheduleSearch(for query: String) {
        searchTask?.cancel()
        searchRevision += 1
        let revision = searchRevision
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        suggestions = []
        searchMessage = nil
        guard trimmed.count >= 2 else {
            isSearching = false
            return
        }

        let city = trimmedCity.isEmpty ? nil : trimmedCity
        isSearching = true
        searchTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(320))
            } catch {
                if revision == searchRevision {
                    isSearching = false
                }
                return
            }
            guard !Task.isCancelled else {
                if revision == searchRevision {
                    isSearching = false
                }
                return
            }
            await performSearch(query: trimmed, city: city, revision: revision)
        }
    }

    @MainActor
    private func performSearch(query: String, city: String?, revision: Int) async {
        defer {
            if revision == searchRevision {
                isSearching = false
            }
        }

        do {
            let results = try await provider.suggestions(for: query, city: city)
            guard VenueAddressSearchPolicy.shouldApplyResults(
                revision: revision,
                currentRevision: searchRevision,
                taskIsCancelled: Task.isCancelled
            ) else { return }
            suggestions = results
            searchMessage = suggestions.isEmpty ? BSLocalization.text("没找到匹配地址。") : nil
        } catch {
            guard VenueAddressSearchPolicy.shouldApplyResults(
                revision: revision,
                currentRevision: searchRevision,
                taskIsCancelled: Task.isCancelled
            ) else { return }
            suggestions = []
            searchMessage = BSLocalization.text("暂时没查到地址，请稍后再试。")
        }
    }

    private func applySuggestion(_ suggestion: AddressSuggestion) {
        appliedVenueName = suggestion.name
        venueName = suggestion.name
        venueAddress = suggestion.fillText
        suggestions = []
        searchMessage = nil
        isFocused = false
    }
}
