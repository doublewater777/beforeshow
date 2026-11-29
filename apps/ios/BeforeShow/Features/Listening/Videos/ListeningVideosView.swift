import SwiftUI

enum ListeningSurface: Hashable {
    case listen
    case watch
}

/// One chip per artist. The set beside the name is the performance that placed them:
/// today's set when `now` is a show day, otherwise the earliest.
struct ListeningVideoLineup: Equatable {
    struct Artist: Equatable, Identifiable {
        let name: String
        let set: ListeningShowInputs.Stage.Set?
        let stageName: String?
        var id: String { name }
    }

    let artists: [Artist]

    init(_ inputs: ListeningShowInputs, now: Date, calendar: Calendar) {
        var performances: [ListeningLineupSchedule.Performance] = []
        var index = 0
        for stage in inputs.stages {
            for set in stage.sets {
                performances.append(.init(name: set.name, day: stage.dayDate, start: set.start, timetableIndex: index))
                index += 1
            }
        }
        artists = ListeningLineupSchedule.ordered(
            lineup: inputs.artists.map(\.name),
            performances: performances,
            now: now,
            calendar: calendar
        ).map { entry in
            let match = Self.displayedSet(for: entry, in: inputs, calendar: calendar)
            return Artist(name: entry.name, set: match?.set, stageName: match?.stageName)
        }
    }

    private static func displayedSet(
        for entry: ListeningLineupSchedule.Entry,
        in inputs: ListeningShowInputs,
        calendar: Calendar
    ) -> (set: ListeningShowInputs.Stage.Set, stageName: String)? {
        guard let performance = entry.performance else { return nil }
        for stage in inputs.stages where calendar.isDate(stage.dayDate, inSameDayAs: performance.day) {
            if let set = stage.sets.first(where: {
                $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == entry.name && $0.start == performance.start
            }) {
                return (set, stage.name)
            }
        }
        return nil
    }
}

struct ListeningVideosView: View {
    let lineup: ListeningVideoLineup
    @State private var filter: String?
    @State private var library = ListeningVideoLibrary()
    @Environment(\.openURL) private var openURL

    /// "All" hides artists with no videos found; a single artist still says so.
    private var visibleArtists: [ListeningVideoLineup.Artist] {
        guard let filter else {
            return lineup.artists.filter { artist in
                if case .success(let videos) = library.results[artist.name] { return !videos.isEmpty }
                return true
            }
        }
        return lineup.artists.filter { $0.name == filter }
    }

