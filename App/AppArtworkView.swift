import ImageIO
import LCManagerKit
import SwiftUI
import UIKit

struct AppArtworkView: View {
    let app: LCManagedApp
    @Environment(\.colorScheme) private var appearance
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "app.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: 48, height: 48)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
        .task(id: "\(app.version)-\(appearance == .dark)") {
            let dark = appearance == .dark
            let data = await Task.detached(priority: .utility) { [app] in
                HostActionClient().icon(for: app, dark: dark)
            }.value
            guard !Task.isCancelled else { return }
            image = data.flatMap(Self.thumbnail)
        }
    }

    private static func thumbnail(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 144
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
