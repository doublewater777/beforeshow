import ImageIO
import Photos
import SwiftUI
import UIKit

/// Shared fullscreen shell for viewing images: black backdrop, optional paging with a
/// "1 / N" counter, and a bottom slot for actions. Pages decide their own gestures
/// (usually `BSZoomableImagePage`, whose single tap dismisses).
struct BSFullscreenImageViewer<Page: View, BottomBar: View>: View {
    let pageCount: Int
    @Binding var currentIndex: Int
    @ViewBuilder let page: (Int) -> Page
    @ViewBuilder let bottomBar: () -> BottomBar

    init(
        pageCount: Int,
        currentIndex: Binding<Int>,
        @ViewBuilder page: @escaping (Int) -> Page,
        @ViewBuilder bottomBar: @escaping () -> BottomBar = { EmptyView() }
    ) {
        self.pageCount = pageCount
        _currentIndex = currentIndex
        self.page = page
        self.bottomBar = bottomBar
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if pageCount > 1 {
                TabView(selection: $currentIndex) {
                    ForEach(0..<pageCount, id: \.self) { index in
                        page(index)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea()
            } else if pageCount == 1 {
                page(0)
                    .ignoresSafeArea()
            }
        }
        .overlay(alignment: .top) {
            if pageCount > 1 {
                Text("\(currentIndex + 1) / \(pageCount)")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 18)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            bottomBar()
        }
        .preferredColorScheme(.dark)
    }
}

/// Where a fullscreen page gets its image.
enum BSFullscreenImageSource: Equatable {
    /// Show covers: remote or local, served through `ShowCoverImageCache`.
    case cover(URL)
    /// Local originals (memory photos, tickets), downsampled so a large photo
    /// never decodes at full resolution.
    case file(URL)
    case image(UIImage)
}

/// One zoomable page: loads its source off the main thread, then hands it to
/// `BSZoomableImageView`. Long press offers saving the original to Photos unless the
/// caller takes over the long press.
struct BSZoomableImagePage: View {
    let source: BSFullscreenImageSource
    var onSingleTap: (() -> Void)? = nil
    var onLongPress: (() -> Void)? = nil

    @State private var image: UIImage?
    @State private var didFail = false
    @State private var isOfferingSave = false
    @State private var isSaving = false
    @State private var toast: BSToastPayload?

    init(
        source: BSFullscreenImageSource,
        onSingleTap: (() -> Void)? = nil,
        onLongPress: (() -> Void)? = nil
    ) {
        self.source = source
        self.onSingleTap = onSingleTap
        self.onLongPress = onLongPress
        _image = State(initialValue: Self.immediateImage(for: source))
    }

    var body: some View {
        ZStack {
            if let image {
                BSZoomableImageView(
                    image: image,
                    onSingleTap: onSingleTap,
                    onLongPress: onLongPress ?? { isOfferingSave = true }
                )
            } else {
                Group {
                    if didFail {
                        Image(systemName: "photo")
                            .font(.system(size: 28))
                            .foregroundStyle(.white.opacity(0.4))
                    } else {
                        ProgressView()
                            .tint(.white)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { onSingleTap?() }
            }
        }
        .confirmationDialog("", isPresented: $isOfferingSave, titleVisibility: .hidden) {
            Button(BSLocalization.text("保存图片")) {
                Task { await save() }
            }
            .disabled(isSaving)
        }
        .bsToastOverlay($toast, bottomPadding: 36)
        .task(id: source) {
            guard image == nil else { return }
            let loaded = await Self.load(source)
            guard !Task.isCancelled else { return }
            image = loaded
            didFail = loaded == nil
        }
    }

    private func save() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await BSPhotoLibrarySaver.save(source)
            toast = BSToastPayload(tone: .success, message: BSLocalization.text("已保存到相册"))
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? BSLocalization.text("照片保存失败，请重试。")
            toast = BSToastPayload(tone: .failure, message: message)
        }
    }

    private static func immediateImage(for source: BSFullscreenImageSource) -> UIImage? {
        switch source {
        case .cover(let url): ShowCoverImageCache.shared.memoryImage(for: url)
        case .file(let url): BSLocalImageCache.shared.cachedFullscreen(for: url)
        case .image(let image): image
        }
    }

    private static func load(_ source: BSFullscreenImageSource) async -> UIImage? {
        switch source {
        case .cover(let url):
            return await ShowCoverImageCache.shared.image(from: url)
        case .file(let url):
            return await BSLocalImageCache.shared.loadFullscreen(for: url)
        case .image(let image):
            return image
        }
    }
}

/// Bounded in-memory cache of pre-decompressed local images (thumbnails & fullscreen photos)
/// so horizontal swiping and film-strip scrolling render cached frames on frame 0 with zero
/// main-thread JPEG/HEIC decoding.
final class BSLocalImageCache: @unchecked Sendable {
    static let shared = BSLocalImageCache()

