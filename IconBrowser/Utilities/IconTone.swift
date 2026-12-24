import SwiftUI
import AppKit

/// Measured tones of standard icon thumbnails, shared by the grid tiles, their context menus
/// and the detail sheet, so an icon is only measured once and doesn't flicker when it scrolls
/// back into view.
@MainActor
enum IconToneCache {
    static var tones: [URL: IconTone] = [:]
}

/// Whether an icon's visible pixels are mostly light or mostly dark.
///
/// The sources don't agree on what "Light" and "Dark" mean (selfh.st's "light" is a light icon
/// for dark backgrounds, other sources use it the other way around), so the background is chosen
/// by measuring the icon itself instead of trusting the variant name.
enum IconTone {
    case light, dark

    /// A background the icon stands out against.
    var contrastingBackground: Color {
        switch self {
        case .light: return .black
        case .dark: return .white
        }
    }

    /// The appearance that gives the icon a contrasting window background.
    var contrastingColorScheme: ColorScheme {
        switch self {
        case .light: return .dark
        case .dark: return .light
        }
    }

    /// Measures the alpha-weighted average luminance of the image's visible pixels.
    /// Returns `nil` when the image has no visible pixels or brings its own opaque background,
    /// because then the surrounding background doesn't affect how well it reads.
    static func analyze(_ image: NSImage) -> IconTone? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }

        // A small sample is plenty to judge overall brightness and keeps this cheap.
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        var weightedLuminance = 0.0
        var totalAlpha = 0.0
        var opaquePixels = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha > 0.05 else { continue }
            // Undo the premultiplication to get the pixel's real colour.
            let red = Double(pixels[index]) / 255 / alpha
            let green = Double(pixels[index + 1]) / 255 / alpha
            let blue = Double(pixels[index + 2]) / 255 / alpha
            let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
            weightedLuminance += luminance * alpha
            totalAlpha += alpha
            if alpha > 0.95 { opaquePixels += 1 }
        }

        guard totalAlpha > 0 else { return nil }
        // Fills (nearly) the whole square: the icon has its own background.
        if Double(opaquePixels) > Double(side * side) * 0.9 { return nil }

        return weightedLuminance / totalAlpha >= 0.5 ? .light : .dark
    }
}
