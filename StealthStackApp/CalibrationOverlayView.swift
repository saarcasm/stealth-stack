import StealthWidgetCore
import SwiftUI

/// Displays the imported Home Screen wallpaper with the mapped Medium widget cutout overlaid in real time
/// so the user can visually verify that the masked area blends seamlessly into the background.
struct CalibrationOverlayView: View {
    let wallpaperImage: UIImage?
    let sliceImage: UIImage?
    let configuration: SlotConfiguration
    let showGuideOutline: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))

            if let wallpaperImage {
                GeometryReader { geo in
                    let imgW = max(1, wallpaperImage.size.width * wallpaperImage.scale)
                    let imgH = max(1, wallpaperImage.size.height * wallpaperImage.scale)
                    let fitScale = min(geo.size.width / imgW, geo.size.height / imgH)
                    let drawW = imgW * fitScale
                    let drawH = imgH * fitScale
                    let originX = (geo.size.width - drawW) / 2
                    let originY = (geo.size.height - drawH) / 2

                    ZStack(alignment: .topLeading) {
                        Image(uiImage: wallpaperImage)
                            .resizable()
                            .frame(width: drawW, height: drawH)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)

                        if let rect = configuration.effectiveRect {
                            let scaledX = originX + CGFloat(rect.x) * fitScale
                            let scaledY = originY + CGFloat(rect.y) * fitScale
                            let scaledW = CGFloat(rect.width) * fitScale
                            let scaledH = CGFloat(rect.height) * fitScale
                            let scaledRadius = CGFloat(configuration.cornerRadiusPixels) * fitScale
                            let widgetShape = RoundedRectangle(cornerRadius: scaledRadius, style: .continuous)

                            Group {
                                if configuration.mode == .calibration {
                                    VStack(spacing: 0) {
                                        HStack(spacing: 0) {
                                            Color(.sRGB, red: 1, green: 0, blue: 1, opacity: 0.9)
                                            Color(.sRGB, red: 0, green: 1, blue: 1, opacity: 0.9)
                                        }
                                        HStack(spacing: 0) {
                                            Color(.sRGB, red: 1, green: 1, blue: 0, opacity: 0.9)
                                            Color(.sRGB, red: 0, green: 1, blue: 0, opacity: 0.9)
                                        }
                                    }
                                    .clipShape(widgetShape)
                                } else if let sliceImage {
                                    Image(uiImage: sliceImage)
                                        .resizable()
                                        .clipShape(widgetShape)
                                }
                            }
                            .frame(width: scaledW, height: scaledH)
                            .overlay {
                                if showGuideOutline {
                                    widgetShape
                                        .strokeBorder(
                                            style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                                        )
                                        .foregroundStyle(
                                            configuration.mode == .calibration ? Color.white : Color.cyan.opacity(0.85)
                                        )
                                }
                            }
                            .offset(x: scaledX, y: scaledY)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                }
                .padding(12)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "iphone.gen3")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No Wallpaper Screenshot Yet")
                        .font(.headline)
                    Text("Swipe to an empty Home Screen page in jiggle mode, take a screenshot, and import it below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
                .padding(.vertical, 36)
            }
        }
        .frame(height: 360)
    }
}