    private let fullscreenCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 8
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    private let thumbnailCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 200
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()

    /// Sharp on 3x screens up to 2-3x zoom while cutting decode cost >50% vs 3000px.
    static let fullscreenMaxPixelSize = 2_048
    /// Matches 132pt @3x film-strip cells without decoding multi-megapixel originals.
    static let thumbnailMaxPixelSize = 420

    func cachedFullscreen(for url: URL) -> UIImage? {
        fullscreenCache.object(forKey: url.path as NSString)
    }

    func cachedThumbnail(for url: URL) -> UIImage? {
        thumbnailCache.object(forKey: url.path as NSString)
    }

    func loadFullscreen(for url: URL) async -> UIImage? {
        if let cached = cachedFullscreen(for: url) { return cached }
        let image = await Task.detached(priority: .userInitiated) {
            Self.downsampledImage(at: url, maxPixelSize: Self.fullscreenMaxPixelSize)
        }.value
        if let image {
            fullscreenCache.setObject(image, forKey: url.path as NSString, cost: Self.pixelCost(image))
        }
        return image
    }

    func loadThumbnail(for url: URL) async -> UIImage? {
        if let cached = cachedThumbnail(for: url) { return cached }
        let image = await Task.detached(priority: .userInitiated) {
            Self.downsampledImage(at: url, maxPixelSize: Self.thumbnailMaxPixelSize)
        }.value
        if let image {
            thumbnailCache.setObject(image, forKey: url.path as NSString, cost: Self.pixelCost(image))
        }
        return image
    }

    func prefetchFullscreen(urls: [URL]) -> Task<Void, Never> {
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            for url in urls {
                if Task.isCancelled { return }
                if self.cachedFullscreen(for: url) != nil { continue }
                if let image = Self.downsampledImage(at: url, maxPixelSize: Self.fullscreenMaxPixelSize) {
                    self.fullscreenCache.setObject(image, forKey: url.path as NSString, cost: Self.pixelCost(image))
                }
            }
        }
    }

    static func downsampledImage(at url: URL, maxPixelSize: Int) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else { return nil }
        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else { return nil }
        return UIImage(cgImage: image)
    }

    private static func pixelCost(_ image: UIImage) -> Int {
        guard let cgImage = image.cgImage else { return 0 }
        return cgImage.bytesPerRow * cgImage.height
    }
}

/// Saves what a fullscreen page shows, at full quality, to Photos.
enum BSPhotoLibrarySaver {
    static func save(_ source: BSFullscreenImageSource) async throws {
        switch source {
        case .image(let image):
            try await FootprintPhotoLibrary.save(image)
        case .file(let url):
            try await saveFile(url, as: .photo)
        case .cover(let url):
            let data: Data
            if url.isFileURL {
                data = try Data(contentsOf: url)
            } else {
                data = try await URLSession.shared.data(from: url).0
            }
            try await FootprintPhotoLibrary.save(reencoded(data))
        }
    }

    /// Hands the original file to Photos so HEIC, HDR and metadata survive; formats
    /// Photos rejects fall back to a re-encoded image.
    static func saveFile(_ url: URL, as type: PHAssetResourceType) async throws {
        do {
            try await FootprintPhotoLibrary.saveFile(url, as: type)
        } catch FootprintPhotoSaveError.saveFailed where type == .photo {
            try await FootprintPhotoLibrary.save(reencoded(Data(contentsOf: url)))
        }
    }

    /// 部分封面实为 WebP(大麦/阿里 CDN 常见),直接交给 Photos 会报
    /// PHPhotosErrorDomain 3302;先重编码成 JPEG 再保存。
    private static func reencoded(_ data: Data) throws -> UIImage {
        guard let decoded = UIImage(data: data),
              let jpegData = decoded.jpegData(compressionQuality: 0.95),
              let image = UIImage(data: jpegData) else {
            throw FootprintPhotoSaveError.saveFailed
        }
        return image
    }
}

/// One image, fullscreen and zoomable, nothing else on screen; a single tap closes it.
struct BSSingleImageViewer: View {
    let source: BSFullscreenImageSource

    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    var body: some View {
        BSFullscreenImageViewer(pageCount: 1, currentIndex: $page) { _ in
            BSZoomableImagePage(source: source, onSingleTap: { dismiss() }).bsMaskUserContent()
        }
    }
}
