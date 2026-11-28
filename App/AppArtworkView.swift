import SwiftUI
import UIKit

struct AppArtworkView: View {
    let image: UIImage?
    var size: CGFloat = 48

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
        .frame(width: size, height: size)
        .background(.background, in: RoundedRectangle(cornerRadius: size / 4))
        .clipShape(RoundedRectangle(cornerRadius: size / 4))
        .accessibilityHidden(true)
    }
}
