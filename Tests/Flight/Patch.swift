import CoreGraphics
import CoreText
import Foundation

/// Text must not go to another chat than the one it was written for, and two short
/// chats differ in little more than the name on top. These are drawn like on a phone.
@main enum Patch {
    struct Look {
        var name = "Anna", size = 17.0, lines = ["See you at eight?"], dark = false, cursor = false, notch = true
    }
    static func draw(_ look: Look) -> CGImage {
        let scale = look.notch ? 3.0 : 2.0, wide = look.notch ? 402.0 : 375.0, tall = look.notch ? 874.0 : 667.0
        let context = CGContext(data: nil, width: Int(wide * scale), height: Int(tall * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        let paper = look.dark ? 0.0 : 1.0, ink = 1 - paper
        // From the top left corner, in points.
        func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ gray: Double, round: Double = 0) {
            context.setFillColor(CGColor(gray: CGFloat(gray), alpha: 1))
            context.addPath(CGPath(roundedRect: CGRect(x: x, y: tall - y - height, width: width, height: height),
                                   cornerWidth: CGFloat(round), cornerHeight: CGFloat(round), transform: nil))
            context.fillPath()
        }
        /// In the middle without an `x`. Returns how wide it is.
        @discardableResult func write(_ text: String, _ size: Double, x: Double? = nil, base: Double, _ gray: Double, hidden: Bool = false) -> Double {
            let font = CTFontCreateUIFontForLanguage(.system, CGFloat(size), nil)!
            let words = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: CGFloat(gray), alpha: 1),
            ])
            let line = CTLineCreateWithAttributedString(words as CFAttributedString), width = Double(CTLineGetTypographicBounds(line, nil, nil, nil))
            if hidden { return width }
            context.textPosition = CGPoint(x: x ?? (wide - width) / 2, y: tall - base)
            CTLineDraw(line, context)
            return width
        }
        box(0, 0, wide, tall, paper)
        let bar = look.notch ? 106.0 : 64.0, keys = tall - 292
        box(0, 0, wide, bar, look.dark ? 0.1 : 0.96)
        // Small under a face, as in Messages, or in the bar, as in most others.
        if look.size < 14 { box(wide / 2 - 18, 52, 36, 36, 0.6, round: 18) }
        write(look.name, look.size, base: look.notch ? (look.size < 14 ? 100 : 84) : 48, ink)
        if look.cursor { box(120, look.notch ? 67 : 31, 2, 22, 0.45) }
        var y = bar + 10
        for (index, line) in look.lines.enumerated() {
            let width = write(line, 16, base: 0, 0, hidden: true) + 26, x = index % 2 == 0 ? 14 : wide - 14 - width
            box(x, y, width, 35, index % 2 == 0 ? (look.dark ? 0.16 : 0.91) : 0.45, round: 17)
            write(line, 16, x: x + 13, base: y + 23, index % 2 == 0 ? ink : 1)
            y += 41
        }
        box(48, keys - 42, 300, 34, look.dark ? 0.12 : 0.9, round: 17)
        if look.cursor { box(62, keys - 36, 2, 22, 0.45) }
        box(0, keys, wide, 292, look.dark ? 0.16 : 0.83)
        return context.makeImage()!
    }
    static func renamed(_ old: Look, _ new: Look, above end: Double = 1) -> Bool {
        ScreenSigns.renamed(ScreenPatch.title(draw(old), above: end), ScreenPatch.title(draw(new), above: end))
    }
    static func share(_ old: Look, _ new: Look) -> Double { ScreenSigns.share(ScreenPatch.outline(draw(old)), ScreenPatch.outline(draw(new))) }

    static func main() {
        var failed = [String](), count = 0
        func check(_ ok: Bool, _ what: String) { count += 1; if !ok { failed.append(what) } }
        let names = ["Anna", "Boss", "Tom", "妈妈", "爸爸", "王伟", "产品讨论组"]
        for (size, notch) in [(17.0, true), (11, true), (17, false)] {
            for dark in [false, true] {
                let base = Look(size: size, dark: dark, notch: notch), place = "\(size) \(notch) \(dark)"
                func called(_ name: String) -> Look { var look = base; look.name = name; return look }
                precondition(ScreenPatch.title(draw(base)).count == 96 * 24)
                check(!renamed(base, base), "the same name, \(place)")
                for (index, name) in names.enumerated() {
                    for other in names[(index + 1)...] { check(renamed(called(name), called(other)), "\(name) and \(other), \(place)") }
                }
                // Something moves right under the bar, so only what is above it counts.
                if size > 14 { check(renamed(called("Anna"), called("Boss"), above: 0.109), "a name above a film, \(place)") }
                check(ScreenPatch.title(draw(base), above: 0.03).isEmpty, "nothing is left, \(place)")
                // It comes and goes twice a second in a search field on top, and in the one below.
                var blink = base
                blink.cursor = true
                check(!renamed(base, blink), "a cursor in the title, \(place)")
                check(share(base, blink) < 0.03, "a cursor on the page, \(place)")
                // New messages under the same name. Two short ones are about 2% of the page,
                // and it is still the same chat, so only many of them count as a change.
                var longer = base
                longer.lines = ["See you at eight?", "Yes!", "I can bring drinks", "Great, see you there then", "Anna asks for the address", "It is the house on the corner", "Thanks, on my way"]
                check(!renamed(base, longer), "new messages in the title, \(place)")
                check(share(base, longer) > 0.03, "six new messages on the page, \(place)")
                // So alike that either answer will do. Only for the log.
                print(place, "Anna/Anne \(renamed(called("Anna"), called("Anne")))", "王伟/王磊 \(renamed(called("王伟"), called("王磊")))",
                      String(format: "six messages %.3f, name alone %.4f", share(base, longer), share(base, called("Boss"))))
            }
        }
        fflush(stdout)
        guard failed.isEmpty else { fatalError("Failed: " + failed.joined(separator: "; ")) }
        print("Passed \(count) comparisons of drawn chats.")
    }
}
