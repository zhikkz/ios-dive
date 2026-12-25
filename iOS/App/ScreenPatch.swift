// Changed for iOS Dive. See NOTICE.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Small comparisons and the picture itself, all without the graphics chip,
/// which iOS takes away from an app that isn't in front.
enum ScreenPatch {
    /// How different one spot is, from 0 to 255.
    static func change(_ old: CGImage, _ new: CGImage, x: Double, y: Double) -> Double? {
        guard let a = patch(old, x, y), let b = patch(new, x, y) else { return nil }
        return zip(a, b).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count)
    }
    private static func patch(_ image: CGImage, _ x: Double, _ y: Double) -> [UInt8]? {
        let w = Double(image.width), h = Double(image.height), across = w * 0.14, down = h * 0.05
        let box = CGRect(x: min(max(0, x * w - across / 2), w - across), y: min(max(0, y * h - down / 2), h - down), width: across, height: down)
        guard let part = image.cropping(to: box.integral) else { return nil }
        var values = [UInt8](repeating: 0, count: 16 * 12)
        let drawn = values.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 16, height: 12, bitsPerComponent: 8, bytesPerRow: 16,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
            context.interpolationQuality = .low
            context.draw(part, in: CGRect(x: 0, y: 0, width: 16, height: 12))
            return true
        }
        return drawn ? values : nil
    }

    /// The screen in 48 by 96 grays, without the status bar.
    static func outline(_ image: CGImage) -> [UInt8] {
        let top = image.height * 7 / 100
        return grays(image, CGRect(x: 0, y: top, width: image.width, height: image.height - top), 48, 96)
    }
    /// The middle of the bar under the clock, where most apps say which page this
    /// is and a chat says with whom. Far finer than the outline, 96 by 24 grays.
    /// Only what is above `end`, a part of the height. Empty if that leaves nothing.
    static func title(_ image: CGImage, above end: Double = 1) -> [UInt8] {
        let w = Double(image.width), h = Double(image.height)
        // The bar starts higher on a screen without a notch, or on its side.
        let top = h < w * 2 ? 0.03 : 0.065, tall = min(0.075, end - top)
        return tall > 0.01 ? grays(image, CGRect(x: w * 0.2, y: h * top, width: w * 0.6, height: h * tall).integral, 96, 24) : []
    }
    private static func grays(_ image: CGImage, _ box: CGRect, _ wide: Int, _ tall: Int) -> [UInt8] {
        guard let part = image.cropping(to: box) else { return [] }
        var values = [UInt8](repeating: 0, count: wide * tall)
        let drawn = values.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
            context.interpolationQuality = .low
            context.draw(part, in: CGRect(x: 0, y: 0, width: wide, height: tall))
            return true
        }
        return drawn ? values : []
    }
    /// A blinking cursor is too small to count. A checkbox or a digit isn't.
    static func differs(_ old: [UInt8], _ new: [UInt8]) -> Bool {
        guard old.count == new.count else { return true }
        var cells = 0
        for (a, b) in zip(old, new) where abs(Int(a) - Int(b)) > 10 { cells += 1 }
        return cells >= 3
    }

    /// `cross` marks a spot, as fractions of the screen from its top left corner.
    static func photo(_ image: CGImage, tall: Int = 1024, quality: Double = 0.75, cross: CGPoint? = nil) -> (data: Data, width: Int, height: Int)? {
        let ratio = min(1, Double(tall) / Double(max(image.width, image.height)))
        let width = Int(Double(image.width) * ratio), height = Int(Double(image.height) * ratio)
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        if let cross { mark(cross, in: context, CGSize(width: width, height: height)) }
        guard let small = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, small, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(target) ? (data as Data, width, height) : nil
    }
    /// Thin, with a gap in the middle, so what is under it can still be read.
    private static func mark(_ spot: CGPoint, in context: CGContext, _ size: CGSize) {
        // Core Graphics counts from the bottom.
        let x = spot.x * size.width, y = (1 - spot.y) * size.height, long = max(size.width, size.height) * 0.018, gap = long * 0.35
        let lines = CGMutablePath()
        for (u, v) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
            lines.move(to: CGPoint(x: x + u * gap, y: y + v * gap))
            lines.addLine(to: CGPoint(x: x + u * long, y: y + v * long))
        }
        for (color, width) in [(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9), 5.0), (CGColor(red: 1, green: 0, blue: 0.1, alpha: 1), 2.5)] {
            context.addPath(lines)
            context.setStrokeColor(color)
            context.setLineWidth(width)
            context.strokePath()
        }
    }
}
