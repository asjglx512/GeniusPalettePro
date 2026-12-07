import SwiftUI

enum Imaging {
    /// CIE xy chromaticity -> sRGB at full brightness, so dark filters (e.g. deep blue) still show their hue.
    static func xyToRGB(x: Double, y: Double) -> (Double, Double, Double) {
        guard y > 0 else { return (1, 1, 1) }
        let X = x / y, Y = 1.0, Z = (1 - x - y) / y
        var r = 3.2406 * X - 1.5372 * Y - 0.4986 * Z
        var g = -0.9689 * X + 1.8758 * Y + 0.0415 * Z
        var b = 0.0557 * X - 0.2040 * Y + 1.0570 * Z
        r = max(r, 0); g = max(g, 0); b = max(b, 0)
        let m = max(r, g, b)
        if m > 0 { r /= m; g /= m; b /= m }
        func gamma(_ c: Double) -> Double { c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055 }
        return (gamma(r), gamma(g), gamma(b))
    }

    /// Downscales to keep memory small (some GDTF thumbnails are ~1 MB).
    static func image(from data: Data, maxSide: CGFloat = 96) -> PlatformImage? {
        #if canImport(AppKit)
        guard let src = NSImage(data: data), src.size.width > 0, src.size.height > 0 else { return nil }
        let scale = min(1, maxSide / max(src.size.width, src.size.height))
        let size = NSSize(width: src.size.width * scale, height: src.size.height * scale)
        let out = NSImage(size: size)
        out.lockFocus()
        src.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        out.unlockFocus()
        return out
        #else
        guard let src = UIImage(data: data), src.size.width > 0, src.size.height > 0 else { return nil }
        let scale = min(1, maxSide / max(src.size.width, src.size.height))
        let size = CGSize(width: src.size.width * scale, height: src.size.height * scale)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 2
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in src.draw(in: CGRect(origin: .zero, size: size)) }
        #endif
    }
}
