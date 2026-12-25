import Foundation

/// Compares outlines and titles of the screen, as `ScreenPatch` makes them.
enum ScreenSigns {
    /// How much of the screen changed, from 0 to 1.
    static func share(_ old: [UInt8], _ new: [UInt8], besides film: [Bool] = []) -> Double {
        guard !old.isEmpty, old.count == new.count else { return 1 }
        let noted = film.count == new.count
        return Double(new.indices.count { abs(Int(old[$0]) - Int(new[$0])) > 10 && !(noted && film[$0]) }) / Double(old.count)
    }
    /// Another title. A name takes several columns, a blinking cursor at most two.
    static func renamed(_ old: [UInt8], _ new: [UInt8], wide: Int = 96) -> Bool {
        guard old.count == new.count else { return true }
        var columns = Set<Int>()
        for index in new.indices where abs(Int(old[index]) - Int(new[index])) > 10 { columns.insert(index % wide) }
        return columns.count >= 3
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

/// Finds the parts of a page that move by themselves, such as a film or a
/// spinning wheel. Whether a step is over can only be seen in the rest.
struct FilmWatch {
    private static let wide = 48
    /// A bit for this quarter second and for each of the six before it.
    private var past = [UInt8](), turned = 0.0
    private(set) var cells = [Bool]()

    /// Whether more changed than what moves by itself.
    mutating func sees(_ old: [UInt8], _ new: [UInt8], at now: Double) -> Bool {
        if past.count != new.count { forget(new.count) }
        guard old.count == new.count, !new.isEmpty else { return true }
        turn(now)
        var rest = 0
        for index in new.indices where abs(Int(old[index]) - Int(new[index])) > 10 {
            past[index] |= 1
            if !cells[index] { rest += 1 }
        }
        // Another page. What moves there has to be found out again.
        if rest * 2 > new.count { forget(new.count) }
        return rest >= 3
    }
    /// How far down the screen nothing moves by itself, as a part of its height. Looks
    /// only where a title can be, and leaves a row for the edge of what moves.
    var calm: Double {
        guard cells.count >= Self.wide * 8, let row = (0..<8).first(where: { row in (10..<38).count { cells[row * Self.wide + $0] } >= 3 }) else { return 1 }
        return 0.07 + Double(max(0, row - 1)) * 0.93 / Double(cells.count / Self.wide)
    }
    /// The same rule as `ScreenPatch.differs`, without what moves by itself now
    /// or did when `film` was noted.
    func differs(_ old: [UInt8], _ new: [UInt8], besides film: [Bool]) -> Bool {
        guard old.count == new.count, cells.count == new.count else { return true }
        let noted = film.count == new.count
        var rest = 0
        for index in new.indices where abs(Int(old[index]) - Int(new[index])) > 10 && !cells[index] && !(noted && film[index]) { rest += 1 }
        return rest >= 3
    }
    private mutating func forget(_ count: Int) {
        past = [UInt8](repeating: 0, count: count)
        cells = [Bool](repeating: false, count: count)
    }
    private mutating func turn(_ now: Double) {
        let passed = (now - turned) / 0.25
        guard passed >= 1 else { return }
        let steps = passed < 7 ? Int(passed) : 7
        turned = passed < 7 ? turned + Double(steps) * 0.25 : now
        for index in past.indices { past[index] = (past[index] << steps) & 0x7F }
        // A page takes less than a second to open or to stop scrolling.
        cells = past.map { ($0 & 0x7E).nonzeroBitCount >= 4 }
        guard cells.contains(true) else { return }
        let rows = cells.count / Self.wide
        for row in 0..<rows { fill(row * Self.wide, by: 1, Self.wide) }
        for column in 0..<Self.wide { fill(column, by: Self.wide, rows) }
        // Where nearly everything moves, there is no rest to look at.
        if cells.count(where: { $0 }) * 5 > cells.count * 3 { cells = [Bool](repeating: false, count: cells.count) }
    }
    /// A film is a rectangle, but some of it may stand still for a while.
    private mutating func fill(_ start: Int, by step: Int, _ length: Int) {
        var first = -1, last = 0, count = 0
        for place in 0..<length where cells[start + place * step] {
            if first < 0 { first = place }
            last = place
            count += 1
        }
        guard first >= 0, count * 2 >= last - first + 1 else { return }
        for place in max(0, first - 1)...min(length - 1, last + 1) { cells[start + place * step] = true }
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
