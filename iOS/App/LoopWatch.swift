import Foundation

/// Compares outlines of the screen, as `ScreenPatch.outline` makes them.
enum ScreenSigns {
    /// How much of the screen changed, from 0 to 1.
    static func share(_ old: [UInt8], _ new: [UInt8]) -> Double {
        guard !old.isEmpty, old.count == new.count else { return 1 }
        return Double(zip(old, new).count { abs(Int($0) - Int($1)) > 10 }) / Double(old.count)
    }
    /// The system asks something: it darkens the whole screen behind its
    /// question. A page that only shows something else has brighter parts too.
    static func dimmed(_ old: [UInt8], _ new: [UInt8]) -> Bool {
        guard !old.isEmpty, old.count == new.count else { return false }
        let bright = zip(old, new).filter { $0.0 > 48 }
        // Black screens have too little to darken, so any big change counts there.
        guard bright.count * 8 >= old.count else { return share(old, new) > 0.12 }
        return bright.count { Int($0.1) < Int($0.0) - 8 && Int($0.1) * 5 > Int($0.0) * 2 } * 10 >= bright.count * 7
    }
}

/// Notices when a model goes in circles: the same steps again, on screens that
/// look the same. It never stops anything. The model is told, and thinks once.
struct LoopWatch {
    struct Mark: Equatable {
        let name: String
        var x = 0.0, y = 0.0
        /// What was typed, opened or pressed.
        var detail = ""
        /// Two taps on one button are never on exactly the same spot.
        func near(_ other: Self) -> Bool {
            name == other.name && detail == other.detail && abs(x - other.x) < 0.03 && abs(y - other.y) < 0.02
        }
    }
    private var turns = [(marks: [Mark], screen: [UInt8])]()

    /// The steps of one answer and the screen they were chosen on. Returns how
    /// many answers make up the circle, once there is one.
    mutating func add(_ marks: [Mark], on screen: [UInt8]) -> Int? {
        guard !marks.isEmpty, !screen.isEmpty else { return nil }
        turns.append((marks, screen))
        if turns.count > 12 { turns.removeFirst(6) }
        // One step again and again can be right, such as a scroll or a plus
        // button, as long as something moves. Going back and forth can't.
        if same(1, times: 3, within: 0.0005) { turns = []; return 1 }
        for length in 2...3 where same(length, times: 2, within: 0.06) && varied(length) { turns = []; return length }
        return nil
    }
    private func varied(_ length: Int) -> Bool {
        let last = turns.suffix(length)
        return last.dropFirst().contains { !matches($0.marks, last.first!.marks) }
    }
    private func matches(_ one: [Mark], _ two: [Mark]) -> Bool {
        one.count == two.count && zip(one, two).allSatisfy { $0.near($1) }
    }
    private func same(_ length: Int, times: Int, within limit: Double) -> Bool {
        guard turns.count >= length * times else { return false }
        return turns.indices.suffix(length * (times - 1)).allSatisfy { index in
            let now = turns[index], before = turns[index - length]
            return matches(now.marks, before.marks) && ScreenSigns.share(before.screen, now.screen) < limit
        }
    }
}
