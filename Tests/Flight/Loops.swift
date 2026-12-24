import Foundation

/// Circles and darkened screens, on outlines made here. No phone or picture.
@main enum LoopChecks {
    static func screen(_ seed: Int, _ gray: Int = 200) -> [UInt8] {
        (0..<48 * 96).map { UInt8(clamping: ($0 / 48 + seed * 7) % 9 < 4 ? gray : gray / 3 + seed % 5) }
    }
    static func main() {
        typealias Mark = LoopWatch.Mark
        let list = screen(1), page = screen(4), other = screen(8)
        precondition(ScreenSigns.share(list, page) > 0.06 && ScreenSigns.share(list, list) == 0)
        // A tap that does nothing, three times.
        var watch = LoopWatch()
        precondition(watch.add([Mark(name: "tap", x: 0.5, y: 0.5)], on: list) == nil && watch.add([Mark(name: "tap", x: 0.51, y: 0.505)], on: list) == nil)
        precondition(watch.add([Mark(name: "tap", x: 0.49, y: 0.5)], on: list) == 1)
        precondition(watch.add([Mark(name: "tap", x: 0.49, y: 0.5)], on: list) == nil)
        // A plus button is pressed often, and its number changes each time.
        watch = LoopWatch()
        for count in 0..<8 {
            var stepper = list
            for cell in 0..<4 { stepper[2000 + cell] = UInt8(20 + count * 25) }
            precondition(watch.add([Mark(name: "tap", x: 0.8, y: 0.4)], on: stepper) == nil)
        }
        // So is a scroll through a long list.
        watch = LoopWatch()
        for seed in 0..<8 { precondition(watch.add([Mark(name: "scroll", detail: "down page")], on: screen(seed)) == nil) }
        // Open, back, open, back.
        watch = LoopWatch()
        let open = Mark(name: "tap", x: 0.5, y: 0.3), back = Mark(name: "press", detail: "back")
        precondition(watch.add([open], on: list) == nil && watch.add([back], on: page) == nil && watch.add([open], on: list) == nil && watch.add([back], on: page) == 2)
        // The same walk over a list opens another row each time.
        watch = LoopWatch()
        for row in 0..<5 { precondition(watch.add([Mark(name: "tap", x: 0.5, y: 0.2 + 0.1 * Double(row))], on: list) == nil && watch.add([back], on: page) == nil) }
        // Three pages round and round.
        watch = LoopWatch()
        let round = [([open], list), ([Mark(name: "tap", x: 0.1, y: 0.9)], page), ([Mark(name: "open_app", detail: "Maps")], other)]
        let found = (round + round).map { watch.add($0.0, on: $0.1) }
        precondition(found == [nil, nil, nil, nil, nil, 3])
        precondition(watch.add([], on: list) == nil && watch.add([open], on: []) == nil)

        // iOS darkens the screen behind a question.
        func dark(_ screen: [UInt8], _ by: Double) -> [UInt8] {
            var next = screen.map { UInt8(Double($0) * by) }
            for row in 40..<56 { for column in 10..<38 { next[row * 48 + column] = 245 } }
            return next
        }
        precondition(ScreenSigns.dimmed(list, dark(list, 0.8)) && ScreenSigns.dimmed(list, dark(list, 0.52)))
        precondition(!ScreenSigns.dimmed(list, list) && !ScreenSigns.dimmed(list, page) && !ScreenSigns.dimmed(list, []))
        // Text that appears in a field, or suggestions below it, isn't a question.
        var typed = list
        for cell in 900..<1100 { typed[cell] = 20 }
        precondition(!ScreenSigns.dimmed(list, typed))
        let night = [UInt8](repeating: 12, count: 48 * 96)
        precondition(ScreenSigns.dimmed(night, dark(night, 0.5)) == false || ScreenSigns.share(night, dark(night, 0.5)) > 0.12)
        films()
        print("Passed circles of one, two and three, honest repeats, and darkened screens")
    }

    /// What moves by itself, and what a step did beside it.
    static func films() {
        func paint(_ base: [UInt8], rows: Range<Int>, columns: Range<Int> = 0..<48, _ frame: Int) -> [UInt8] {
            var cells = base
            for row in rows { for column in columns { cells[row * 48 + column] = UInt8((row * 11 + frame * 40) % 250) } }
            return cells
        }
        /// The page after `seconds`, and when more than the film moved.
        func watch(_ films: inout FilmWatch, _ seconds: Double, from: Double, before: inout [UInt8], _ page: (Int) -> [UInt8]) -> [Double] {
            var times = [Double]()
            for frame in 0..<Int(seconds * 25) {
                let at = from + Double(frame) / 25, now = page(frame)
                if films.sees(before, now, at: at) { times.append(at) }
                before = now
            }
            return times
        }
        let list = screen(1)
        var films = FilmWatch(), before = list
        // A film on a third of the page is known after a good second.
        let first = watch(&films, 3, from: 10, before: &before) { paint(list, rows: 0..<32, $0) }
        precondition(!first.isEmpty && first.last! < 11.6 && films.cells[5 * 48 + 5] && !films.cells[60 * 48 + 5], "\(first.last ?? 0)")
        // A badge elsewhere counts at once, also for a picture from before it.
        var badge = list
        for cell in 0..<4 { badge[80 * 48 + 40 + cell] = 130 }
        let noted = films.cells, looked = before
        let second = watch(&films, 1, from: 13, before: &before) { paint(badge, rows: 0..<32, $0) }
        precondition(second == [13] && films.differs(looked, before, besides: noted))
        // The film alone is no news, even once it stops.
        let still = before
        precondition(!films.differs(paint(badge, rows: 0..<32, 3), before, besides: films.cells))
        let film = films.cells
        _ = watch(&films, 3, from: 14, before: &before) { _ in still }
        precondition(!films.cells.contains(true) && !films.differs(paint(badge, rows: 0..<32, 3), before, besides: film) && films.differs(paint(badge, rows: 0..<32, 3), before, besides: []))
        // Another page is seen as one, and is looked at as a whole.
        films = FilmWatch(); before = list
        _ = watch(&films, 3, from: 10, before: &before) { paint(list, rows: 0..<32, $0) }
        precondition(films.sees(before, screen(4).map { 255 - $0 }, at: 13.1) && !films.cells.contains(true))
        // A page that opens or scrolls for under a second isn't a film.
        films = FilmWatch(); before = list
        _ = watch(&films, 0.8, from: 10, before: &before) { screen($0) }
        precondition(!films.cells.contains(true))
        // A film on the whole screen leaves nothing to look at, so everything counts.
        films = FilmWatch(); before = list
        precondition(watch(&films, 3, from: 10, before: &before) { paint(list, rows: 0..<96, $0) }.count > 70)
        // A cursor blinks in a few cells, twice a second.
        films = FilmWatch(); before = list
        _ = watch(&films, 4, from: 10, before: &before) { paint(list, rows: 40..<42, columns: 10..<12, $0 / 13) }
        precondition(films.cells.count { $0 } < 40)
    }
}
