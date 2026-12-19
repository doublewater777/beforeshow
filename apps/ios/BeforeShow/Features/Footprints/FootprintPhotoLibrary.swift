import Photos
import SwiftUI
import UIKit

// MARK: - Footprint Photo Library

enum FootprintPhotoSaveError: LocalizedError {
    case authorizationDenied
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .authorizationDenied:
            return BSLocalization.text("没有照片添加权限，请在系统设置中允许 BeforeShow 添加照片。")
        case .saveFailed:
            return BSLocalization.text("照片保存失败，请重试。")
        }
    }
}

enum FootprintShareImageExport {
    @MainActor
    static func render<Content: View>(
        _ content: Content,
        size: CGSize,
        scale: CGFloat = 1
    ) -> UIImage? {
        let renderer = ImageRenderer(
            content: content.frame(width: size.width, height: size.height)
        )
        renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
        renderer.scale = scale
        return renderer.uiImage
    }
}

enum FootprintPhotoLibrary {
    static func save(_ image: UIImage) async throws {
        let status = await authorizationStatus()
        guard status == .authorized || status == .limited else {
            throw FootprintPhotoSaveError.authorizationDenied
        }

        try await withCheckedThrowingContinuation { continuation in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }) { success, _ in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: FootprintPhotoSaveError.saveFailed)
                }
            }
        }
    }

    static func saveFile(_ url: URL, as type: PHAssetResourceType) async throws {
        let status = await authorizationStatus()
        guard status == .authorized || status == .limited else {
            throw FootprintPhotoSaveError.authorizationDenied
        }

        try await withCheckedThrowingContinuation { continuation in
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: type, fileURL: url, options: nil)
            }) { success, _ in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: FootprintPhotoSaveError.saveFailed)
                }
            }
        }
    }

    private static func authorizationStatus() async -> PHAuthorizationStatus {
        let current = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        guard current == .notDetermined else { return current }

        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                continuation.resume(returning: status)
            }
        }
    }
}
