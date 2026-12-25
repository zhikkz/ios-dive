import CoreGraphics
import Foundation

/// A session in which an agent elsewhere runs the phone, through the owner's own
/// MCP server. The owner starts it here, allows each agent here, and sees every
/// step because it is their phone. This iPhone only calls out, and nothing the
/// microphone hears leaves it.
@MainActor final class AgentCall: PhoneSteps, PhoneCall {
    private let quiet = QuietVoice()
    var voice: any VoiceInput { quiet }
    private(set) var errors = 0
    /// It dials again by itself, as long as that makes sense.
    let mayRejoin = false
    private(set) var busyAt = 0.0
    /// An agent may think or do something else for a while.
    var quietLimit: Double { 600 }

    private var server: AgentServer
    private let key: Data, send: AgentLink.Send, keep: (AgentServer) -> Void
    private var link: AgentLink?, pump: Task<Void, Never>?, closed = false
    /// Agents that aren't asked about again in this session and what they hear,
    /// questions about them that nobody answered, and the agent at work.
    private var refused = [String: String](), unanswered = [String: Int](), holder = ""
    /// What the owner wrote, to whom, and with which result it went.
    private var notes = [(text: String, to: String, sent: String?)]()
    /// The newest picture, by the number an agent knows it by. Starts anywhere,
    /// so that a number from an earlier session is most likely wrong.
    private var picture = Int.random(in: 100...899)
    /// When typing was last turned down because the page had changed, and how often in a row.
    private var restless: (view: UInt64, at: Double, times: Int)?
    /// The last step and what came of it, in case the server never heard.
    private var last: (id: String, result: [String: Any])?
    /// Steps begun since the app started. None of them is done again, whatever a server says.
    private static var begun = [String]()
    /// How long the owner has for an answer, and a lost line to come back.
    var patience = (answer: 45.0, line: 60.0)

    /// `keep` saves whom the owner allowed.
    init(server: AgentServer, key: Data, send: @escaping AgentLink.Send, keep: @escaping (AgentServer) -> Void) {
        self.server = server
        self.key = key
        self.send = send
        self.keep = keep
        super.init()
    }

    // MARK: Line

