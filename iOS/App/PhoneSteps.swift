// Changed for iOS Dive. See NOTICE.
import CoreGraphics
import Foundation

/// What every way to run the phone has in common once a step is chosen, whether
/// by our own loop or by an agent elsewhere: doing it, not doing it when the
/// screen has moved on, waiting until the screen rests, and the next picture.
@MainActor class PhoneSteps {
    var valid: (() -> Bool)?
    var clear: (() -> Bool)?
    var perform: ((Gesture) async throws -> Bool)?
    var onConnected: (() async throws -> Void)?
    var onAnswer: ((String) -> Void)?
    var onAsk: ((OwnerAsk) async -> Bool)?
    var onAsked: ((OwnerAsk) -> Void)?
    var onStep: ((SessionStep) -> Void)?
    var onFrame: (() -> Void)?
    var onError: ((FlightFault?) -> Void)?
    var onHangup: (() -> Void)?
    var onTrouble: ((String) -> Void)?
    var onTalk: (() -> Void)?
    var reading: (() -> Reading?)?

    var counters = [String: Int]()
    var capture: PhoneCapture?
    var active = false
    var now: Double { LinkBox.clock }
    var alive: Bool { active && valid?() == true }
    var asked: (id: UUID, yes: Bool?)?

    /// The app or screen in front, as FlightLive counts them.
    var view: UInt64 = 0
    var shown: (image: CGImage, view: UInt64, size: (Double, Double))?
    /// Where a tap was just turned down because the screen changed there.
    var excused: (x: Double, y: Double, at: Double)?
    /// Something was just typed, so a keyboard most likely covers the lower half.
    var typed = false
    /// When anything changed, and when more did than what moves by itself.
    var changedAt = 0.0, restAt = 0.0, seenAt = 0.0, seen = [UInt8]()
    var films = FilmWatch()
    /// Tests with a slow camera wait longer.
    var slack = 1.0

    func changeView(_ revision: UInt64, after time: Double) {
        if revision != view { typed = false }
        view = revision
    }
    func fence() {}
    func answer(_ id: UUID, _ yes: Bool) {
        guard asked?.id == id, asked?.yes == nil else { return }
        asked?.yes = yes
    }
    func forget() { shown = nil; excused = nil }
    /// Waits while something else comes first, such as the owner talking.
    func held() async {}

    // MARK: Steps

    /// Does one step on the phone. `moved` is when it was sent, and `jumped`
    /// that it opens another page. The note is for whoever chose it.
    func take(_ move: PhoneMove, name: String, first: Bool = true, moved: inout Double, jumped: inout Bool) async -> (ok: Bool, note: String) {
        switch move {
        case .tap(let x, let y):
            if let why = outdated(x, y, first: first) { counters["moved", default: 0] += 1; return (false, why) }
            moved = now
            return await deliver([.tap(x, y)]) ? (true, "") : (false, "The tap didn't arrive.")
        case .hold(let x, let y, let seconds):
            if let why = outdated(x, y, first: first) { counters["moved", default: 0] += 1; return (false, why) }
            moved = now
            return await deliver([.hold(x, y, seconds)]) ? (true, "") : (false, "It didn't arrive.")
        case .taps(let points):
            for (index, point) in points.enumerated() {
                await held()
                if let why = outdated(point.x, point.y, first: first && index == 0) {
                    counters["moved", default: 0] += 1
                    return (false, index == 0 ? why : "Only the first \(index) taps were done. " + why)
                }
                moved = now
                guard await deliver([.tap(point.x, point.y)]) else { return (false, "Only the first \(index) taps arrived.") }
            }
            return (true, "")
        case .gestures(let gestures):
            var at = now
            if gestures.contains(where: \.navigation) { jumped = true }
            if let paste = gestures.firstIndex(where: \.pastes) {
                let before = seen
                guard await deliver(Array(gestures[...paste]), each: { at = $0 }) else { moved = at; return (false, "It didn't arrive.") }
                await settle(since: at, least: 0.25, most: 1)
                moved = at
                // iOS may ask first. Return would then go to the question instead of the text.
                if ScreenSigns.dimmed(before, seen) {
                    counters["paste-asked", default: 0] += 1
                    return (false, "The phone seems to ask whether to allow pasting. If so, tap Allow Paste (允许粘贴) and check the text\(paste + 1 < gestures.count ? ", then press Return" : "").")
                }
                let ok = await deliver(Array(gestures[(paste + 1)...])) { at = $0 }
                moved = at
                return ok ? (true, "The text was pasted. Check that it is there.") : (false, "The text was pasted, but Return didn't arrive.")
            }
            let ok = await deliver(gestures) { at = $0 }
            moved = at
            return ok ? (true, "") : (false, name == "open_app" ? "No app opened under that name. Try search." : "It didn't arrive.")
        default: return (false, "There is no such tool.")
        }
    }

