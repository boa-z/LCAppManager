import ImageIO
import LCManagerKit
import SwiftUI
import UIKit

struct AppArtworkLoader<Content: View>: View {
    let app: LCManagedApp
    @ViewBuilder let content: (UIImage?, Color?) -> Content
    @Environment(\.hostInterface) private var options
    @Environment(\.colorScheme) private var appearance
    @State private var image: UIImage?
    @State private var tint: Color?

    private var dark: Bool {
        options.darkAppIcons ?? (appearance == .dark)
    }

    var body: some View {
        content(image, options.dynamicColors ? tint : nil)
            .task(id: "\(app.version)-\(app.installationDate?.timeIntervalSince1970 ?? 0)-\(app.isLocked)-\(app.isHidden)-\(dark)-\(options.artworkRevision)") {
                await loadArtwork(dark: dark)
            }
    }

    @MainActor
    private func loadArtwork(dark: Bool) async {
        image = nil
        tint = nil
        let data = if app.isHidden {
            HostActionClient().icon(for: app, dark: dark)
        } else {
            await Task.detached(priority: .utility) { [app] in
                HostActionClient().icon(for: app, dark: dark)
            }.value
        }
        guard !Task.isCancelled, let data, let thumbnail = Self.thumbnail(data) else { return }
        image = UIImage(cgImage: thumbnail)
        tint = Self.artworkTint(thumbnail)
    }

    private static func thumbnail(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 144
        ] as CFDictionary)
    }

    private static func artworkTint(_ image: CGImage) -> Color? {
        var pixel = [UInt8](repeating: 0, count: 4)
        return pixel.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                          bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let alpha = Double(bytes[3])
            guard alpha > 0 else { return nil }
            let average = UIColor(red: Double(bytes[0]) / alpha, green: Double(bytes[1]) / alpha,
                                  blue: Double(bytes[2]) / alpha, alpha: 1)
            var hue: CGFloat = 0
            var saturation: CGFloat = 0
            var brightness: CGFloat = 0
            guard average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil) else { return nil }
            return brightness < 0.1 && saturation < 0.1
                ? Color(uiColor: .systemRed)
                : Color(hue: hue, saturation: saturation, brightness: max(brightness, 0.3))
        }
    }
}