    func connect(account: GlideAccount, capture: PhoneCapture, earlier: String?) async throws {
        self.capture = capture
        do { try await dial() } catch { throw fault(error) }
        active = true
        pump = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(20))
                guard let self else { return }
                await self.follow()
            }
        }
        busyAt = now
        try await onConnected?()
        var done = [[String: Any]](), lost = 0.0, tries = 0
        while active, !Task.isCancelled {
            do {
                if link == nil { try await dial() }
                guard let link else { return }
                let asked = now, (next, took) = try await link.next(done)
                notes.removeAll { $0.sent.map(took.contains) == true }
                guard let step = next else {
                    done = []; lost = 0; tries = 0
                    // Nothing to do usually takes half a minute to say.
                    if now - asked < 0.1 { try await Task.sleep(for: .milliseconds(200)) }
                    continue
                }
                done = []; lost = 0; tries = 0
                guard active else { return }
                // The server didn't get the result, so it asked again. Once is enough.
                if let last, last.id == step.id { done = [last.result]; continue }
                guard !Self.begun.contains(step.id) else {
                    done = [["id": step.id, "ok": false, "text": "This step was already begun in an earlier session. It may or may not have been done. Call screenshot."]]
                    continue
                }
                Self.begun = Self.begun.suffix(63) + [step.id]
                let result = await carryOut(step)
                last = (step.id, result)
                done = [result]
            } catch {
                guard active, !Task.isCancelled else { return }
                // Whoever that was, it isn't worth another try.
                if [.stranger, .impostor].contains(error as? AgentFault) { active = false; throw fault(error) }
                errors += 1
                onTrouble?("agent line \((error as? URLError)?.code.rawValue ?? 0)")
                if lost == 0 { lost = now }
                if now - lost > patience.line { active = false; throw fault(error) }
                link = error as? AgentFault == .stale ? nil : link
                tries += 1
                try await Task.sleep(for: .seconds(min(0.2 * Double(tries * tries), 5)))
            }
        }
    }
    /// Closed in the meantime, the new line isn't wanted any more.
    private func dial() async throws {
        let next = try await AgentLink.open(server, key: key, send: send)
        if closed || Task.isCancelled { Task { await next.bye() }; throw CancellationError() }
        link = next
    }
    private func fault(_ error: Error) -> Error {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return CancellationError() }
        guard let known = error as? AgentFault else { return FlightFault.service(L("Couldn’t reach %@.", server.host), by: server.host).traced("agent line \((error as NSError).code)") }
        return FlightFault.service(known.message, by: server.host).traced("agent \(known)")
    }
    func close() {
        closed = true
        active = false
        pump?.cancel(); pump = nil
        capture = nil
        forget()
        // So that the agent hears at once that it is over.
        if let link { Task { await link.bye() } }
        link = nil
    }

    override func forget() { super.forget(); restless = nil }

    // MARK: From FlightLive

    func arm() {}
    /// Goes to the agent with its next result.
    func say(_ text: String) -> Bool {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard active, !words.isEmpty, words.utf8.count <= 4000 else { return false }
        notes.append((words, holder, nil))
        busyAt = now
        return true
    }

    // MARK: Steps

    private static let acts: Set = ["tap", "press_and_hold", "scroll", "type_text", "open_app", "press", "drag"]
    private static let looks: Set = ["screenshot", "wait"]

    private func carryOut(_ step: AgentStep) async -> [String: Any] {
        counters[Self.acts.contains(step.tool) || Self.looks.contains(step.tool) || ["ask_owner", "tell_owner"].contains(step.tool) ? step.tool : "other", default: 0] += 1
        func result(_ ok: Bool, _ text: String, photo: Data? = nil) -> [String: Any] {
            var text = text
            // Only for the agent that was at work when the owner wrote it, or the
            // first one if there was none. Kept until it surely arrived.
            let mine = notes.indices.filter { ["", step.agent.id].contains(notes[$0].to) }
            for index in mine { notes[index].sent = step.id; notes[index].to = step.agent.id }
            if !mine.isEmpty { text += "\nThe owner writes: " + mine.map { notes[$0].text }.joined(separator: "\n") }
            var body: [String: Any] = ["id": step.id, "ok": ok, "text": text]
            body["image"] = photo?.base64EncodedString()
            return body
        }
        // Whoever isn't let in hears nothing else, and doesn't keep the session open.
        if let no = await turnedDown(step.agent) { return ["id": step.id, "ok": false, "denied": true, "text": no] }
        busyAt = now
        defer { busyAt = now }
        if step.agent.looks, !Self.looks.contains(step.tool) { return result(false, "This agent may only look at the screen.") }
        /// Agents name themselves, but never speak as if they were the app.
        let named = "“\(step.agent.name)”: "
        var arrival = ""
        if holder != step.agent.id {
            holder = step.agent.id
            // What another agent saw says nothing about what this one means.
            forget()
            arrival = step.agent.looks ? L("“%@” can see your screen now.", step.agent.name) : L("“%@” is using your iPhone now.", step.agent.name)
            if step.tool != "tell_owner" { onAnswer?(arrival) }
        }
        let body = (try? JSONSerialization.jsonObject(with: Data(step.arguments.utf8))) as? [String: Any] ?? [:]
        func words(_ key: String, _ most: Int) -> String { String((body[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(most)) }
        switch step.tool {
        case "ask_owner":
            let question = words("question", 4000)
            guard !question.isEmpty else { return result(false, "There was no question.") }
            // A yes only counts for what the owner could read to the end.
            guard question.count <= 180 else { return result(false, "The question is too long to be shown whole, so the owner wasn't asked. Ask again in at most 180 characters.") }
            switch await consent(named + question, within: patience.answer) {
            case true?: return result(true, "The owner allows it.")
            // A no also keeps back what was sent along with the question.
            case false?: forget(); return result(false, "The owner says no. Don't do it.")
            case nil: forget(); return result(false, "The owner didn't answer, so don't do it. You can ask again later.")
            }
        case "tell_owner":
            // On one line, or the second would look like the app's own.
            let text = AgentStep.line(words("text", 1000))
            guard !text.isEmpty else { return result(false, "There was no text.") }
            onAnswer?((arrival.isEmpty ? "" : arrival + "\n") + named + text)
            return result(true, "It is shown on the iPhone.")
        case "screenshot", "wait": break
        case let tool where Self.acts.contains(tool): break
        default: return result(false, "There is no such tool.")
        }
        guard await awake() else { return result(false, "The iPhone can't be used right now. iOS Dive itself may be open, or the screen sharing is interrupted. Try again in a few seconds.") }
        var moved = 0.0, jumped = false, done = (ok: true, note: ""), spot: CGPoint?
        if step.tool == "wait" {
            await change(within: min(max((body["seconds"] as? NSNumber)?.doubleValue ?? 1, 0.3), 5))
        } else if Self.acts.contains(step.tool) {
            let move = PhoneMove.read(step.tool, step.arguments, size: shown?.size ?? (1000, 1000))
            if case .refused(let why) = move { return result(false, why) }
            if case .tap(let x, let y) = move { spot = CGPoint(x: x, y: y) }
            // What it was chosen on is compared with the screen as it is after a repair.
            _ = await mended()
            if let why = await blind(move, step.tool, picture: body["picture"].flatMap { Int("\($0)") }) {
                counters["moved", default: 0] += 1
                done = (false, why)
            } else { done = await take(move, name: step.tool, moved: &moved, jumped: &jumped) }
            onStep?(done.ok ? .success : .failed)
        }
        if moved > 0 {
            // The next look costs an agent far away seconds, so this one waits for a page that rests.
            let took = now - moved, held = ["press_and_hold", "type_text"].contains(step.tool) ? took : 0
            await settle(since: moved, least: jumped ? 0.3 : 0.12 + held, most: took + (jumped ? 2.5 : 1.5), rest: 0.2)
        } else if now - restAt < 0.2 { await settle(since: restAt - 0.001, least: 0, most: 0.8, rest: 0.2) }
        // The owner may have opened this app or locked the phone in the meantime.
        guard await awake(), let look = await look(after: done.ok && moved > 0 ? moved : nil, tap: spot, pixels: true) else {
            // The picture it was chosen on is used up all the same.
            if moved > 0 { forget() }
            return result(done.ok, (done.ok ? "Done." : done.note) + " There is no picture: the screen is dark or hidden. Call screenshot in a moment.")
        }
        picture += 1
        return result(done.ok, [moved > 0 && done.ok ? "Done." : "", done.note, look.about + ". This is picture \(picture)."].filter { !$0.isEmpty }.joined(separator: " "), photo: look.photo)
    }
    /// An agent far away may think for a minute while the owner goes on using the
    /// phone, or send several steps at once. Whatever depends on the screen has to
    /// name the picture it was chosen on, and that has to be what is there now.
    private func blind(_ move: PhoneMove, _ tool: String, picture chosen: Int?) async -> String? {
        var gestures = [Gesture]()
        if case .gestures(let all) = move { gestures = all }
        if !gestures.isEmpty, gestures.allSatisfy(\.navigation) { return nil }
        guard let shown, capture?.latestFrame != nil else { return "Nothing was done. Look at the screen first." }
        guard let chosen else { return "Nothing was done. Say in picture which picture you chose this on, by its number." }
        guard chosen == picture else { return "Nothing was done, because this was chosen on an older picture. Look at the new screen." }
        if shown.view != view { return Self.elsewhere }
        // A tap is checked where it lands.
        if tool == "drag", case .drag(let x, let y, _, _, _)? = gestures.first { return outdated(x, y, first: true) }
        guard gestures.contains(where: \.types) else { return nil }
        // Text goes wherever the cursor is, so it needs the page it was meant for.
        let change = await turned(from: shown.image)
        if shown.view != view { return Self.elsewhere }
        // A page that never rests holds it up once, and one with another title twice.
        let times = restless.flatMap { $0.view == view && now - $0.at < 90 ? $0.times : nil } ?? 0
        restless = nil
        guard change.title ? times < 2 : change.page && times < 1 else { return nil }
        restless = (view, now, times + 1)
        return "Nothing was typed. " + Self.turned
    }
    /// Only while another app is in front and everything the session needs is there.
    private func awake() async -> Bool {
        let end = now + 5
        while active, !Task.isCancelled, now < end {
            if alive { return true }
            try? await Task.sleep(for: .milliseconds(60))
        }
        return false
    }
    /// The server vouches for an agent, but only the owner of this iPhone lets it in.
    private func turnedDown(_ agent: (id: String, name: String, looks: Bool)) async -> String? {
        if let no = refused[agent.id] { return no }
        if let friend = server.allowed[agent.id], friend.acts || agent.looks { return nil }
        switch await consent(agent.looks ? L("“%@” wants to see your screen through your server.", agent.name) : L("“%@” wants to see and use this iPhone through your server.", agent.name), within: patience.answer) {
        case true?:
            server.allowed[agent.id] = .init(name: agent.name, acts: !agent.looks)
            keep(server)
            return nil
        case false?:
            let no = "The owner said no to you. Don't ask again in this session."
            refused[agent.id] = no
            return no
        case nil:
            unanswered[agent.id, default: 0] += 1
            // Nobody is there to answer. Asking on and on would only disturb.
            if unanswered[agent.id] ?? 0 >= 3 {
                refused[agent.id] = "The owner was asked three times whether to allow you and didn't answer. They won't be asked again until they start a new session on the iPhone."
            }
            return refused[agent.id] ?? "The owner has to allow you on the iPhone first and hasn't answered yet. Ask them to look at it, then try again."
        }
    }
}

/// Sharing the screen comes with the microphone. It keeps the session alive, and
/// what it hears ends here.
final class QuietVoice: VoiceInput, @unchecked Sendable {
    private let lock = NSLock()
    private var frames: UInt = 0
    var deliveredFrames: UInt { lock.withLock { frames } }
    var droppedFrames: UInt { 0 }
    func pushPCM(_ pcm: Data) { lock.withLock { frames += UInt(pcm.count / 2) } }
}
