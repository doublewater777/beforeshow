import Foundation
import SwiftData
import SwiftUI
import UIKit

@MainActor
@Observable
final class TimetableManagementCoordinator {
    var isRecognizing = false
    var recognitionError: String?
    var isSaving = false
    var toast: BSToastPayload?
    var dayManagementError: String?
    private(set) var importSession: TimetableImportSession?

    func commit(
        draft: TimetableDraft,
        newImagesData: [Data],
        show: Show,
        modelContext: ModelContext
    ) async -> Bool {
        let newTimetable: Timetable
        do {
            newTimetable = try draft.buildTimetable()
        } catch {
            presentToast(.failure, message: BSLocalization.text("时刻表保存失败，请重试"))
            return false
        }
        return await persistTimetableTransaction(
            imagesData: newImagesData,
            show: show,
            modelContext: modelContext,
            successMessage: BSLocalization.text("时刻表已保存"),
            failureMessage: BSLocalization.text("时刻表保存失败，请重试")
        ) {
            let isNew = show.timetable == nil
            if let oldTimetable = show.timetable {
                modelContext.delete(oldTimetable)
                show.timetable = nil
            }
            show.timetable = newTimetable
            show.alignDate(with: newTimetable)
            show.updatedAt = Date()
            modelContext.insert(newTimetable)
            return {
                ProductAnalytics.capture(.timetableSaved(
                    showID: show.id,
                    performanceCount: draft.days.flatMap(\.stages).flatMap(\.performances).count,
                    isNew: isNew
                ))
                let container = modelContext.container
                Task { await LocalNotificationCenter.shared.reconcilePortfolio(in: ModelContext(container)) }
            }
        }
    }

    /// Saves original timetable photos locally without triggering recognition.
    func saveOriginalImages(
        imagesData: [Data],
        show: Show,
        modelContext: ModelContext
    ) async -> Bool {
        guard !imagesData.isEmpty else { return false }
        return await persistTimetableTransaction(
            imagesData: imagesData,
            show: show,
            modelContext: modelContext,
            successMessage: BSLocalization.text("时刻表原图已保存"),
            failureMessage: nil
        ) { nil }
    }

    private func persistTimetableTransaction(
        imagesData: [Data],
        show: Show,
        modelContext: ModelContext,
        successMessage: String,
        failureMessage: String?,
        mutate: () throws -> (() -> Void)?
    ) async -> Bool {
        isSaving = true
        await ShowAssetMediaStore.shared.acquireCommitGate()
        var newAssets: [(id: UUID, path: String)] = []
        do {
            for data in imagesData {
                let assetID = UUID()
                let path = try await ShowAssetMediaStore.shared.saveImage(
                    data: data, showID: show.id, kind: .timetable, assetID: assetID
                )
                newAssets.append((assetID, path))
            }
            let oldAssets = imagesData.isEmpty ? [] : show.assets.filter { $0.kind == .timetable }
            let oldPaths = oldAssets.map(\.relativePath)
            let afterSave = try mutate()
            for old in oldAssets { modelContext.delete(old) }
            for candidate in newAssets {
                let asset = ShowAsset(id: candidate.id, showID: show.id, kind: .timetable, relativePath: candidate.path)
                asset.show = show
                modelContext.insert(asset)
            }
            try modelContext.save()
            afterSave?()
            await deleteImages(oldPaths, showID: show.id)
            await ShowAssetMediaStore.shared.releaseCommitGate()
            isSaving = false
            presentToast(.success, message: successMessage)
            return true
        } catch {
            modelContext.rollback()
            await deleteImages(newAssets.map(\.path), showID: show.id)
            await ShowAssetMediaStore.shared.releaseCommitGate()
            isSaving = false
            if let failureMessage { presentToast(.failure, message: failureMessage) }
            return false
        }
    }

    // MARK: - Import review

    /// Opens review for an import from any source. The saved timetable is only
    /// read here, to carry over choices for sets that match it exactly.
    @discardableResult
    func beginReview(
        _ result: TimetableImportResult,
        imagesData: [Data],
        show: Show,
        linker: TimetableArtistLinker
    ) -> TimetableImportSession? {
        var result = result
        var carriedOverCount = 0
        if let saved = show.timetable {
            carriedOverCount = TimetableReimportCarryover.apply(from: TimetableDraft(from: saved), to: &result.draft)
        }
        linker.reuseKnownArtists(in: &result.draft)
        importSession = try? TimetableImportSession(
            result: result,
            imagesData: imagesData,
            carriedOverInterestedCount: carriedOverCount
        )
        return importSession
    }

    func reviewImportedText(_ text: String, show: Show, linker: TimetableArtistLinker) throws -> TimetableImportSession {
        let document = try TimetableImportParser.document(from: text)
        let result = try TimetableImportMapper.result(
            from: document,
            defaultTimeZoneIdentifier: show.timetableTimeZoneIdentifier,
            fallbackDate: show.date,
            unnamedStage: { BSLocalization.format("舞台 %d", $0) }
        )
        guard let session = beginReview(result, imagesData: [], show: show, linker: linker) else {
            throw TimetableImportError.invalidFormat
        }
        return session
    }

