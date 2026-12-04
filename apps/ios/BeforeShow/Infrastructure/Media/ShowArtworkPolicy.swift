import Foundation

/// Shared cover selection for the saved show and previews of its draft.
@MainActor
enum ShowArtworkPolicy {
    static func posterURL(_ raw: String?) -> URL? {
        guard !ApprovedShowCatalogService.isGeneratedApprovalCoverURL(raw) else { return nil }
        return ShowCoverReference.url(raw)
    }

    static func coverURL(
        for show: Show,
        resolver: ArtistAvatarResolver = .shared
    ) -> URL? {
        coverURL(raw: show.coverImageURL, artists: show.artists, name: show.name,
                 venue: show.venueName, resolver: resolver)
    }

    static func coverURL(for draft: ShowDraft) -> URL? {
        coverURL(raw: draft.coverImageURL, artists: draft.artists, name: draft.name, venue: draft.venueName)
    }

    static func isDoubleBill(_ name: String) -> Bool {
        ArtistNameMatching.normalized(name).contains("双专场")
    }

    private static func coverURL(
        raw: String?,
        artists: [ArtistSlot],
        name: String,
        venue: String?,
        resolver: ArtistAvatarResolver = .shared
    ) -> URL? {
        if let poster = posterURL(raw) { return poster }
        guard ShowFlavor.inferred(name: name, venue: venue) != .festival, !isDoubleBill(name) else { return nil }
        let slots = Show.normalizedArtistSlots(artists)
        let ids = Set(slots.compactMap { AppleMusicArtistIdentity.artistID(for: $0) })
        let names = Set(slots.map { ArtistNameMatching.normalized($0.name) })
        let sameConfirmedArtist = ids.count == 1 && slots.allSatisfy {
            AppleMusicArtistIdentity.artistID(for: $0) != nil
        }
        guard ids.count <= 1, names.count == 1 || sameConfirmedArtist else { return nil }
        return slots.lazy.compactMap { resolver.displayURL(for: $0) }.first
    }
}
