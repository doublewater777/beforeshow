import SwiftUI
import UIKit

enum DispersalShareCardStyle: String, BSSharePosterStyle {
    case paper
    case stage
    case ticket

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paper: BSLocalization.text("手账纸")
        case .stage: BSLocalization.text("暗场胶片")
        case .ticket: BSLocalization.text("散场票根")
        }
    }

    var isPro: Bool { self != .paper }
}

enum DispersalCeremonyShareExport {
    static let renderSize = CGSize(width: 360, height: 640)
    static let renderScale: CGFloat = 3

    @MainActor
    static func renderImage(
        show: Show,
        identity: FootprintDetailIdentity,
        rating: Int?,
        note: String,
        style: DispersalShareCardStyle = .paper,
        ambientColor: Color? = nil,
        customHeroImage: UIImage? = nil
    ) -> UIImage? {
        let card = DispersalCeremonyShareCard(
            show: show,
            identity: identity,
            rating: rating,
            note: note,
            style: style,
            ambientColor: ambientColor,
            customHeroImage: customHeroImage
        )
        .frame(width: renderSize.width, height: renderSize.height)

        let renderer = ImageRenderer(content: card)
        renderer.proposedSize = ProposedViewSize(
            width: renderSize.width,
            height: renderSize.height
        )
        renderer.scale = renderScale
        return renderer.uiImage
    }

    static func loadAmbientColor(for coverURLString: String?) async -> Color? {
        guard let url = ShowCoverReference.url(coverURLString),
              let image = await ShowCoverImageCache.shared.image(from: url),
              let ambient = CoverAmbientColor.uiColor(from: image) else {
            return nil
        }
        return Color(ambient)
    }
}

// MARK: - 散场卡（纸本拼贴）

/// 在 360×640 的基准画布上排版,预览时整体等比缩放,保证预览与导出同构。
struct DispersalCeremonyShareCard: View {
    let show: Show
    let identity: FootprintDetailIdentity
    let rating: Int?
    let note: String
    let style: DispersalShareCardStyle
    let ambientColor: Color?
    let customHeroImage: UIImage?
    let transitionNamespace: Namespace.ID?

    private static let base = DispersalCeremonyShareExport.renderSize
    private static let margin: CGFloat = 27

    init(
        show: Show,
        identity: FootprintDetailIdentity,
        rating: Int?,
        note: String,
        style: DispersalShareCardStyle = .paper,
        ambientColor: Color? = nil,
        customHeroImage: UIImage? = nil,
        transitionNamespace: Namespace.ID? = nil
    ) {
        self.show = show
        self.identity = identity
        self.rating = rating
        self.note = note
        self.style = style
        self.ambientColor = ambientColor
        self.customHeroImage = customHeroImage
        self.transitionNamespace = transitionNamespace
    }

    private var favoriteTrack: String? {
        ShowExtrasStore.shared.favoriteTrackTitles(for: show.id).first
    }

    private var admitLabel: String {
        let count = show.companionNames.count + 1
        switch count {
        case 1: return "ADMIT ONE"
        case 2: return "ADMIT TWO"
        default: return "ADMIT \(count)"
        }
    }

    private var currentRating: DispersalRating? {
        rating.flatMap(DispersalRating.from(rawValue:))
    }

    private var calendar: Calendar { show.timingCalendar() }

