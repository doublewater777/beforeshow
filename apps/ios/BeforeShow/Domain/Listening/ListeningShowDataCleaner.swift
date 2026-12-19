import Foundation
import SwiftData

@MainActor
enum ListeningShowDataCleaner {
    static func deleteShowScopedData(showID: UUID, in modelContext: ModelContext) throws {
        for row in try modelContext.fetch(FetchDescriptor<ShowRecentListening>()) where row.showID == showID {
            modelContext.delete(row)
        }
        for row in try modelContext.fetch(FetchDescriptor<ShowArtistListeningPreference>()) where row.showID == showID {
            modelContext.delete(row)
        }
        for row in try modelContext.fetch(FetchDescriptor<ShowSetlistMemory>()) where row.showID == showID {
            modelContext.delete(row)
        }
    }

    /// Repairs any direct/bypassed Show deletion path (including development seeders)
    /// without touching global song familiarity or catalog cache.
    static func deleteOrphans(in modelContext: ModelContext) throws {
        let validShowIDs = Set(try modelContext.fetch(FetchDescriptor<Show>()).map(\.id))
        for row in try modelContext.fetch(FetchDescriptor<ShowRecentListening>()) where !validShowIDs.contains(row.showID) {
            modelContext.delete(row)
        }
        for row in try modelContext.fetch(FetchDescriptor<ShowArtistListeningPreference>()) where !validShowIDs.contains(row.showID) {
            modelContext.delete(row)
        }
        for row in try modelContext.fetch(FetchDescriptor<ShowSetlistMemory>()) where !validShowIDs.contains(row.showID) {
            modelContext.delete(row)
        }
    }
}


@MainActor
enum ListeningLocalDataCleaner {
    static func deleteAll(in modelContext: ModelContext) throws {
        try modelContext.delete(model: ShowRecentListening.self)
        try modelContext.delete(model: ListeningLoadedDiscState.self)
        try modelContext.delete(model: ShowArtistListeningPreference.self)
        try modelContext.delete(model: ShowSetlistMemory.self)
        try modelContext.delete(model: SongFamiliarityRecord.self)
        try modelContext.delete(model: ArtistCatalogSnapshot.self)
        try modelContext.delete(model: CatalogSong.self)
        try modelContext.delete(model: CatalogAlbum.self)
    }
}