    func deliver(_ gestures: [Gesture], each: (Double) -> Void = { _ in }) async -> Bool {
        for gesture in gestures {
            // Nothing was sent yet, so waiting for a repair is safe.
            if !gesture.navigation {
                let limit = now + 6
                while alive, clear?() == false, now < limit, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(60)) }
            }
            each(now)
            guard gesture.valid, alive, !Task.isCancelled, let perform else { return false }
            guard (try? await perform(gesture)) == true else { counters["undelivered", default: 0] += 1; return false }
            switch gesture {
            case .text(let words), .paste(let words): typed = !words.hasSuffix("\n")
            case Gesture.back: typed = false
            case .drag, .erase: break
            default: typed = false
            }
        }
        return true
    }

    /// A tap was chosen on one picture. If that part of the screen looks
    /// different now, the tap would land on something else.
    func outdated(_ x: Double, _ y: Double, first: Bool) -> String? {
        guard let shown, let current = capture?.latestFrame else { return "There is no picture of the screen yet." }
        if shown.view != view { return "Another app or page came to the front. Look at the new screen." }
        // Something that keeps moving can't block the same tap twice.
        if let spot = excused, abs(spot.x - x) < 0.06, abs(spot.y - y) < 0.06, now - spot.at < 90 { excused = nil; return nil }
        // A pressed key lights up for a moment, so later taps allow for more.
        guard let change = ScreenPatch.change(shown.image, current, x: x, y: y), change > (first ? 34 : 70) else { return nil }
        excused = (x, y, now)
        return "The screen changed there before the tap. Look at the new screen."
    }

    /// The owner's answer to a question on the phone. Nil if they gave none in time.
    func consent(_ question: String, within seconds: Double = 90) async -> Bool? {
        let request = OwnerAsk(["text": question])
        asked = (request.id, nil)
        defer { asked = nil; onAsked?(request) }
        guard await onAsk?(request) == true else { return nil }
        let end = now + seconds
        while asked?.yes == nil, now < end, active, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(40)) }
        return active ? asked?.yes : nil
    }

    // MARK: Screen

    func follow() async {
        guard let capture, capture.lastFrameAt != seenAt, let image = capture.latestFrame else { return }
        let at = capture.lastFrameAt, before = seen
        seenAt = at
        let next = await Task.detached(priority: .userInitiated) { ScreenPatch.outline(image) }.value
        guard !next.isEmpty else { return }
        // The screen arrives, even while nobody asks for anything.
        onFrame?()
        // iOS draws a pulsing dot while the screen is shared, so a new frame alone says nothing.
        if films.sees(before, next, at: at) { restAt = at }
        if ScreenPatch.differs(before, next) { changedAt = at; seen = next }
    }
    /// False if the screen still moved when the time was up.
    @discardableResult func settle(since: Double, least: Double, most: Double, rest: Double = 0.12) async -> Bool {
        while active, !Task.isCancelled {
            let spent = now - since
            if spent >= most * slack { return now - restAt >= rest }
            // A frame from before the step says nothing about after it.
            let still = now - restAt >= rest && seenAt > since
            // Nothing moved at all: it may only be slow to start.
            if spent >= least, still, restAt >= since || spent >= least + 0.25 { return true }
            try? await Task.sleep(for: .milliseconds(12))
        }
        return true
    }
    /// A finger that lands on an open keyboard scrolls nothing. A busy app may follow
    /// late, so only a picture from a while after can tell. Without one, it moved.
    func still(like before: [UInt8]) async -> Bool {
        let lifted = now
        while active, !Task.isCancelled, seenAt < lifted + 0.3, now < lifted + 0.6 {
            if ScreenSigns.share(before, seen) >= 0.03 { return false }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return active && !Task.isCancelled && seenAt >= lifted + 0.3 && ScreenSigns.share(before, seen) < 0.03
    }
    /// Waits for a loading page to show something new.
    func change(within seconds: Double) async {
        let start = now
        while active, !Task.isCancelled, now - start < seconds {
            if restAt > start { await settle(since: restAt, least: 0.15, most: 1); return }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }
    /// The newest screen and what to say about it. `step` is when the last step was
    /// sent, if the picture is to show its result, and `tap` where it was, if it was
    /// one. A tap that changed nothing most likely missed, so the picture shows where.
    func look(after step: Double? = nil, tap: CGPoint? = nil, marked: Bool = false, tall: Int = 1024, pixels: Bool) async -> (about: String, photo: Data)? {
        guard let capture, let image = capture.latestFrame, ScreenFrame.hasContrast(image) else { return nil }
        let view = view
        let still = step.map { changedAt < $0 } == true, cross = still || marked ? tap : nil
        guard let photo = await Task.detached(priority: .userInitiated, operation: { ScreenPatch.photo(image, tall: tall, cross: cross) }).value else { return nil }
        shown = (image, view, (Double(photo.width), Double(photo.height)))
        counters["pictures", default: 0] += 1
        var about = pixels ? "The screen now, \(photo.width) by \(photo.height) pixels" : "The screen now"
        if still { about += ". Nothing on it changed since your last step, so it may still be loading" }
        if cross != nil { about += ". The red cross isn't part of the screen. It marks where your last tap landed" }
        return (about, photo.data)
    }
}
