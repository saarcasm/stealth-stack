import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageProcessingError: Error, LocalizedError, Sendable {
    case invalidImageData
    case unsupportedDimensions
    case cropFailed
    case pngEncodingFailed

    public var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "Could not decode image data."
        case .unsupportedDimensions:
            return "Image dimensions are invalid or too small."
        case .cropFailed:
            return "Could not crop the target region from the wallpaper."
        case .pngEncodingFailed:
            return "Could not encode cropped wallpaper slice as PNG."
        }
    }
}

/// Top-left-origin RGBA8 pixel buffer normalized to sRGB for deterministic color analysis and cropping.
public struct ImageBuffer: Sendable {
    public let width: Int
    public let height: Int
    /// Row-major RGBA bytes (`width * height * 4`), where `(0, 0)` is the top-left pixel.
    public let pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) throws {
        guard width > 0, height > 0, pixels.count == width * height * 4 else {
            throw ImageProcessingError.unsupportedDimensions
        }
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// Decodes a `CGImage` into a normalized sRGB top-left-origin RGBA8 buffer.
    public init(cgImage: CGImage) throws {
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0 else {
            throw ImageProcessingError.unsupportedDimensions
        }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bytesPerRow = w * 4
        var buffer = [UInt8](repeating: 0, count: h * bytesPerRow)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        let drew = buffer.withUnsafeMutableBytes { ptr -> Bool in
            guard let baseAddress = ptr.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            context.interpolationQuality = .none
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drew else {
            throw ImageProcessingError.invalidImageData
        }
        self.width = w
        self.height = h
        self.pixels = buffer
    }

    /// Decodes raw image file bytes (PNG, JPEG, HEIC, etc.) into an `ImageBuffer`.
    public init(data: Data) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ImageProcessingError.invalidImageData
        }
        try self.init(cgImage: cgImage)
    }

    /// Reads normalized RGB components in `0.0 ... 1.0` at `(x, y)` (top-left origin).
    @inlinable
    public func rgb(x: Int, y: Int) -> (r: Double, g: Double, b: Double) {
        let idx = (y * width + x) * 4
        return (
            Double(pixels[idx]) / 255.0,
            Double(pixels[idx + 1]) / 255.0,
            Double(pixels[idx + 2]) / 255.0
        )
    }

    /// Reconstructs a `CGImage` from this RGBA buffer.
    public func makeCGImage() -> CGImage? {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let data = Data(pixels)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    /// Encodes the buffer as lossless PNG `Data`.
    public func pngData() throws -> Data {
        guard let cgImage = makeCGImage() else {
            throw ImageProcessingError.pngEncodingFailed
        }
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageProcessingError.pngEncodingFailed
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageProcessingError.pngEncodingFailed
        }
        return mutableData as Data
    }
}
