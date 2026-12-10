import Foundation
import Photos
import StealthWidgetCore

enum ScreenshotLibraryError: Error, LocalizedError, Sendable {
    case permissionDenied
    case noMatchingScreenshots

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Photos access is required for auto-scanning. Grant read access in iOS Settings → Stealth Stack → Photos, or use Manual Import."
        case .noMatchingScreenshots:
            return "No recent full-screen iPhone screenshots were found in your Photos Screenshots album."
        }
    }
}

/// Reads recent screenshots from the user's Photos `Screenshots` smart album using minimum `.readOnly` authorization.
enum ScreenshotLibraryService {
    static func currentAuthorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static func requestReadAccessIfNeeded() async -> PHAuthorizationStatus {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            return await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        return status
    }

    static func isAuthorized(_ status: PHAuthorizationStatus) -> Bool {
        status == .authorized || status == .limited
    }

    /// Returns the newest `PHAsset` local identifier matching `targetPixelSize`, without loading image bytes.
    static func newestMatchingScreenshotIdentifier(targetPixelSize: (width: Int, height: Int)?) -> String? {
        guard isAuthorized(currentAuthorizationStatus()) else { return nil }
        let assets = fetchRecentScreenshotAssets(limit: 1, targetPixelSize: targetPixelSize)
        return assets.first?.localIdentifier
    }

    /// Fetches up to `limit` newest screenshots matching `targetPixelSize` ordered newest-first.
    static func fetchRecentCandidates(
        limit: Int = 8,
        targetPixelSize: (width: Int, height: Int)?
    ) async throws -> [ScreenshotCandidate] {
        let status = await requestReadAccessIfNeeded()
        guard isAuthorized(status) else {
            throw ScreenshotLibraryError.permissionDenied
        }

        let assets = fetchRecentScreenshotAssets(limit: limit, targetPixelSize: targetPixelSize)
        guard !assets.isEmpty else {
            throw ScreenshotLibraryError.noMatchingScreenshots
        }

        var candidates: [ScreenshotCandidate] = []
        candidates.reserveCapacity(assets.count)

        for asset in assets {
            if let data = await loadFullResolutionData(for: asset) {
                candidates.append(ScreenshotCandidate(id: asset.localIdentifier, data: data))
            }
        }

        guard !candidates.isEmpty else {
            throw ScreenshotLibraryError.noMatchingScreenshots
        }
        return candidates
    }

    private static func fetchRecentScreenshotAssets(
        limit: Int,
        targetPixelSize: (width: Int, height: Int)?
    ) -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.fetchLimit = max(limit * 3, 24)

        let collections = PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum,
            subtype: .smartAlbumScreenshots,
            options: nil
        )

        let fetchResult: PHFetchResult<PHAsset> = if let screenshotsAlbum = collections.firstObject {
            PHAsset.fetchAssets(in: screenshotsAlbum, options: options)
        } else {
            // Fallback (e.g., iOS Simulator or limited album selection without Screenshots smart album).
            PHAsset.fetchAssets(with: .image, options: options)
        }

        var matched: [PHAsset] = []
        matched.reserveCapacity(limit)

        fetchResult.enumerateObjects { asset, _, stop in
            let matchesSize: Bool = if let targetPixelSize {
                asset.pixelWidth == targetPixelSize.width && asset.pixelHeight == targetPixelSize.height
            } else {
                asset.pixelHeight > asset.pixelWidth && asset.pixelWidth >= 320
            }

            if matchesSize {
                matched.append(asset)
                if matched.count >= limit {
                    stop.pointee = true
                }
            }
        }
        return matched
    }

    private static func loadFullResolutionData(for asset: PHAsset) async -> Data? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.version = .current
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false

            let lock = NSLock()
            var resumed = false

            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                guard !isDegraded else { return }

                lock.lock()
                let shouldResume = !resumed
                if shouldResume { resumed = true }
                lock.unlock()

                if shouldResume {
                    continuation.resume(returning: data)
                }
            }
        }
    }
}
