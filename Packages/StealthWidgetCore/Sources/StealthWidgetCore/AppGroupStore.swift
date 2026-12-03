import Foundation

/// Persists slot configurations, full clean wallpaper data, and pre-cropped slot PNG slices
/// inside an App Group directory shared between the companion app and the WidgetKit extension.
public final class AppGroupStore: @unchecked Sendable {
    public let containerURL: URL
    public let isUsingSharedAppGroup: Bool
    private let fileManager: FileManager
    private let lock = NSLock()

    /// Creates a store backed by the system App Group container, falling back to `fallbackDirectory`
    /// (useful for unit tests or SwiftUI previews without entitlements).
    public init(
        appGroupIdentifier: String = StealthWidgetConstants.appGroupIdentifier,
        fallbackDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            self.containerURL = groupURL
            self.isUsingSharedAppGroup = true
        } else if let fallbackDirectory {
            self.containerURL = fallbackDirectory
            self.isUsingSharedAppGroup = false
        } else {
            self.containerURL = fileManager.temporaryDirectory.appendingPathComponent("StealthStackFallback", isDirectory: true)
            self.isUsingSharedAppGroup = false
        }
        try? fileManager.createDirectory(at: containerURL, withIntermediateDirectories: true)
    }

    /// Creates a store explicitly rooted at a specific directory (ideal for tests).
    public init(directoryURL: URL, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.containerURL = directoryURL
        self.isUsingSharedAppGroup = false
        try? fileManager.createDirectory(at: containerURL, withIntermediateDirectories: true)
    }

    private var manifestURL: URL {
        containerURL.appendingPathComponent("manifest.json")
    }

    public var cleanWallpaperURL: URL {
        containerURL.appendingPathComponent("clean_wallpaper.png")
    }

    public func sliceURL(for slot: WidgetSlot) -> URL {
        containerURL.appendingPathComponent("slice_\(slot.rawValue).png")
    }

    // MARK: - Manifest

    public func loadManifest() -> StealthStoreManifest {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: manifestURL) else {
            return StealthStoreManifest()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(StealthStoreManifest.self, from: data)) ?? StealthStoreManifest()
    }

    public func saveManifest(_ manifest: StealthStoreManifest) throws {
        lock.lock()
        defer { lock.unlock() }
        try fileManager.createDirectory(at: containerURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(manifest)
        try data.write(to: manifestURL, options: .atomic)
    }

    public func configuration(for slot: WidgetSlot) -> SlotConfiguration {
        loadManifest().configuration(for: slot)
    }

    public func updateConfiguration(_ configuration: SlotConfiguration) throws {
        var manifest = loadManifest()
        var updated = configuration
        updated.updatedAt = Date()
        manifest.slots[configuration.slot] = updated
        try saveManifest(manifest)
    }

    // MARK: - Wallpaper & Cropped Slot Slices

    /// Stores the clean empty Home Screen wallpaper screenshot and updates wallpaper dimensions.
    public func saveCleanWallpaper(_ imageData: Data) throws -> (width: Int, height: Int) {
        let dims = try WallpaperCropper.imageDimensions(from: imageData)
        lock.lock()
        try fileManager.createDirectory(at: containerURL, withIntermediateDirectories: true)
        try imageData.write(to: cleanWallpaperURL, options: .atomic)
        lock.unlock()

        var manifest = loadManifest()
        manifest.hasCleanWallpaper = true
        manifest.wallpaperWidth = dims.width
        manifest.wallpaperHeight = dims.height
        try saveManifest(manifest)
        return dims
    }

    public func loadCleanWallpaperData() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return try? Data(contentsOf: cleanWallpaperURL)
    }

    /// Crops the exact slice for `configuration` from the stored clean wallpaper and saves it for WidgetKit.
    @discardableResult
    public func regenerateSlice(for configuration: SlotConfiguration) throws -> Data {
        guard let wallpaperData = loadCleanWallpaperData() else {
            throw ImageProcessingError.invalidImageData
        }
        guard let rect = configuration.effectiveRect else {
            throw ImageProcessingError.cropFailed
        }
        let pngBytes = try WallpaperCropper.cropPNG(from: wallpaperData, rect: rect)
        lock.lock()
        try fileManager.createDirectory(at: containerURL, withIntermediateDirectories: true)
        try pngBytes.write(to: sliceURL(for: configuration.slot), options: .atomic)
        lock.unlock()
        try updateConfiguration(configuration)
        return pngBytes
    }

    public func loadSliceData(for slot: WidgetSlot) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return try? Data(contentsOf: sliceURL(for: slot))
    }

    public func removeSlice(for slot: WidgetSlot) {
        lock.lock()
        try? fileManager.removeItem(at: sliceURL(for: slot))
        lock.unlock()
    }
}
