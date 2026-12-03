import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Crops exact pixel regions from a Home Screen wallpaper screenshot while preserving color fidelity.
public enum WallpaperCropper {
    /// Crops `rect` (top-left pixel coordinates) from `cgImage` and encodes lossless PNG bytes.
    ///
    /// Using `CGImage.cropping(to:)` preserves the original Display P3 / sRGB ICC color profile of the
    /// user's Home Screen screenshot so the rendered widget matches the wallpaper seamlessly.
    public static func cropPNG(from cgImage: CGImage, rect: PixelRect) throws -> Data {
        let clamped = rect.clamped(toWidth: cgImage.width, height: cgImage.height)
        guard clamped.isValid, let cropped = cgImage.cropping(to: clamped.cgRect) else {
            throw ImageProcessingError.cropFailed
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageProcessingError.pngEncodingFailed
        }
        CGImageDestinationAddImage(destination, cropped, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageProcessingError.pngEncodingFailed
        }
        return output as Data
    }

    /// Crops `rect` from raw screenshot `Data` (PNG/JPEG/HEIC) and returns lossless PNG bytes.
    public static func cropPNG(from imageData: Data, rect: PixelRect) throws -> Data {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ImageProcessingError.invalidImageData
        }
        return try cropPNG(from: cgImage, rect: rect)
    }

    /// Reads pixel dimensions of raw screenshot data without decoding the full bitmap when possible.
    public static func imageDimensions(from imageData: Data) throws -> (width: Int, height: Int) {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil) else {
            throw ImageProcessingError.invalidImageData
        }
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Int,
           let height = properties[kCGImagePropertyPixelHeight] as? Int,
           width > 0, height > 0 {
            return (width, height)
        }
        guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil),
              cgImage.width > 0, cgImage.height > 0 else {
            throw ImageProcessingError.invalidImageData
        }
        return (cgImage.width, cgImage.height)
    }
}
