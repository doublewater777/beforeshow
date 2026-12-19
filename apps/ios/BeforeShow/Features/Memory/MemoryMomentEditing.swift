import Foundation
import SwiftData

/// Edits one moment without opening the old group editor.
@MainActor
enum MemoryMomentEditing {
    /// A text-only moment needs its line; a photo or video can drop it.
    static func setCaption(_ text: String, on moment: MemoryMoment, in context: ModelContext) throws {
        do {
            try moment.fragment.updateText(text)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Removes just this item; the memory itself goes when nothing else is left in it.
    static func delete(_ moment: MemoryMoment, in context: ModelContext) async throws {
        let fragment = moment.fragment
        guard let item = moment.item, fragment.mediaItems.count > 1 else {
            try await deleteFragment(fragment, showID: fragment.showID, modelContext: context)
            return
        }
        let removedPaths = [item.relativePath, item.thumbnailRelativePath].compactMap { $0 }
        let remainingOrder = fragment.orderedMediaItems.map(\.id).filter { $0 != item.id }
        do {
            try fragment.applyMediaEdit(removingIDs: [item.id], adding: [], finalOrder: remainingOrder)
            context.delete(item)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        if !removedPaths.isEmpty {
            Task { try? await MemoryFragmentMediaStore.shared.deleteFiles(relativePaths: removedPaths) }
        }
    }

    static func deleteFragment(
        _ fragment: MemoryFragment,
        showID: UUID,
        modelContext: ModelContext
    ) async throws {
        let fragmentID = fragment.id
        modelContext.delete(fragment)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
        try? await MemoryFragmentMediaStore.shared.deleteFragment(showID: showID, fragmentID: fragmentID)
    }
}
