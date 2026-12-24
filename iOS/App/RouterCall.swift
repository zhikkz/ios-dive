// Changed for iOS Dive. See NOTICE.
import CoreGraphics
import Foundation

/// A call without one live model. Streaming speech recognition listens, and a
/// fast vision model does the steps. Both run through the owner's OpenRouter
/// account. With a server of their own, this iPhone listens instead. Each step
/// sees only the newest screen, so an old one can't mislead it.
@MainActor final class RouterCall: PhoneCall {
    private let microphone = LiveVoice(rate: 16_000)
    var voice: any VoiceInput { microphone }
    private(set) var counters = [String: Int]()
    private(set) var errors = 0
    private(set) var mayRejoin = true
    private(set) var setup: RouterSetup
    /// Tests switch it during a call.
    var hands: RouterModel
    init(setup: RouterSetup) {
        self.setup = setup
        hands = setup.fitted
        // A model at home may need a while for a picture.
        patience = setup.server == nil ? 20 : 60
        let session = URLSessionConfiguration.ephemeral
        session.timeoutIntervalForRequest = patience
        session.httpMaximumConnectionsPerHost = 4
        http = URLSession(configuration: session)
    }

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

    private var key: String?
    private var capture: PhoneCapture?
    private var ears: (any Listener)?
    private var active = false
    private var now: Double { LinkBox.clock }
    var alive: Bool { active && valid?() == true }
    private let http: URLSession, patience: Double

    /// The app or screen in front, as FlightLive counts them.
    private var view: UInt64 = 0
    private var shown: (image: CGImage, view: UInt64, size: (Double, Double))?
    private var excused = false
    /// Something was just typed, so a keyboard most likely covers the lower half.
    private var typed = false
    /// When anything changed, and when more did than what moves by itself.
    private var changedAt = 0.0, restAt = 0.0, seenAt = 0.0, seen = [UInt8]()
    private var films = FilmWatch()
    /// Tests with a slow camera wait longer.
    var slack = 1.0
    private var pump: Task<Void, Never>?, warming: Task<Void, Never>?
    private var line = CallLine()
    private var asked: (id: UUID, yes: Bool?)?

    /// Everything said and done, in words. Pictures are never kept.
    private(set) var history = [[String: Any]]()
    private var work: Task<Void, Never>?
    private var workedAt = 0.0, ignored = false, made = 0
    var tries = Patience()
    /// The connection went away in the middle of a request.
    private var lost = false
    /// Speech that wasn't meant for it doesn't count.
    var busyAt: Double { work == nil ? workedAt : now }
    /// A request that started before the owner's pause was long enough to be sure.
    private var early: (words: String, gate: Gate)?
    /// When the owner, or the voice, began the sentence that isn't final yet.
    private var began = 0.0
    /// That sentence only silenced the voice.
    private var hushed = false
    private(set) var timings = [String]()
    private var quietAt = 0.0
    private var firsts = [Double](), paces = [Double](), answers = 0, requests = 0
    /// An app its owner named while still talking.
    private var ahead: (app: String, done: Task<Bool, Never>)?
    /// A whole command that was done, or tried, before the sentence was final.
    private var quick: (core: String, gesture: Gesture, gate: Gate)?
    /// Steps wait while the owner is talking, but not for good.
    private var heldAt = 0.0, holdUntil = 0.0
    /// The stop word that ended the work, until the whole sentence is known, and
    /// what makes sure of it if that never comes.
    private var halted: (words: String, sure: Task<Void, Never>)?
    /// A stop word that was a phrase of its own in this sentence. Whatever else is
    /// said around it, for example on television, the work stays stopped.
    private var within = ""
    /// How often the open question said how to answer it.
    private var hints = 0
    /// The last request that something cut short. Words that turn out to be for
    /// somebody else give it back.
    private var unfinished: String?
    private var lull: (core: String, wait: Task<Void, Never>?) = ("", nil)
    private var lulls = 0
    /// Until a model turns down thinking harder.
    private var deep = true

    // MARK: Line

    func connect(account: GlideAccount, capture: PhoneCapture, earlier: String?) async throws {
        if let server = setup.server { key = OwnVault.read(server) } else {
            key = RouterVault.read()
            guard key != nil else { throw GlideError.account(L("Connect OpenRouter first.")) }
        }
        self.capture = capture
        history.removeAll { $0["role"] as? String == "system" }
        Task.detached(priority: .userInitiated) { SpeechCue.warm() }
        var greeted = false, failures = 0, language = setup.language
        // Only listening needs a lasting line. If it drops, the work goes on.
        while true {
            let ears: any Listener = setup.server == nil ? RouterEars(key: key ?? "", model: setup.ears, language: language)
                : PhoneEars(language: language) { [microphone] in microphone.lastLoud }
            self.ears = ears
            var opened = 0.0
            do {
                // The recognizer is on this iPhone, so nothing has shown yet that the model answers.
                let first = !greeted
                async let reached: Void = first ? reach() : ()
                try await ears.open()
                try await reached
                opened = now
                microphone.send = { [weak ears] in ears?.send($0) }
                if !greeted {
                    greeted = true
                    active = true
                    warm()
                    pump = Task { [weak self] in
                        while !Task.isCancelled {
                            try? await Task.sleep(for: .milliseconds(20))
                            await self?.follow()
                        }
                    }
                    try await onConnected?()
                    // Nothing is repeated by itself, because part of it may be done.
                    if lost { lost = false; tell(L("The connection was lost. Please ask again.")) }
                }
                while let words = try await ears.next() {
                    guard active else { return }
                    failures = 0
                    listen(words)
                }
            } catch {
                ears.close()
                // The rest of that sentence never comes.
                goOn()
                dropGuess()
                began = 0; lulls = 0; ahead = nil
                if let halted { halt(halted.words, sure: true) }
                if !active, greeted { return }
                if error is CancellationError || error is GlideError { throw error }
                if opened > 0, now - opened > 5 { failures = 0 }
                failures += 1
                errors += 1
                if ears.refused, language != nil {
                    // It may only be the language that it doesn't take.
                    language = nil
                } else if let fault = error as? FlightFault {
                    if !greeted || failures > 4 { mayRejoin = ears.mayRetry; throw fault }
                } else if !greeted, failures > 1 { throw FlightFault.service(L("Couldn’t reach %@.", setup.service), by: setup.service) }
                onTrouble?("ears \(failures)")
                try await Task.sleep(for: .milliseconds(200 * failures * failures))
            }
        }
    }