    private var isFinishedLoading: Bool {
        lineup.artists.allSatisfy { library.results[$0.name] != nil }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: BSSpacing.lg) {
                if lineup.artists.count > 1 { chips }
                let visible = visibleArtists
                if visible.isEmpty && isFinishedLoading {
                    emptyState
                } else {
                    ForEach(visible) { artist in
                        section(artist, stacked: visible.count == 1)
                    }
                }
                Text(ListeningCopy.text(ListenerMarket.isMainland ? "视频来自哔哩哔哩" : "视频来自 YouTube"))
                    .font(BSListeningTokens.caption)
                    .foregroundStyle(BSColor.Stage.dim)
                    .padding(.horizontal, BSSpacing.roomy)
            }
            .padding(.top, BSSpacing.sm)
            .padding(.bottom, 120)
        }
        .task(id: lineup) { await library.loadAll(lineup.artists.map(\.name)) }
    }

    private var emptyState: some View {
        VStack(spacing: BSSpacing.sm) {
            Text(ListeningCopy.text("暂未找到相关现场视频"))
                .font(.subheadline)
                .foregroundStyle(BSColor.Stage.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, BSSpacing.xl)
        .padding(.horizontal, BSSpacing.roomy)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: BSSpacing.sm) {
                chip(ListeningCopy.text("全部"), selected: filter == nil) { filter = nil }
                ForEach(lineup.artists) { artist in
                    chip(artist.name, selected: filter == artist.name) { filter = artist.name }
                }
            }
            .padding(.horizontal, BSSpacing.roomy)
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? BSColor.Stage.background : BSColor.Stage.foreground)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(selected ? BSColor.Stage.foreground : .clear, in: Capsule())
                .overlay(Capsule().stroke(selected ? .clear : BSColor.Stage.border, lineWidth: 1))
        }
        .buttonStyle(BSListeningPressStyle())
    }

    @ViewBuilder
    /// One artist on screen fills the page: their videos stack full width instead of a lone shelf.
    private func section(_ artist: ListeningVideoLineup.Artist, stacked: Bool) -> some View {
        VStack(alignment: .leading, spacing: BSSpacing.compact) {
            HStack(alignment: .firstTextBaseline) {
                Text(artist.name)
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                Spacer(minLength: BSSpacing.sm)
                if let set = artist.set {
                    Text(setLabel(set, stage: artist.stageName))
                        .font(BSListeningTokens.caption)
                        .foregroundStyle(BSColor.Stage.muted)
                }
            }
            .padding(.horizontal, BSSpacing.roomy)

            switch library.results[artist.name] {
            case .success(let videos) where !videos.isEmpty && stacked:
                LazyVStack(alignment: .leading, spacing: BSSpacing.lg) {
                    ForEach(videos) { video in
                        Button {
                            watch(video, artist: artist.name, related: videos)
                        } label: {
                            ListeningVideoCard(video: video, width: nil)
                        }
                        .buttonStyle(BSListeningPressStyle(scale: 0.98))
                    }
                }
                .padding(.horizontal, BSSpacing.roomy)
            case .success(let videos) where !videos.isEmpty:
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: BSSpacing.compact) {
                        ForEach(videos) { video in
                            Button {
                                watch(video, artist: artist.name, related: videos)
                            } label: {
                                ListeningVideoCard(video: video)
                            }
                            .buttonStyle(BSListeningPressStyle(scale: 0.97))
                        }
                    }
                    .padding(.horizontal, BSSpacing.roomy)
                }
            case .success:
                status(ListeningCopy.text("没有找到相关视频"))
            case .failure:
                Button {
                    Task { await library.load(artist.name) }
                } label: {
                    status(ListeningCopy.text("暂时无法载入视频，点按重试"))
                }
                .buttonStyle(.plain)
            case nil where stacked:
                VStack(spacing: BSSpacing.lg) {
                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: BSRadius.sm + 2)
                            .fill(BSColor.Stage.surface)
                            .aspectRatio(16 / 9, contentMode: .fit)
                    }
                }
                .padding(.horizontal, BSSpacing.roomy)
            case nil:
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: BSSpacing.compact) {
                        ForEach(0..<2, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: BSRadius.sm + 2)
                                .fill(BSColor.Stage.surface)
                                .frame(width: ListeningVideoCard.width, height: ListeningVideoCard.width * 9 / 16)
                        }
                    }
                    .padding(.horizontal, BSSpacing.roomy)
                }
                .disabled(true)
            }
        }
    }

    /// Bilibili plays in the dock; YouTube allows no stream, so its videos open in the YouTube app.
    private func watch(_ video: ArtistVideo, artist: String, related: [ArtistVideo]) {
        guard video.source == .bilibili else {
            openURL(video.appURL) { accepted in
                if !accepted { openURL(video.webURL) }
            }
            return
        }
        ListeningVideoDock.shared.open(ListeningVideoSelection(artist: artist, video: video, related: related))
    }

    private func status(_ text: String) -> some View {
        Text(text)
            .font(BSListeningTokens.caption)
            .foregroundStyle(BSColor.Stage.muted)
            .padding(.horizontal, BSSpacing.roomy)
    }

    private func setLabel(_ set: ListeningShowInputs.Stage.Set, stage: String?) -> String {
        let time = set.start.formatted(date: .omitted, time: .shortened)
        guard let stage, !stage.isEmpty else { return time }
        return "\(time) · \(stage)"
    }
}

struct ListeningVideoSelection: Equatable {
    let artist: String
    var video: ArtistVideo
    let related: [ArtistVideo]
}

struct ListeningVideoCard: View {
    static let width: CGFloat = 240
    let video: ArtistVideo
    /// `nil` fills the available width.
    var width: CGFloat? = Self.width

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ListeningVideoThumbnail(video: video)
                .frame(width: width)
                .aspectRatio(16 / 9, contentMode: .fit)
                .padding(.bottom, BSSpacing.xs + 2)
            Text(video.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BSColor.Stage.foreground)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(ListeningVideoFormat.byline(video))
                .font(BSListeningTokens.caption)
                .foregroundStyle(BSColor.Stage.muted)
                .lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }
}

struct ListeningVideoThumbnail: View {
    let video: ArtistVideo
    var showsDuration = true

    var body: some View {
        Color(BSColor.Stage.surface)
            .overlay {
                AsyncImage(url: video.coverURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if showsDuration { duration }
            }
            .clipShape(RoundedRectangle(cornerRadius: BSRadius.sm + 2))
    }

    private var duration: some View {
        Text(video.duration)
            .font(.system(size: 11, design: .monospaced))
            .fixedSize()
            .foregroundStyle(BSColor.Stage.foreground)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
            .padding(BSSpacing.sm)
    }
}

enum ListeningVideoFormat {
    static func byline(_ video: ArtistVideo) -> String {
        "\(video.author) · \(ListeningCopy.format("%@ 次播放", plays(video.playCount)))"
    }

    static func plays(_ count: Int) -> String {
        count.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
    }
}
