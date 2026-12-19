import SwiftUI

// MARK: - Home hero presentation

/// Derivation surface for the home poster: time-state copy + phase, from one `now`.
struct HomeHeroSnapshot: Equatable {
    let timeState: CurrentShowTimeState
    let phase: HomeShowPhase
    let now: Date

    init(show: Show, now: Date, calendar: Calendar = .current) {
        self.now = now
        let state = CurrentShowTimeState(show: show, calendar: calendar, now: now)
        self.timeState = state
        self.phase = HomeShowPhase(timeState: state, now: now)
    }

    init(timeState: CurrentShowTimeState, now: Date) {
        self.now = now
        self.timeState = timeState
        self.phase = HomeShowPhase(timeState: timeState, now: now)
    }
}

/// 3:4 cover poster on the home stage.
struct HomeHeroStage: View {
    let show: Show
    let snapshot: HomeHeroSnapshot
    let coverWidth: CGFloat
    var reduceMotion: Bool = false
    /// Hung as the LED wall of the stage: square corners, the stage does the glow.
    var onStage = true

    private var coverHeight: CGFloat { coverWidth * 4.0 / 3.0 }
    private var cornerRadius: CGFloat { onStage ? 2 : 26 }
    private var phase: HomeShowPhase { snapshot.phase }

    var body: some View {
        ShowStageArtworkView(
            show: show,
            alignment: .center,
            cornerRadius: cornerRadius,
            restoresPersistedImageOnFirstFrame: true
        )
        .id(show.id)
        .frame(width: coverWidth, height: coverHeight)
        .saturation(phase == .inactive ? 0.35 : (phase == .ended ? 0.72 : 1.0))
        .brightness(phase == .inactive ? -0.18 : (phase == .ended ? -0.05 : 0))
        // ShowCoverImageView 先按自身比例布局；外层改成固定 3:4 尺寸后必须再次裁切，
        // 否则图片会越过 352pt 卡片边界，让海报看起来横向错位。
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(Color.white.opacity(0.07), lineWidth: 1)
        )
        .accessibilityAddTraits(.isImage)
        .frame(width: coverWidth, height: coverHeight)
    }
}