    func close() {
        active = false
        microphone.stop()
        pump?.cancel(); pump = nil
        warming?.cancel(); warming = nil
        work?.cancel(); work = nil
        settleGuesses()
        halted?.sure.cancel(); halted = nil
        ears?.close(); ears = nil
        capture = nil
        shown = nil
        http.invalidateAndCancel()
        if requests > 0 {
            RouterTally.last = RouterTally(model: hands.name, requests: requests, steps: answers, first: RouterTally.middle(firsts), each: RouterTally.middle(paces), dollars: spent)
            requests = 0
        }
    }
    func resume(after previous: any PhoneCall) {
        guard let previous = previous as? RouterCall else { return }
        history = previous.history
        lost = previous.lost
    }

    // MARK: From FlightLive

    func arm() {
        guard alive else { return }
        microphone.enabled = true
    }
    func changeView(_ revision: UInt64, after time: Double) {
        if revision != view { typed = false }
        view = revision
    }
    func fence() {}
    func say(_ text: String) -> Bool {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard active, !words.isEmpty, words.utf8.count <= 4000 else { return false }
        quietAt = now
        line.moved()
        settleGuesses()
        halted?.sure.cancel(); halted = nil
        begin(words, gate: Gate(open: true))
        return true
    }
    func answer(_ id: UUID, _ yes: Bool) {
        guard asked?.id == id, asked?.yes == nil else { return }
        asked?.yes = yes
    }

    // MARK: Listening

