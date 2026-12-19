import Foundation
import SwiftData

@MainActor
enum ListeningShowLifecycleCoordinator {
    @discardableResult
    static func reconcileStoredState(
        in modelContext: ModelContext,
        now: Date = Date()
    ) throws -> Bool {
        let shows = (try modelContext.fetch(FetchDescriptor<Show>())).filter(\.isAttached)
        let preferences = try modelContext.fetch(FetchDescriptor<ShowArtistListeningPreference>())
        let artistIDsByShowID = Dictionary(uniqueKeysWithValues: shows.map { show in
            (show.id, Set(show.artists.compactMap(\.appleMusicArtistID)))
        })
        var didChange = false
        for preference in preferences {
            guard let currentArtistIDs = artistIDsByShowID[preference.showID] else { continue }
            if !currentArtistIDs.contains(preference.artistID) {
                modelContext.delete(preference)
                didChange = true
            }
        }
        return didChange
    }
}
