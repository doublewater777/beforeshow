import SwiftUI

/// "From Calendar": picks a show the user already put in their calendar after buying tickets.
struct AddShowCalendarImportRow: View {
    let onPick: (ShowDraft) -> Void
    @State private var isPresented = false

    var body: some View {
        Button { isPresented = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                Text(BSLocalization.text("从日历导入"))
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(BSColor.Stage.foreground)
            .frame(minHeight: BSLayout.minTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $isPresented) {
            AddShowCalendarPicker { draft in
                isPresented = false
                onPick(draft)
            }
        }
    }
}

struct AddShowCalendarImportChip: View {
    let onPick: (ShowDraft) -> Void
    @State private var isPresented = false

    var body: some View {
        Button { isPresented = true } label: {
            Label(BSLocalization.text("日历"), systemImage: "calendar")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(BSColor.Stage.foreground)
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: BSRadius.md))
                .overlay(RoundedRectangle(cornerRadius: BSRadius.md).strokeBorder(BSColor.Stage.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $isPresented) {
            AddShowCalendarPicker { draft in
                isPresented = false
                onPick(draft)
            }
        }
    }
}

private struct AddShowCalendarPicker: View {
    let onPick: (ShowDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var state: LoadState = .loading

    private enum LoadState {
        case loading
        case loaded([CalendarShowCandidate])
        case denied
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(BSLocalization.text("从日历导入"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { BSChromeToolbarCloseButton { dismiss() } }
                .background(BSColor.Stage.background.ignoresSafeArea())
        }
        .preferredColorScheme(.dark)
        .task {
            do {
                state = .loaded(try await CalendarShowEventSource.upcoming())
            } catch {
                state = .denied
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .denied:
            message(BSLocalization.text("请在设置中允许开场前访问日历"))
        case .loaded(let events) where events.isEmpty:
            message(BSLocalization.text("日历里没有接下来的日程"))
        case .loaded(let events):
            List(events) { event in
                Button { onPick(event.draft()) } label: { row(event) }
                    .listRowBackground(BSColor.Stage.surface)
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func row(_ event: CalendarShowCandidate) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(event.title)
                .font(.body.weight(.semibold))
                .foregroundStyle(BSColor.Stage.foreground)
            Text([event.start.formatted(date: .abbreviated, time: event.isAllDay ? .omitted : .shortened), event.location?.components(separatedBy: .newlines).first]
                .compactMap { $0 }.joined(separator: " · "))
                .font(BSFont.caption)
                .foregroundStyle(BSColor.Stage.muted)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(BSColor.Stage.muted)
            .multilineTextAlignment(.center)
            .padding(BSSpacing.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