    func cancelReview() {
        importSession = nil
    }

    /// Writes the reviewed timetable over the saved one; on any failure the saved one stays.
    func saveReview(show: Show, modelContext: ModelContext) async -> Bool {
        guard let session = importSession, !isSaving else { return false }
        let draft = session.reviewedDraft()
        do {
            _ = try draft.buildTimetable()
        } catch let error as TimetableValidationError {
            presentToast(.failure, message: BSLocalization.text(key: TimetableReviewIssues.message(for: error)))
            return false
        } catch {
            return false
        }
        guard await commit(draft: draft, newImagesData: session.imagesData, show: show, modelContext: modelContext) else {
            return false
        }
        importSession = nil
        return true
    }

    func deleteTimetable(show: Show, modelContext: ModelContext) async {
        await ShowAssetMediaStore.shared.acquireCommitGate()
        do {
            if let tt = show.timetable {
                modelContext.delete(tt)
                show.timetable = nil
            }
            let oldAssets = show.assets.filter { $0.kind == .timetable }
            let oldPaths = oldAssets.map(\.relativePath)
            for old in oldAssets {
                modelContext.delete(old)
            }
            try modelContext.save()
            await deleteImages(oldPaths, showID: show.id)
            await ShowAssetMediaStore.shared.releaseCommitGate()
            presentToast(.success, message: BSLocalization.text("时刻表已删除"))
        } catch {
            modelContext.rollback()
            await ShowAssetMediaStore.shared.releaseCommitGate()
            presentToast(.failure, message: BSLocalization.text("删除失败，请重试"))
        }
    }

    func updateDayDate(_ day: TimetableDay, to date: Date, in timetable: Timetable, context: ModelContext) {
        performDayChange(timetable: timetable, context: context) { try timetable.updateDayDate(day, to: date) }
    }

    func addDay(date: Date, to timetable: Timetable, template: TimetableDay?, context: ModelContext) -> TimetableDay? {
        var addedDay: TimetableDay?
        let saved = performDayChange(timetable: timetable, context: context) {
            let day = try timetable.addDay(
                date: date,
                stageNames: template?.orderedStages.map(\.name) ?? [BSLocalization.text("主舞台")]
            )
            context.insert(day)
            addedDay = day
        }
        return saved ? addedDay : nil
    }

    @discardableResult
    func deleteDay(_ day: TimetableDay, from timetable: Timetable, context: ModelContext) -> Bool {
        performDayChange(timetable: timetable, context: context) {
            try timetable.removeDay(day)
            context.delete(day)
        }
    }

    @discardableResult
    func addStage(named name: String, to day: TimetableDay, context: ModelContext) -> Bool {
        performDayChange(timetable: day.timetable, context: context) {
            let stage = try day.addStage(name: name)
            context.insert(stage)
        }
    }

    @discardableResult
    func renameStage(_ stage: TimetableStage, to name: String, context: ModelContext) -> Bool {
        performDayChange(timetable: stage.day?.timetable, context: context) { try stage.updateName(name) }
    }

    func reorderStages(of day: TimetableDay, to ids: [UUID], context: ModelContext) {
        performDayChange(timetable: day.timetable, context: context) { day.reorderStages(ids) }
    }

    @discardableResult
    func deleteStage(_ stage: TimetableStage, from day: TimetableDay, context: ModelContext) -> Bool {
        performDayChange(timetable: day.timetable, context: context) {
            try day.removeStage(stage)
            context.delete(stage)
        }
    }

    @discardableResult
    private func performDayChange(timetable: Timetable? = nil, context: ModelContext, change: () throws -> Void) -> Bool {
        dayManagementError = nil
        var didChange = false
        do {
            try change()
            timetable?.show?.updatedAt = Date()
            didChange = true
            try context.save()
            let container = context.container
            Task {
                await LocalNotificationCenter.shared.reconcilePortfolio(in: ModelContext(container))
            }
            return true
        } catch {
            if didChange { context.rollback() }
            let message: String
            switch error as? TimetableValidationError {
            case .invalidDayDate: message = "该日期已有时刻表"
            case .emptyTimetable: message = "请至少保留一天"
            case .emptyDay: message = "请至少保留一个舞台"
            case .emptyStageName: message = "请输入舞台名称"
            case .overlappingDays: message = "结束时间与下一天的演出重叠"
            default: message = "修改失败，请重试"
            }
            dayManagementError = BSLocalization.text(key: message)
            return false
        }
    }

    private func deleteImages(_ paths: [String], showID: UUID) async {
        for path in paths {
            do {
                try await ShowAssetMediaStore.shared.delete(relativePath: path, showID: showID, kind: .timetable)
            } catch {
                ShowAssetCleanupRetry.markAssetCleanupPending(showID: showID, kind: .timetable, relativePath: path)
            }
        }
    }

    func presentToast(_ tone: BSToastTone, message: String) {
        let payload = BSToastPayload(tone: tone, message: message)
        self.toast = payload
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2200))
            if self.toast == payload {
                self.toast = nil
            }
        }
    }
}
