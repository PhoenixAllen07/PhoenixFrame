import Foundation

enum PhotoDisplayMode: String, CaseIterable, Identifiable {
    case smart, fit, fill, stretch
    var id: String { rawValue }
    var title: String {
        switch self {
        case .smart: return "Smart scale"
        case .fit: return "Fit (entire photo)"
        case .fill: return "Fill (full screen)"
        case .stretch: return "Stretch (full screen)"
        }
    }
}

enum PhotoLayout {
    // Smart interpolates between fit and fill; only stretch changes aspect ratio.
    static func scaled(_ image: CGSize, in viewport: CGSize,
                       mode: PhotoDisplayMode, zoom: Double = 0.6) -> CGSize {
        guard image.width.isFinite, image.height.isFinite,
              viewport.width.isFinite, viewport.height.isFinite,
              image.width > 0, image.height > 0,
              viewport.width > 0, viewport.height > 0 else { return .zero }
        if mode == .stretch { return viewport }
        let x = viewport.width / image.width
        let y = viewport.height / image.height
        let fit = min(x, y)
        let fill = max(x, y)
        let scale: CGFloat
        switch mode {
        case .fit: scale = fit
        case .fill: scale = fill
        case .smart:
            let amount = CGFloat(zoom.isFinite ? min(max(zoom, 0), 1) : 0.6)
            scale = fit + (fill - fit) * amount
        case .stretch: return viewport
        }
        return CGSize(width: image.width * scale, height: image.height * scale)
    }

    // The rendered image is centered and clipped by PhotoCanvas. Overlay
    // coordinates must use only the intersection with that viewport.
    static func visibleRect(_ image: CGSize, in viewport: CGSize,
                            mode: PhotoDisplayMode, zoom: Double = 0.6) -> CGRect {
        let rendered = scaled(image, in: viewport, mode: mode, zoom: zoom)
        guard rendered.width.isFinite, rendered.height.isFinite,
              rendered.width > 0, rendered.height > 0 else { return .zero }
        let width = min(rendered.width, viewport.width)
        let height = min(rendered.height, viewport.height)
        return CGRect(x: (viewport.width - width) / 2,
                      y: (viewport.height - height) / 2,
                      width: width, height: height)
    }

}
