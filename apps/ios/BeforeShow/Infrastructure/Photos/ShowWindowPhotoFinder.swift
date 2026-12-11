import Foundation
import Photos
import UIKit

struct MatchedShowPhoto: Identifiable {
    let id: String
    let creationDate: Date
    let thumbnail: UIImage
}

/// 纯端上按演出时间段（开场前 1 小时 ～ 散场后 3 小时）筛选系统相册照片，不扫描全相册。
enum ShowWindowPhotoFinder {
    nonisolated static func timeWindow(
        start: Date,
        end: Date?,
        endedAt: Date?
    ) -> ClosedRange<Date> {
        let lower = start.addingTimeInterval(-3_600)
        let baselineEnd = endedAt ?? end ?? start.addingTimeInterval(3 * 3_600)
        let upper = max(baselineEnd, start).addingTimeInterval(3 * 3_600)
        return lower...upper
    }

    static func timeWindow(for show: Show) -> ClosedRange<Date> {
        let calendar = show.timingCalendar()
        let start = CurrentShowTimeState.effectiveStartTime(for: show, calendar: calendar) ?? show.effectiveDate
        let end = show.endTime ?? show.endDate
        return timeWindow(start: start, end: end, endedAt: show.endedAt)
    }

    static var authorizationStatus: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static func requestReadAccess() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    static func fetchThumbnails(
        in window: ClosedRange<Date>,
        limit: Int = 18
    ) async -> [MatchedShowPhoto] {
        let status = authorizationStatus
        guard status == .authorized || status == .limited else { return [] }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "mediaType == %d AND creationDate >= %@ AND creationDate <= %@",
            PHAssetMediaType.image.rawValue,
            window.lowerBound as NSDate,
            window.upperBound as NSDate
        )
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.fetchLimit = limit

        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }
        guard !assets.isEmpty else { return [] }

        let manager = PHImageManager.default()
        let requestOptions = PHImageRequestOptions()
        requestOptions.deliveryMode = .highQualityFormat
        requestOptions.resizeMode = .fast
        requestOptions.isNetworkAccessAllowed = true
        let targetSize = CGSize(width: 280, height: 360)

        var matched: [MatchedShowPhoto] = []
        for asset in assets {
            if let image = await requestImage(
                manager: manager,
                asset: asset,
                targetSize: targetSize,
                contentMode: .aspectFill,
                options: requestOptions
            ) {
                matched.append(
                    MatchedShowPhoto(
                        id: asset.localIdentifier,
                        creationDate: asset.creationDate ?? window.lowerBound,
                        thumbnail: image
                    )
                )
            }
        }
        return matched
    }

    static func loadFullImage(assetID: String) async -> UIImage? {
        let status = authorizationStatus
        guard status == .authorized || status == .limited else { return nil }
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil)
        guard let asset = fetched.firstObject else { return nil }

        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true

        return await requestImage(
            manager: PHImageManager.default(),
            asset: asset,
            targetSize: CGSize(width: 1200, height: 1600),
            contentMode: .aspectFit,
            options: options
        )
    }

    private static func requestImage(
        manager: PHImageManager,
        asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode,
        options: PHImageRequestOptions
    ) async -> UIImage? {
        await withCheckedContinuation { continuation in
            var resumed = false
            manager.requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: contentMode,
                options: options
            ) { image, info in
                guard !resumed else { return }
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let hasError = info?[PHImageErrorKey] != nil
                if !isDegraded || isCancelled || hasError {
                    resumed = true
                    continuation.resume(returning: image)
                }
            }
        }
    }
}
