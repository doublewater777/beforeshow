import SwiftUI

struct ShowStageArtworkView: View {
    let show: Show
    var alignment: Alignment = .center
    var cornerRadius: CGFloat = 2
    var restoresPersistedImageOnFirstFrame = false

    var body: some View {
        ShowCoverImageView(
            urlString: ShowArtworkPolicy.coverURL(for: show)?.absoluteString,
            aspectRatio: 3.0 / 4.0,
            contentMode: .fill,
            alignment: alignment,
            enforcesAspectRatio: false,
            cornerRadius: cornerRadius,
            restoresPersistedImageOnFirstFrame: restoresPersistedImageOnFirstFrame
        )
    }
}