    private func listen(_ heard: HeardWords) {
        let words = heard.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.contains(where: { $0.isLetter || $0.isNumber }) else {
            if heard.final { nothing(); began = 0; lulls = 0 }
            return
        }
        // Without a partial before it, a sentence began a little earlier.
        if began == 0 { began = heard.final ? now - 0.8 : now; hushed = false; within = "" }
        let began = began
        if heard.final { self.began = 0; lulls = 0 }
        let busy = work != nil && early == nil || halted != nil
        let reading = reading?(), aloud = reading?.ago == 0
        /// What the owner said, without the words of the voice.
        var own = words, alone = true
        // Whoever starts after the voice has ended isn't its echo.
        let echoing = reading.flatMap { $0.leaks && began < now - $0.ago + 0.5 ? $0 : nil }
        if let last = heard.latest {
            if SpeechCue.stops(last), busy, echoing.map({ SpeechCue.echo(last, of: $0.text) == .none }) ?? true {
                within = last
                // The work ends now. The whole sentence is still read when it is over.
                if !heard.final, !SpeechCue.stops(words) { halt(last, sure: false); return }
            } else if !within.isEmpty, !SpeechCue.stops(last), SpeechCue.core(last).hasPrefix(SpeechCue.core(within)) { within = "" } // 停车场
        }
        if let reading = echoing {
            // An answer that repeats an earlier part of the question, once it is over.
            let answered = heard.final && line.waiting && began > now - reading.ago && !SpeechCue.ends(reading.text, with: words)
            switch SpeechCue.echo(words, of: reading.text) {
            case .none: break
            case .whole where answered, .unsure where answered: break
            case .whole:
                if heard.final { counters["echo", default: 0] += 1; nothing() }
                return
            case .unsure:
                // The voice itself may be saying 取消. The whole sentence tells.
                guard heard.final else { if busy, SpeechCue.stops(words) { hold() }; return }
                if !SpeechCue.stops(words) { counters["echo", default: 0] += 1; nothing(); return }
            case .changed:
                // A correction, or badly heard. Only the whole sentence is worth asking about.
                if !heard.final { return }
            case .mixed(let rest, let whole):
                own = rest; alone = whole
                // One odd character is more likely a slip, unless it means something,
                // is a number or there was a question.
                let units = SpeechCue.units(rest)
                if units.count < (heard.final ? 2 : 3), !SpeechCue.means(rest), !heard.final || !line.waiting && units.first != "半" && Int(units.first ?? "") == nil {
                    if heard.final { counters["echo", default: 0] += 1; nothing() }
                    return
                }
            }
        }
        // To stop can't wait for the end of a sentence, for a model or for anything else.
        if SpeechCue.stops(own) {
            if busy { halt(own, sure: heard.final); return }
            // Said to the voice, with nothing else to stop.
            if aloud, work == nil || early != nil { hushed = true; onTalk?() }
            if hushed, !heard.final || !line.waiting {
                if heard.final { nothing() } else { dropGuess() }
                return
            }
        } else if !heard.final, within.isEmpty { halted?.sure.cancel() }
        // Spoken words don't answer a question that needs a tap.
        if asked != nil, SpeechCue.nod(own) || SpeechCue.agrees(own) {
            if heard.final {
                goOn()
                if hints < 2, !SpeechCue.hum(own) { hints += 1; tell(L("Tap Allow to go on.")) }
            }
            return
        }
        // 嗯 is only thinking. "Okay" to someone at work means go on, and it is an
        // answer only when there was a question.
        if !line.waiting, busy ? SpeechCue.nod(own) : SpeechCue.hum(own) {
            if heard.final { counters["nod", default: 0] += 1; nothing() }
            return
        }
        if aloud, SpeechCue.telling(own) { onTalk?() }
        if !alone { own = words }
        let core = SpeechCue.core(own)
        if heard.final {
            defer { ahead = nil }
            counters["heard", default: 0] += 1
            #if DEBUG
            timings.append("words \(own)")
            #endif
            quietAt = microphone.lastLoud
            timings.append(String(format: "heard %.2fs after the voice stopped%@", now - quietAt, early.map { SpeechCue.same($0.words, own) } == true ? ", already thinking" : ""))
            // "Go back" can be the answer to a question, and then only the model knows what for.
            let answering = line.waiting
            line.moved()
            halted?.sure.cancel(); halted = nil
            goOn()
            // Those other words don't bring the work back. What already runs for them goes on.
            if !within.isEmpty { if early != nil || quick != nil { unfinished = nil } else { wind { $0.unfinished = nil } } }
            if let quick, quick.core == core || PhoneMove.instant(own) == quick.gesture {
                self.quick = nil
                quick.gate.pass()
                settleGuesses()
            } else if let early, SpeechCue.same(early.words, own) {
                self.early = nil
                early.gate.pass()
                settleGuesses()
            } else {
                settleGuesses()
                if !instantly(own, gate: Gate(open: true), answering: answering) { begin(own, gate: Gate(open: true)) }
            }
        } else if work == nil || early != nil {
            // Fewer words were waiting for a silence. They aren't all there is.
            if lull.core != core { lull.wait?.cancel(); lull = ("", nil) }
            guard early.map({ SpeechCue.same($0.words, own) }) != true else { return }
            // Still talking: what was started for half a sentence is dropped.
            if let early { early.gate.shut(); self.early = nil; work?.cancel(); work = nil }
            if ahead == nil, work == nil, setup.eager, let app = PhoneMove.opening(own) { open(ahead: app) }
            guard setup.eager, quick?.core != core else { return }
            if heard.finished >= 0.55 { guess(own) } else { listenForLull(own) }
        } else { hold() }
    }
    /// The sentence asked for nothing.
    private func nothing() {
        dropGuess()
        ahead = nil
        goOn()
        // It began with a stop word, though. Better to stop once too often.
        if let halted { halt(halted.words, sure: true) }
    }
    /// Starts on what was heard so far. Nothing touches the phone for it before the
    /// sentence is final, except a command that is complete in itself.
    private func guess(_ words: String) {
        quietAt = microphone.lastLoud
        // 返回, then 返回上一页: the same command in more words, and it was done.
        if let gesture = quick?.gesture, PhoneMove.instant(words) == gesture { quick?.core = SpeechCue.core(words); return }
        let gate = Gate(open: false)
        quick?.gate.shut(); quick = nil
        if let gesture = PhoneMove.instant(words), instantly(words, gate: gate, answering: line.waiting) { quick = (SpeechCue.core(words), gesture, gate); return }
        early = (words, gate)
        begin(words, gate: gate, keep: true)
    }
    private func dropGuess() {
        if early != nil { work?.cancel(); work = nil }
        settleGuesses()
    }
    private func settleGuesses() {
        quick?.gate.shut(); quick = nil
        early?.gate.shut(); early = nil
        lull.wait?.cancel(); lull = ("", nil)
    }
    /// Not every recognizer can tell that a turn is over, and Chinese often ends
    /// without the fall in tone it waits for. Words that stay the same while the
    /// room is quiet are most likely all there is.
    private func listenForLull(_ words: String) {
        let core = SpeechCue.core(words)
        guard core != lull.core else { return }
        lull.wait?.cancel()
        lull = (core, nil)
        guard lulls < 2, !SpeechCue.unfinished(words) else { return }
        lull.wait = Task { [weak self] in
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled, active, work == nil, early == nil else { return }
                guard now - microphone.lastVoice >= 0.3 else { continue }
                // Asking the model early changes nothing yet. A command that is done
                // at once needs a room that is really quiet, or the end of the sentence.
                if now - microphone.lastLoud < 0.3, PhoneMove.instant(words) != nil { continue }
                lulls += 1
                counters["lull", default: 0] += 1
                guess(words)
                return
            }
        }
    }

    /// The owner says something while it works. It may be about the very next
    /// step, so that waits until the sentence is over, or for six seconds.
    private func hold() {
        if heldAt == 0 { heldAt = now; counters["held", default: 0] += 1 }
        holdUntil = min(now + 1.4, heldAt + 6)
    }
    private func held() async {
        while now < holdUntil, active, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
    }
    /// Nobody talks any more, so the steps that waited go on.
    private func goOn() { heldAt = 0; holdUntil = 0 }
    /// The first sound of 停 ends the work at once. The request is only given up
    /// when the whole sentence was that: 停车场在哪 begins the same way.
    private func halt(_ words: String, sure: Bool) {
        if halted == nil {
            counters["stopped", default: 0] += 1
            onTalk?()
            goOn()
        }
        halted?.sure.cancel()
        settleGuesses()
        guard sure else {
            wind()
            halted = (words, Task { [weak self] in
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                if let self, active, halted != nil { halt(words, sure: true) }
            })
            return
        }
        halted = nil
        wind { call in
            call.unfinished = nil
            call.history.append(["role": "user", "content": "The owner says: " + words])
            call.history.append(["role": "assistant", "content": "I stopped."])
        }
        workedAt = now
        tell(L("Stopped."))
    }
    /// Ends the work, and does something once its last step is really over.
    private func wind(_ then: @escaping (RouterCall) -> Void = { _ in }) {
        let before = work
        before?.cancel()
        let mine = Task { [weak self] in
            await before?.value
            guard let self, active else { return }
            if !Task.isCancelled { work = nil }
            then(self)
        }
        work = mine
    }

    private func begin(_ words: String, gate: Gate, keep: Bool = false, again: Bool = false) {
        if !keep { early = nil }
        work?.cancel()
        // It is forgotten as soon as the sentence is over, before this runs.
        let before = work, ahead = again ? nil : ahead
        work = Task { [weak self] in
            await before?.value
            guard !Task.isCancelled else { return }
            guard let self else { return }
            ignored = false
            await serve(words, gate: gate, again: again, ahead: ahead)
            // Those words were for somebody else. What they cut short goes on.
            if ignored, !again, !Task.isCancelled, let rest = unfinished {
                ignored = false
                counters["resumed", default: 0] += 1
                await serve(rest, gate: Gate(open: true), again: true)
            }
            if !Task.isCancelled, !ignored { workedAt = now }
            if !Task.isCancelled { work = nil }
        }
    }

    /// "In Safari, look up…" can open Safari before the sentence ends. Opening
    /// an app changes nothing, and a name that isn't an app does nothing.
    private func open(ahead app: String) {
        counters["ahead", default: 0] += 1
        let started = now
        ahead = (app, Task { [weak self] in
            let ok = await self?.deliver([.open(app)]) == true
            if let self { timings.append(String(format: "opened %@ while listening: %@ after %.2fs", app, ok ? "yes" : "no", now - started)) }
            return ok
        })
    }
    /// "Open Maps" or 回到桌面 needs no model. Only a whole sentence counts. An app
    /// or "go back" can be the answer to a question, and then the model knows what for.
    private func instantly(_ words: String, gate: Gate, answering: Bool) -> Bool {
        guard setup.instant, let gesture = PhoneMove.instant(words) else { return false }
        if answering {
            switch gesture {
            case .open, Gesture.back: return false
            default: break
            }
        }
        counters["instant", default: 0] += 1
        let started = now, ahead = ahead
        work?.cancel()
        let before = work
        work = Task { [weak self] in
            await before?.value
            guard let self, !Task.isCancelled else { return }
            unfinished = nil
            // An app that is being opened already holds up everything else.
            var ok = await ahead?.done.value == true
            let looked = seen, page = gesture == .pageDown && typed ? Gesture.higherDown : gesture
            if !ok || ahead.map({ .open($0.app) }) != gesture { ok = await deliver([page]) }
            if ok, page == .pageDown, await still(like: looked) { ok = await deliver([.higherDown]) }
            timings.append(String(format: "instant %@ %.2fs after the voice, took %.2fs", ok ? "done" : "failed", started - quietAt, now - started))
            if ok {
                history.append(["role": "user", "content": "The owner says: " + words + "\n(iOS Dive already did that by itself.)"])
                history.append(["role": "assistant", "content": "OK."])
                onStep?(.success)
            } else if !Task.isCancelled { await serve(words, gate: gate, ahead: ahead) }
            if !Task.isCancelled { workedAt = now; work = nil }
        }
        return true
    }

    // MARK: Working

    private struct Step { var id: String; var name = ""; var arguments = ""; var done = false }
    private struct Outcome { let step: Step; let ok: Bool; let note: String }

    private func serve(_ words: String, gate: Gate, again: Bool = false, ahead: (app: String, done: Task<Bool, Never>)? = nil) async {
        if quietAt == 0 { quietAt = now }
        var opened = ""
        if let ahead, await ahead.done.value { opened = "\n(You already opened \(ahead.app) while they were talking.)" }
        let request: [String: Any] = ["role": "user", "content": again
            ? "Those words weren't meant for you. Look at the screen and carry on with the earlier request where you stopped: " + words
            : "The owner says: " + words + opened]
        var before = 0.0
        tries.begin()
        var kept = false, finished = false
        /// Steps of this answer that already reached the phone.
        var done = [String]()
        defer {
            // A request the owner talked over is closed, so it isn't taken up again
            // unless they ask, or what they said wasn't meant for it. What was done
            // stays known, so nothing is sent or bought twice.
            if kept, !finished {
                history.append(["role": "assistant", "content": "I stopped there, because the owner said something new."
                    + (done.isEmpty ? "" : " Already done since the last screen: " + done.joined(separator: "; ") + ".")])
            }
            if finished { if !ignored || again { unfinished = nil } } else if gate.open, active { unfinished = words }
        }
        func keep() { if !kept { kept = true; history.append(request) } }
        var talked = false
        var actedAt: Double?, restarts = 0
        var circles = LoopWatch(), circle: Int?, touched: CGPoint?
        /// Nearly all of the screen moves by itself, such as a full-screen video.
        var restless = false
        /// Whether anything was tried on the phone, an answer needs more room,
        /// one came back empty, and the owner knows that this takes longer.
        var acted = false, roomy = false, blank = false, told = false
        func giveUp(_ note: String, _ words: String) {
            keep()
            history.append(["role": "assistant", "content": note])
            tell(words)
            finished = true
        }
        for turn in 0..<50 {
            guard active, !Task.isCancelled else { return }
            // After one start-over the screen has to rest, or a long animation
            // would cost a request for every frame.
            // After a scroll, a screen that never rests was already waited for.
            if !restless, turn > 0 || now - restAt < 0.13 { await settle(since: restAt - 0.001, least: 0, most: restarts > 0 ? 1.5 : 0.5, rest: restarts > 0 ? 0.22 : 0.12) }
            guard let picture = await picture(after: actedAt, tap: touched, circle: circle) else { try? await Task.sleep(for: .milliseconds(100)); continue }
            let asked = now, looked = seen
            var marks = [LoopWatch.Mark]()
            var steps = [Step](), outcomes = [Outcome](), text = "", first = 0.0, ended = ""
            var moved = 0.0, jumped = false, patience = 0.0, over = false
            func act(_ index: Int) async -> Bool {
                guard !steps[index].done else { return true }
                steps[index].done = true
                if first == 0 { first = now; answers += 1 }
                // Nothing touches the phone until the owner has really finished.
                guard await gate.wait(), active, !Task.isCancelled else { return false }
                keep()
                await held()
                guard active, !Task.isCancelled else { return false }
                let step = steps[index]
                if outcomes.contains(where: { !$0.ok }) || jumped {
                    outcomes.append(Outcome(step: step, ok: false, note: "Not done yet. Look at the new screen first."))
                    return true
                }
                let result = await carryOut(step, words: words, first: index == 0, moved: &moved, jumped: &jumped, patience: &patience, over: &over)
                if result.ok, let mark = mark(step) {
                    marks.append(mark)
                    done.append(brief(step))
                    touched = mark.name == "tap" && mark.detail.isEmpty ? CGPoint(x: mark.x, y: mark.y) : nil
                }
                guard !Task.isCancelled else { return false }
                outcomes.append(result)
                return true
            }
            do {
                for try await piece in try ask(history + (kept ? [] : [request]) + [picture], watch: restarts == 0, think: circle != nil && deep, roomy: roomy) {
                    if let words = piece.text { text += words }
                    if let why = piece.ended { ended = why }
                    for call in piece.calls {
                        // Some servers leave out the id, and then don't take it back empty.
                        while steps.count <= call.index { made += 1; steps.append(Step(id: String(format: "step%05d", made))) }
                        // A new step means the one before is complete.
                        for index in 0..<call.index { guard await act(index) else { return } }
                        if let id = call.id, !id.isEmpty { steps[call.index].id = id }
                        steps[call.index].name += call.name ?? ""
                        steps[call.index].arguments += call.arguments ?? ""
                        if RouterReply.object(steps[call.index].arguments) != nil { guard await act(call.index) else { return } }
                    }
                }
                for index in steps.indices { guard await act(index) else { return } }
            } catch is CancellationError { return } catch is Moved {
                // The screen went on changing after the picture. Nothing was done yet.
                restarts += 1
                counters["restarted", default: 0] += 1
                actedAt = nil
                continue
            } catch {
                guard active, !Task.isCancelled else { return }
                // Its owner is told below, or the same screen is tried again.
                if circle != nil { deep = false }
                errors += 1
                counters["hands-failed", default: 0] += 1
                let refusal = error as? Refusal
                onTrouble?("hands \(refusal?.status ?? (error as NSError).code)")
                // A setting it doesn't know is easily left out.
                if let refusal, let next = setup.server?.after(refusal.status, refusal.words) {
                    setup.server = next
                    if RouterSetup.own?.server?.base == next.base { RouterSetup.own?.server = next }
                    if outcomes.isEmpty { continue }
                }
                // It has no room for a longer answer either.
                if roomy, outcomes.isEmpty, let refusal, [400, 422].contains(refusal.status) {
                    guard await gate.wait(), active, !Task.isCancelled else { return }
                    giveUp("I ran out of room and did nothing.", L("The model used up its answer on thinking. Turn thinking off under Your AI, Advanced."))
                    return
                }
                let late = (error as? URLError)?.code == .timedOut
                guard let pause = tries.pause(own: setup.server != nil, status: refusal?.status, after: refusal?.after, late: late, at: now) else {
                    // A lost connection may come back with a new call on the same screen.
                    mayRejoin = refusal == nil && !(late && setup.server != nil)
                    if mayRejoin {
                        lost = true
                        if gate.open {
                            keep()
                            history.append(["role": "assistant", "content": "The connection was lost before I finished."
                                + (done.isEmpty ? "" : " Already done since the last screen: " + done.joined(separator: "; ") + ".")])
                        }
                    }
                    finished = true
                    onError?(refused(refusal, last: error))
                    return
                }
                if Patience.busy(refusal?.status), !told, gate.open, tries.waited(at: now) > 2.5 { told = true; tell(L("The model isn’t ready yet. I’ll keep trying.")) }
                try? await Task.sleep(for: .seconds(pause))
                if outcomes.isEmpty { continue }
            }
            restarts = 0
            tries.worked()
            if !outcomes.isEmpty { acted = true }
            let cut = ended == "length"
            if cut { counters["cut", default: 0] += 1 }
            // Half a thought isn't an answer, and neither is nothing at all.
            if steps.isEmpty, cut && !roomy || !cut && !acted && !blank && RouterReply.spoken(text).isEmpty {
                if cut { roomy = true } else { blank = true }
                continue
            }
            if cut { roomy = true }
            guard await gate.wait(), active, !Task.isCancelled else { return }
            keep()
            let said = RouterReply.spoken(text)
            timings.append(String(format: "%@: asked %.2fs after the voice, first step %.2fs, all %.2fs", steps.isEmpty ? "words" : steps.map(\.name).joined(separator: "+"),
                                  asked - quietAt, (first == 0 ? now : first) - asked, now - asked))
            if timings.count > 200 { timings.removeFirst(100) }
            if turn == 0 { requests += 1; firsts.append((first == 0 ? now : first) - quietAt) } else if before > 0 { paces.append((first == 0 ? now : first) - before) }
            before = first == 0 ? now : first
            if steps.isEmpty {
                if cut { giveUp("I ran out of room and did nothing.", L("The model used up its answer on thinking. Turn thinking off under Your AI, Advanced.")); return }
                if said.isEmpty, !acted { giveUp("I gave no answer and did nothing.", L("The model gave no answer. Please say it again.")); return }
                // Plain words are an answer too.
                history.append(["role": "assistant", "content": said.isEmpty ? "Done." : said])
                if !said.isEmpty, !talked { tell(said) }
                finished = true
                return
            }
            // Only steps with a result, because each needs one. The rest never fully arrived.
            history.append(["role": "assistant", "content": said, "tool_calls": steps.prefix(outcomes.count).map {
                ["id": $0.id, "type": "function", "function": ["name": $0.name, "arguments": RouterReply.whole($0.arguments)]] as [String: Any]
            }])
            done = []
            for outcome in outcomes {
                if outcome.step.name == "reply" { talked = true }
                history.append(["role": "tool", "tool_call_id": outcome.step.id, "content": (outcome.ok ? "ok. " : "failed. ") + outcome.note])
            }
            if history.count > 160 { trim() }
            // An answer ends the request. A word on the way, sent with other steps, doesn't.
            if over, moved == 0 { finished = true; return }
            if moved > 0 {
                onStep?(outcomes.allSatisfy(\.ok) ? .success : .failed)
                // The model needs about a second, and a screen that is still moving
                // starts it over. So ask early rather than wait for certainty.
                // Long typing takes over a second by itself, and its last word or a menu
                // may only show once it ends, so the time for the step is added.
                let scrolled = outcomes.allSatisfy { $0.step.name == "scroll" }, took = now - moved
                let held = outcomes.contains { ["press_and_hold", "type_text"].contains($0.step.name) } ? took : 0
                restless = await !settle(since: moved, least: jumped ? 0.3 : 0.12 + held, most: took + (jumped ? 2.2 : restless && scrolled ? 0.6 : 1.2)) && scrolled
            }
            if patience > 0 { await change(within: patience) }
            actedAt = moved > 0 ? moved : nil
            circle = circles.add(marks, on: looked)
            if circle != nil { counters["circle", default: 0] += 1 }
        }
        finished = true
        tell(L("That took too many steps, so I stopped."))
    }
    /// What a step did to the phone, for telling circles apart. Nil for the rest.
    private func mark(_ step: Step) -> LoopWatch.Mark? {
        guard let body = (try? JSONSerialization.jsonObject(with: Data(step.arguments.utf8))) as? [String: Any] else { return nil }
        func text(_ keys: String...) -> String { keys.compactMap { body[$0].map { "\($0)" } }.joined(separator: " ") }
        let size = hands.pixels ? shown?.size ?? (1000, 1000) : (1000, 1000)
        func part(_ key: String, _ whole: Double) -> Double { ((body[key] as? NSNumber)?.doubleValue ?? 0) / whole }
        switch step.name {
        case "tap":
            let more = (body["then"] as? [Any])?.count ?? 0
            return .init(name: "tap", x: part("x", size.0), y: part("y", size.1), detail: more > 0 ? "\(more) more" : "")
        case "drag": return .init(name: "drag", x: part("from_x", size.0), y: part("from_y", size.1), detail: text("to_x", "to_y"))
        case "scroll": return .init(name: "scroll", detail: text("direction", "amount"))
        case "press_and_hold": return .init(name: "press_and_hold", x: part("x", size.0), y: part("y", size.1))
        case "type_text": return .init(name: "type_text", detail: text("text"))
        case "open_app": return .init(name: "open_app", detail: text("name"))
        case "press": return .init(name: "press", detail: text("button"))
        default: return nil
        }
    }
    /// A step in a few words, for the model's own memory.
    private func brief(_ step: Step) -> String {
        let body = (try? JSONSerialization.jsonObject(with: Data(step.arguments.utf8))) as? [String: Any] ?? [:]
        let about = ["target", "text", "name", "button", "direction"].compactMap { body[$0] as? String }.first ?? ""
        return step.name + (about.isEmpty ? "" : " \"\(about.prefix(60))\"")
    }
    /// Old requests go first, and a result never without its step.
    private func trim() {
        var rest = Array(history.suffix(90))
        while let first = rest.first, first["role"] as? String != "user" { rest.removeFirst() }
        history = rest
    }
    private func tell(_ words: String) {
        line.said(words, question: SpeechCue.asks(words))
        onAnswer?(String(words.prefix(2048)))
    }

    private func carryOut(_ step: Step, words: String, first: Bool, moved: inout Double, jumped: inout Bool, patience: inout Double, over: inout Bool) async -> Outcome {
        let known = ["tap", "press_and_hold", "scroll", "type_text", "open_app", "press", "drag", "wait", "reply", "confirm", "hang_up", "ignore"].contains(step.name)
        counters[known ? step.name : "other", default: 0] += 1
        func outcome(_ ok: Bool, _ note: String = "") -> Outcome { Outcome(step: step, ok: ok, note: note) }
        switch PhoneMove.read(step.name, step.arguments.isEmpty ? "{}" : step.arguments, size: hands.pixels ? shown?.size ?? (1000, 1000) : (1000, 1000)) {
        case .refused(let why): return outcome(false, why)
        case .ignore: over = true; ignored = true; return outcome(true)
        case .reply(let text):
            tell(text)
            over = true
            return outcome(true, "The owner got it.")
        case .confirm(let question):
            // A no also keeps back what was sent along with the question.
            return await consent(question) ? outcome(true, "The owner allows it.") : outcome(false, "The owner says no. Don't do it.")
        case .hangUp(let quoted):
            if PhoneMove.farewell(quoted, heard: words), line.mayHangUp() { over = true; onHangup?(); return outcome(true) }
            return outcome(false, "The owner didn't ask to end the call.")
        case .look(let seconds): patience = seconds; return outcome(true)
        case .tap(let x, let y):
            #if DEBUG
            timings.append("tap \(step.arguments)")
            #endif
            if let why = outdated(x, y, first: first) { counters["moved", default: 0] += 1; return outcome(false, why) }
            moved = now
            return await deliver([.tap(x, y)]) ? outcome(true) : outcome(false, "The tap didn't arrive.")
        case .hold(let x, let y, let seconds):
            if let why = outdated(x, y, first: first) { counters["moved", default: 0] += 1; return outcome(false, why) }
            moved = now
            return await deliver([.hold(x, y, seconds)]) ? outcome(true) : outcome(false, "It didn't arrive.")
        case .taps(let points):
            for (index, point) in points.enumerated() {
                await held()
                if let why = outdated(point.x, point.y, first: first && index == 0) {
                    counters["moved", default: 0] += 1
                    return outcome(false, index == 0 ? why : "Only the first \(index) taps were done. " + why)
                }
                moved = now
                guard await deliver([.tap(point.x, point.y)]) else { return outcome(false, "Only the first \(index) taps arrived.") }
            }
            return outcome(true)
        case .gestures(let gestures):
            var at = now
            if gestures.contains(where: \.navigation) { jumped = true }
            if let paste = gestures.firstIndex(where: \.pastes) {
                let before = seen
                guard await deliver(Array(gestures[...paste]), each: { at = $0 }) else { moved = at; return outcome(false, "It didn't arrive.") }
                await settle(since: at, least: 0.25, most: 1)
                moved = at
                // iOS may ask first. Return would then go to the question instead of the text.
                if ScreenSigns.dimmed(before, seen) {
                    counters["paste-asked", default: 0] += 1
                    return outcome(false, "The phone seems to ask whether to allow pasting. If so, tap Allow Paste (允许粘贴) and check the text\(paste + 1 < gestures.count ? ", then press Return" : "").")
                }
                let ok = await deliver(Array(gestures[(paste + 1)...])) { at = $0 }
                moved = at
                return ok ? outcome(true, "The text was pasted. Check that it is there.") : outcome(false, "The text was pasted, but Return didn't arrive.")
            }
            let ok = await deliver(gestures) { at = $0 }
            moved = at
            return ok ? outcome(true) : outcome(false, step.name == "open_app" ? "No app opened under that name. Try search." : "It didn't arrive.")
        }
    }

    private func deliver(_ gestures: [Gesture], each: (Double) -> Void = { _ in }) async -> Bool {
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
    private func outdated(_ x: Double, _ y: Double, first: Bool) -> String? {
        guard let shown, let current = capture?.latestFrame else { return "There is no picture of the screen yet." }
        if shown.view != view { return "Another app or page came to the front. Look at the new screen." }
        guard !excused, let change = ScreenPatch.change(shown.image, current, x: x, y: y) else { excused = false; return nil }
        // A pressed key lights up for a moment, so later taps allow for more.
        guard change > (first ? 34 : 70) else { return nil }
        // Something that keeps moving can't block the same tap twice.
        excused = true
        return "The screen changed there before the tap. Look at the new screen."
    }

    private func consent(_ question: String) async -> Bool {
        let request = OwnerAsk(["text": question])
        asked = (request.id, nil)
        hints = 0
        defer { asked = nil; onAsked?(request) }
        guard await onAsk?(request) == true else { return false }
        let end = now + 90
        while asked?.yes == nil, now < end, active, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(40)) }
        return asked?.yes == true && active
    }

    // MARK: Screen

    private func follow() async {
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
    @discardableResult private func settle(since: Double, least: Double, most: Double, rest: Double = 0.12) async -> Bool {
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
    private func still(like before: [UInt8]) async -> Bool {
        let lifted = now
        while active, !Task.isCancelled, seenAt < lifted + 0.3, now < lifted + 0.6 {
            if ScreenSigns.share(before, seen) >= 0.03 { return false }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return active && !Task.isCancelled && seenAt >= lifted + 0.3 && ScreenSigns.share(before, seen) < 0.03
    }
    /// Waits for a loading page to show something new.
    private func change(within seconds: Double) async {
        let start = now
        while active, !Task.isCancelled, now - start < seconds {
            if restAt > start { await settle(since: restAt, least: 0.15, most: 1); return }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }
    /// `step` is when the last step was sent, if the picture is to show its result,
    /// and `tap` where it was, if it was one. A tap that changed nothing most
    /// likely missed, so the model gets to see where it went.
    private func picture(after step: Double? = nil, tap: CGPoint? = nil, circle: Int? = nil) async -> [String: Any]? {
        guard let capture, let image = capture.latestFrame, ScreenFrame.hasContrast(image) else { return nil }
        let view = view, side = setup.tuning.side ?? 1024
        let still = step.map { changedAt < $0 } == true, cross = still || circle != nil ? tap : nil
        guard let photo = await Task.detached(priority: .userInitiated, operation: { ScreenPatch.photo(image, tall: side, cross: cross) }).value else { return nil }
        shown = (image, view, (Double(photo.width), Double(photo.height)))
        counters["pictures", default: 0] += 1
        var about = hands.pixels ? "The screen now, \(photo.width) by \(photo.height) pixels" : "The screen now"
        if still { about += ". Nothing on it changed since your last step, so it may still be loading" }
        if cross != nil { about += ". The red cross isn't part of the screen. It marks where your last tap landed" }
        if let circle {
            about += circle == 1 ? ". You did the same thing three times and nothing changed, so it doesn't work"
                : ". You are going in circles: the last \(circle) steps led back to the same screens twice"
            about += ". Think about why, then try a way you haven't tried yet. If there is none, tell the owner what is in the way"
        }
        return ["role": "user", "content": [
            ["type": "text", "text": about + ":"],
            ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + photo.data.base64EncodedString()]],
        ] as [[String: Any]]]
    }

    // MARK: Model

    private(set) var spent = 0.0

    /// The screen changed after the picture, before the first step was chosen.
    private struct Moved: Error {}

    /// With `watch`, a screen that moves on ends this with `Moved`, so a new
    /// picture can go out at once instead of an answer to an old one.
    private func ask(_ messages: [[String: Any]], watch: Bool, think: Bool = false, roomy: Bool = false) throws -> AsyncThrowingStream<RouterReply.Piece, Error> {
        var request = try setup.ask(setup.body(messages, hands: hands, folds: capture?.pose?.folds == true, think: think, roomy: roomy), key: key, within: patience)
        request.networkServiceType = .responsiveData
        let looked = seen, film = films.cells, started = now, sent = request
        return AsyncThrowingStream { feed in
            var chosen = false
            let reader = Task { @MainActor [weak self] in
                do {
                    guard let (bytes, response) = try await self?.first(sent) else { feed.finish(); return }
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else {
                        var reply = Data()
                        for try await byte in bytes { reply.append(byte); if reply.count > 2000 { break } }
                        #if DEBUG
                        self?.timings.append("HTTP \(status) " + String(decoding: reply.prefix(600), as: UTF8.self))
                        #endif
                        throw Refusal(status: OwnServer.meant(status, reply), words: OwnServer.reason(reply), after: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init))
                    }
                    var reader = RouterReply()
                    for try await line in bytes.lines {
                        guard let piece = try reader.read(line) else { continue }
                        if let cost = piece.cost { self?.spent += cost }
                        if !piece.calls.isEmpty || piece.text?.isEmpty == false { chosen = true }
                        feed.yield(piece)
                    }
                    feed.finish()
                } catch let broken as RouterReply.Broken { feed.finish(throwing: Refusal(status: broken.status, words: broken.words)) } catch { feed.finish(throwing: error) }
            }
            let guardian = Task { @MainActor [weak self] in
                while watch, !chosen, !Task.isCancelled, let self {
                    if restAt > started - 0.05, now - restAt >= 0.09, films.differs(looked, seen, besides: film) { feed.finish(throwing: Moved()); return }
                    try? await Task.sleep(for: .milliseconds(25))
                }
            }
            feed.onTermination = { _ in reader.cancel(); guardian.cancel() }
        }
    }
    /// Now and then a request sits in a queue for eight seconds. A second one
    /// is sent after a while, and whichever answers first counts. A computer at
    /// home would only have to do the work twice.
    private func first(_ request: URLRequest) async throws -> (URLSession.AsyncBytes, URLResponse) {
        let http = http
        if setup.server != nil { return try await http.bytes(for: request, delegate: Straight()) }
        #if DEBUG
        let meter = Meter { [weak self] note in Task { @MainActor in self?.timings.append(note) } }
        #else
        let meter: Meter? = nil
        #endif
        return try await withThrowingTaskGroup(of: (URLSession.AsyncBytes, URLResponse).self) { group in
            group.addTask { try await http.bytes(for: request, delegate: meter) }
            group.addTask {
                try await Task.sleep(for: .seconds(2.2))
                return try await http.bytes(for: request, delegate: meter)
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    /// The model answered at least once, or said that it can't be asked. Any
    /// answer will do, since not every server has this list.
    private func reach() async throws {
        guard let server = setup.server else { return }
        do { _ = try await http.data(for: setup.request("models", key: key, within: 8), delegate: Straight()) } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw FlightFault.silent(server, error)
        }
    }
    /// What to tell the owner when it is no use asking again.
    private func refused(_ refusal: Refusal?, last error: Error) -> FlightFault {
        guard let server = setup.server else { return refusal?.fault ?? FlightFault.service(L("Couldn’t reach OpenRouter."), by: "OpenRouter") }
        return refusal.map { FlightFault.declined(by: server.host, status: $0.status, words: $0.words) } ?? .silent(server, error)
    }

    struct Refusal: Error {
        let status: Int
        var words = ""
        /// Seconds the server asked to wait.
        var after: Double?
        var fault: FlightFault {
            switch status {
            case 400: .service(L("The model turned down its settings. Look under Your AI, Advanced."), by: "OpenRouter")
            case 401: .account(L("OpenRouter didn’t accept the saved key. Connect it again."), at: "OpenRouter")
            case 404: .service(L("No service on OpenRouter runs this model with these settings."), by: "OpenRouter")
            case 402: .service(L("Your OpenRouter credit has run out."), by: "OpenRouter")
            case 403: .service(L("This OpenRouter key isn’t allowed to use the model."), by: "OpenRouter")
            default: FlightFault.service(L("OpenRouter couldn’t do that step."), by: "OpenRouter").traced("HTTP \(status)")
            }
        }
    }
    /// Opens the connection before the first request needs it.
    private func warm() {
        let http = http
        guard let server = setup.server else {
            let request = setup.request("key", key: key, within: 8)
            Task.detached { _ = try? await http.data(for: request) }
            return
        }
        // A computer at home first loads the model, and then reads the manual once
        // for the whole call. Both can happen before the first sentence. Anywhere
        // else it would only cost money.
        guard server.near else { return }
        var body = setup.body([["role": "user", "content": "Reply with OK."]], hands: hands, folds: capture?.pose?.folds == true)
        body["stream"] = false
        body[server.without.contains(.length) ? "max_completion_tokens" : "max_tokens"] = 1
        guard let request = try? setup.ask(body, key: key, within: 120) else { return }
        // Some say at once that they are still loading.
        warming = Task { [weak self] in
            for _ in 0..<20 {
                guard self?.active == true, !Task.isCancelled, let (_, answer) = try? await http.data(for: request, delegate: Straight()),
                      (answer as? HTTPURLResponse)?.statusCode == 503 else { return }
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }
}
extension FlightFault {
    static func silent(_ server: OwnServer, _ error: Error) -> Self {
        let code = (error as? URLError)?.code
        let certificate: [URLError.Code] = [.serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .secureConnectionFailed]
        return .silent(server.host, near: server.near, trusted: !(code.map(certificate.contains) ?? false)).traced("own model \((error as NSError).code)")
    }
}
/// Where a request's time goes, in development builds: connecting, sending the
/// picture, or waiting for the model.
final class Meter: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let note: (String) -> Void
    init(_ note: @escaping (String) -> Void) { self.note = note }
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let last = metrics.transactionMetrics.last, let start = last.fetchStartDate else { return }
        func at(_ date: Date?) -> String { date.map { String(format: "%.2f", $0.timeIntervalSince(start)) } ?? "–" }
        note("net \(last.networkProtocolName ?? "?") \(last.isReusedConnection ? "reused" : "new") begun \(at(last.requestStartDate)) sent \(at(last.requestEndDate)) answer \(at(last.responseStartDate)) \(last.countOfRequestBodyBytesSent / 1000) KB")
    }
}

/// Holds back the first step until its owner has really finished talking.
@MainActor final class Gate {
    private var state: Bool?
    private var waiting = [CheckedContinuation<Bool, Never>]()
    init(open: Bool) { state = open ? true : nil }
    var open: Bool { state == true }
    func pass() { end(true) }
    func shut() { end(false) }
    private func end(_ value: Bool) {
        guard state == nil else { return }
        state = value
        waiting.forEach { $0.resume(returning: value) }
        waiting.removeAll()
    }
    func wait() async -> Bool {
        if let state { return state }
        return await withCheckedContinuation { waiting.append($0) }
    }
}

/// Streaming speech recognition: words while the owner talks, and a sentence
/// about half a second after they stop.
final class RouterEars: Listener, @unchecked Sendable {
    private static let settings = "&audio_format=pcm_16000&commit_strategy=vad&vad_silence_threshold_secs=0.45&min_silence_duration_ms=100&filter_background_audio=true"
    private let socket: URLSessionWebSocketTask
    private let session = URLSession(configuration: .ephemeral)
    private(set) var mayRetry = true
    /// It answered, and doesn't take these settings.
    private(set) var refused = false

    init(key: String, model: RouterSetup.Ears, language: String? = nil) {
        let spoken = language.map { "&language_code=" + $0 } ?? ""
        var request = URLRequest(url: URL(string: "wss://openrouter.ai/api/alpha/realtime?model=" + model.rawValue + Self.settings + spoken)!, timeoutInterval: 20)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("iOS Dive", forHTTPHeaderField: "X-Title")
        socket = session.webSocketTask(with: request)
        socket.maximumMessageSize = 1 << 20
    }
    func open() async throws {
        socket.resume()
        while true {
            let event = try await receive()
            if event["message_type"] as? String == "session_started" { return }
            if (event["message_type"] as? String ?? "").contains("error") { refused = true; throw FlightFault.service(L("OpenRouter turned down speech recognition."), by: "OpenRouter") }
        }
    }
    func send(_ sound: Data) {
        socket.send(.string("{\"message_type\":\"input_audio_chunk\",\"commit\":false,\"sample_rate\":16000,\"audio_base_64\":\"" + sound.base64EncodedString() + "\"}")) { _ in }
    }
    /// Nil when the line was closed on purpose.
    func next() async throws -> HeardWords? {
        while true {
            let event = try await receive()
            let text = event["text"] as? String ?? ""
            switch event["message_type"] as? String {
            case "partial_transcript": return HeardWords(text: text, final: false, finished: event["turn_probability"] as? Double ?? 0)
            case "committed_transcript", "committed_transcript_with_timestamps": return HeardWords(text: text, final: true, finished: 1)
            case "session_time_limit_exceeded": throw URLError(.networkConnectionLost)
            default: continue
            }
        }
    }
    private func receive() async throws -> [String: Any] {
        do {
            while true {
                try Task.checkCancellation()
                let data: Data
                switch try await socket.receive() {
                case .string(let text): data = Data(text.utf8)
                case .data(let bytes): data = bytes
                @unknown default: continue
                }
                if let event = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { return event }
            }
        } catch {
            if error is CancellationError { throw error }
            switch (socket.response as? HTTPURLResponse)?.statusCode {
            case 401: mayRetry = false; throw GlideError.account(L("OpenRouter didn’t accept the saved key. Connect it again."))
            case 402: mayRetry = false; throw FlightFault.service(L("Your OpenRouter credit is too low. A call needs about $1 to start."), by: "OpenRouter")
            case 403: mayRetry = false; throw FlightFault.service(L("This OpenRouter key isn’t allowed to use live speech."), by: "OpenRouter")
            case 429: throw FlightFault.service(L("OpenRouter is busy. Wait a minute and try again."), by: "OpenRouter")
            default: throw error
            }
        }
    }
    func close() {
        socket.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
    }
}
