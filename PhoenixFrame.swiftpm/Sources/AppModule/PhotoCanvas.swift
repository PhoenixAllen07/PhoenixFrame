import SwiftUI
import UIKit

struct PhotoCanvas: View {
    let photo: UIImage
    let viewport: CGSize
    let mode: PhotoDisplayMode
    let zoom: Double

    var body: some View {
        let size = PhotoLayout.scaled(photo.size, in: viewport, mode: mode, zoom: zoom)
        ZStack {
            Color.black
            Image(uiImage: photo)
                .resizable()
                .interpolation(.high)
                .frame(width: size.width, height: size.height)
                .frame(width: viewport.width, height: viewport.height, alignment: .center)
                .clipped()
                .accessibilityLabel("Slideshow photo")
        }
        .frame(width: viewport.width, height: viewport.height)
        .clipped()
        .allowsHitTesting(false)
    }
}