    private var cityText: String? {
        FootprintTextNormalizer.nonEmptyTrimmed(show.city)
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / Self.base.width
            canvas
                .frame(width: Self.base.width, height: Self.base.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var canvas: some View {
        switch style {
        case .paper:
            paper
        case .stage:
            stageFilm
        case .ticket:
            collectorTicket
        }
    }

    private var stageFilm: some View {
        let glow = ambientColor ?? BSColor.Stage.accent
        let ratingInk = currentRating?.stageInk ?? BSColor.Stage.accent
        return ZStack(alignment: .topLeading) {
            BSColor.Stage.background
            RadialGradient(
                colors: [glow.opacity(0.32), .clear],
                center: .top,
                startRadius: 10,
                endRadius: 340
            )

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(BSLocalization.format("第 %lld 场", identity.showOrdinal))
                    Spacer()
                    Text(BSDateFormat.dottedDate(show.effectiveDate, calendar: calendar))
                        .monospacedDigit()
                }
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.6)
                .foregroundStyle(BSColor.Stage.muted)

                DispersalCardHeroPhoto(
                    customImage: customHeroImage,
                    coverURL: show.coverImageURL,
                    cornerRadius: BSRadius.md
                )
                .frame(width: 214, height: 270)
                .overlay(
                    RoundedRectangle(cornerRadius: BSRadius.md)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 20, y: 12)
                .frame(maxWidth: .infinity)
                .padding(.top, 14)

                VStack(alignment: .leading, spacing: 8) {
                    Text(DispersalCeremonyCardCopy.serifTitle(show.name))
                        .font(BSFont.Editorial.song(size: 25, weight: .black))
                        .foregroundStyle(BSColor.Stage.heroIvory)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)

                    HStack(spacing: 8) {
                        Text(currentRating?.label ?? BSLocalization.text("已落幕"))
                            .font(BSFont.Editorial.song(size: 13, weight: .bold))
                            .foregroundStyle(ratingInk)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(ratingInk.opacity(0.14), in: Capsule())
                        if let cityText {
                            Text(cityText)
                                .font(.system(size: 12))
                                .foregroundStyle(BSColor.Stage.muted)
                        }
                        if let venue = FootprintTextNormalizer.nonEmptyTrimmed(show.venueName) {
                            Text(venue)
                                .font(.system(size: 12))
                                .foregroundStyle(BSColor.Stage.muted)
                                .lineLimit(1)
                        }
                    }

                    Text(noteCopy)
                        .font(BSFont.Editorial.song(size: 14))
                        .foregroundStyle(BSColor.Stage.foreground.opacity(0.88))
                        .lineSpacing(5)
                        .lineLimit(3)
                        .padding(.top, 4)

                    DispersalCardHighlightsStrip(
                        favoriteTrack: favoriteTrack,
                        companionName: show.companionName,
                        ink: BSColor.Stage.heroIvory,
                        accent: BSColor.Stage.heroWarmGold
                    )
                }
                .padding(.top, 20)

                Spacer(minLength: 10)

                HStack {
                    Text(DispersalCeremonyCardCopy.footerLeading(identity: identity))
                        .font(.system(size: 11))
                        .foregroundStyle(BSColor.Stage.muted)
                        .lineLimit(1)
                    Spacer()
                    BSShareByline(tone: BSColor.Stage.muted)
                }
            }
            .padding(.horizontal, Self.margin)
            .padding(.vertical, 22)
        }
        .clipped()
    }

    private var collectorTicket: some View {
        let ratingInk = currentRating?.stageInk ?? BSColor.Stage.accent
        return ZStack {
            BSColor.Stage.background
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: admitLabel)
                                .font(.system(size: 9, weight: .bold))
                                .tracking(2.2)
                                .foregroundStyle(BSColor.Stage.accent)
                            Text(verbatim: DispersalCeremonyCardCopy.ticketNumber(ordinal: identity.showOrdinal))
                                .font(BSFont.Editorial.numerals(size: 18))
                                .foregroundStyle(BSColor.Stage.heroIvory)
                        }
                        Spacer()
                        Text(currentRating?.label ?? BSLocalization.text("已落幕"))
                            .font(BSFont.Editorial.song(size: 14, weight: .black))
                            .foregroundStyle(ratingInk)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .overlay(Rectangle().stroke(ratingInk, lineWidth: 1.5))
                            .rotationEffect(.degrees(-4))
                    }

                    HStack(spacing: 14) {
                        DispersalCardHeroPhoto(
                            customImage: customHeroImage,
                            coverURL: show.coverImageURL,
                            cornerRadius: 8
                        )
                        .frame(width: 108, height: 144)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(DispersalCeremonyCardCopy.serifTitle(show.name))
                                .font(BSFont.Editorial.song(size: 21, weight: .black))
                                .foregroundStyle(BSColor.Stage.heroIvory)
                                .lineLimit(3)
                                .minimumScaleFactor(0.75)
                            Text(BSDateFormat.dottedDate(show.effectiveDate, calendar: calendar))
                                .font(BSFont.Editorial.numerals(size: 14))
                                .foregroundStyle(BSColor.Stage.muted)
                            if let place = [cityText, FootprintTextNormalizer.nonEmptyTrimmed(show.venueName)].compactMap({ $0 }).joined(separator: " · ") as String?, !place.isEmpty {
                                Text(place)
                                    .font(.system(size: 12))
                                    .foregroundStyle(BSColor.Stage.muted)
                                    .lineLimit(2)
                            }
                        }
                    }

                    Text(noteCopy)
                        .font(BSFont.Editorial.song(size: 14.5))
                        .foregroundStyle(BSColor.Stage.foreground.opacity(0.9))
                        .lineSpacing(6)
                        .lineLimit(4)
                        .padding(.top, 6)

                    DispersalCardHighlightsStrip(
                        favoriteTrack: favoriteTrack,
                        companionName: show.companionName,
                        ink: BSColor.Stage.heroIvory,
                        accent: BSColor.Stage.heroWarmGold
                    )
                }
                .padding(22)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                Rectangle()
                    .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    .foregroundStyle(BSColor.Stage.border)
                    .frame(height: 1)
                    .padding(.horizontal, 14)

                VStack(alignment: .leading, spacing: 10) {
                    Barcode()
                        .fill(BSColor.Stage.foreground.opacity(0.85))
                        .frame(height: 22)
                    HStack {
                        Text(DispersalCeremonyCardCopy.footerLeading(identity: identity))
                            .font(.system(size: 11))
                            .foregroundStyle(BSColor.Stage.muted)
                            .lineLimit(1)
                        Spacer()
                        BSShareByline(tone: BSColor.Stage.muted)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
            }
            .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(BSColor.Stage.border, lineWidth: 1)
            )
            .padding(20)
        }
        .clipped()
    }

    private var noteCopy: String {
        if let trimmed = FootprintTextNormalizer.nonEmptyTrimmed(note) {
            return "\u{201C}\(trimmed)\u{201D}"
        }
        return BSLocalization.text("散场了，现场的心跳收进这里。")
    }

    private var paper: some View {
        ZStack(alignment: .topLeading) {
            BSColor.Paper.background
            LinearGradient(
                colors: [BSColor.Paper.spine.opacity(0.16), BSColor.Paper.spine.opacity(0)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 18)

            header
            polaroid
            dateColumn
            postmark
            storyBlock
            footer
            ticketStub
        }
        .foregroundStyle(BSColor.Paper.ink)
        .clipped()
    }

    // MARK: Layers

    private var header: some View {
        HStack {
            Text(BSLocalization.format("第 %lld 场", identity.showOrdinal))
            Spacer()
        }
        .font(.system(size: 10, weight: .medium))
        .tracking(BSFont.Editorial.kickerTracking)
        .foregroundStyle(BSColor.Paper.inkMuted)
        .padding(.horizontal, Self.margin)
        .padding(.top, 22)
    }

    private var polaroid: some View {
        DispersalPolaroid(
            coverURL: show.coverImageURL,
            ambient: ambientColor,
            imageWidth: 172,
            cornerColor: BSColor.Paper.ink
        )
        .rotationEffect(.degrees(-4))
        .shadow(color: BSColor.Paper.spine.opacity(0.28), radius: 12, y: 10)
        .offset(x: 25, y: 60)
    }

    private var dateColumn: some View {
        DispersalDateColumn(
            stamp: DispersalCeremonyCardCopy.dateStamp(for: show.effectiveDate, calendar: calendar),
            caption: DispersalCeremonyCardCopy.dateCaption(for: show.effectiveDate, calendar: calendar),
            numeralSize: 68,
            color: BSColor.Paper.ink,
            captionColor: BSColor.Paper.inkMuted
        )
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, Self.margin)
        .padding(.top, 64)
    }

    private var postmark: some View {
        DispersalPostmark(
            city: cityText,
            date: BSDateFormat.dottedDate(show.effectiveDate, calendar: calendar),
            ink: BSColor.Paper.gold,
            knockout: BSColor.Paper.background,
            diameter: 90
        )
        .rotationEffect(.degrees(-12))
        .opacity(0.85)
        .offset(x: 168, y: 262)
    }

    /// 标题、评级与短评顺排,长标题把下方内容往下推而不是叠上去。
    private var storyBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            titleBlock
            reviewBlock
        }
        .frame(width: Self.base.width - Self.margin * 2, alignment: .leading)
        .offset(x: Self.margin, y: 356)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(DispersalCeremonyCardCopy.serifTitle(show.name))
                .font(BSFont.Editorial.song(size: 28, weight: .black))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if let facts = DispersalCeremonyCardCopy.factsLine(
                startTime: show.startTime,
                endedAt: show.endedAt,
                calendar: calendar
            ) {
                Text(facts)
                    .font(BSFont.Editorial.numerals(size: 15, italic: true))
                    .foregroundStyle(BSColor.Paper.inkMuted)
                    .lineLimit(1)
            }
        }
    }

    private var reviewBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ratingStamp
                if let currentRating {
                    Text(currentRating.sub)
                        .font(BSFont.Editorial.song(size: 13))
                        .foregroundStyle(BSColor.Paper.inkMuted)
                }
            }

            if let trimmedNote = FootprintTextNormalizer.nonEmptyTrimmed(note) {
                Text("\u{201C}\(trimmedNote)\u{201D}")
                    .font(BSFont.Editorial.song(size: 15))
                    .lineSpacing(6)
                    .lineLimit(3)
                    .dispersalMatchedGeometry(id: "dispersal.note", namespace: transitionNamespace)
            } else {
                Text(BSLocalization.text("散场了，现场的心跳收进这里。"))
                    .font(BSFont.Editorial.song(size: 15))
                    .foregroundStyle(BSColor.Paper.inkMuted)
            }

            DispersalCardHighlightsStrip(
                favoriteTrack: favoriteTrack,
                companionName: show.companionName,
                ink: BSColor.Paper.ink,
                accent: BSColor.Paper.gold
            )
        }
    }

    private var ratingStamp: some View {
        let ink = currentRating?.paperInk ?? BSColor.Paper.inkMuted
        return Text(currentRating?.label ?? BSLocalization.text("已落幕"))
            .font(BSFont.Editorial.song(size: 15, weight: .black))
            .foregroundStyle(ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .overlay(Rectangle().stroke(ink, lineWidth: 1.5))
            .rotationEffect(.degrees(-3))
            .dispersalMatchedGeometry(id: "dispersal.rating", namespace: transitionNamespace)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(DispersalCeremonyCardCopy.footerLeading(identity: identity))
                .font(BSFont.Editorial.song(size: 13))
                .foregroundStyle(BSColor.Paper.inkMuted)
                .frame(maxWidth: 160, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            BSShareByline(tone: BSColor.Paper.inkMuted)
        }
        .padding(.leading, Self.margin)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 18)
    }

    private var ticketStub: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "ADMIT ONE")
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(BSColor.Stage.accent)
                Spacer(minLength: 0)
                Text(verbatim: DispersalCeremonyCardCopy.ticketNumber(ordinal: identity.showOrdinal))
                    .font(BSFont.Editorial.numerals(size: 14))
                    .foregroundStyle(BSColor.Stage.foreground)
                Spacer(minLength: 0)
                Barcode()
                    .fill(BSColor.Stage.foreground)
                    .frame(height: 8)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)

            Rectangle()
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(BSColor.Stage.accent.opacity(0.5))
                .frame(width: 1)
            Spacer().frame(width: 28)
        }
        .frame(width: 170, height: 66)
        .background(RoundedRectangle(cornerRadius: BSRadius.sm).fill(BSColor.Stage.surface))
        .rotationEffect(.degrees(7))
        .shadow(color: .black.opacity(0.35), radius: 9, y: 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(.trailing, -6)
        .padding(.bottom, 12)
        .accessibilityHidden(true)
    }
}

/// 票根条码:固定节奏的竖线,纯装饰。
private struct Barcode: Shape {
    func path(in rect: CGRect) -> Path {
        let widths: [CGFloat] = [1, 2, 1, 1, 3, 1, 2, 1, 1, 2, 3, 1]
        var path = Path()
        var x = rect.minX
        var index = 0
        while x < rect.maxX {
            let w = widths[index % widths.count]
            path.addRect(CGRect(x: x, y: rect.minY, width: w, height: rect.height))
            x += w + 2
            index += 1
        }
        return path
    }
}
