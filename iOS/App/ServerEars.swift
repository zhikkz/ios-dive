import Foundation

/// Lets a speech model on the owner's server write down each sentence. The
/// recognizer of this iPhone still says that somebody talks, says stop or has
/// finished, because a call has to react to that within a moment, and a server
/// that takes whole recordings can't.
final class ServerEars: Listener, @unchecked Sendable {
    /// How long a sentence may take. After that, the words of this iPhone count.
    static let limit = 3.0
    /// Sound from before the first word, seconds, because a recognizer names a
    /// word a little after it began.
    static let lead = 1.5
    /// A server that fails this often in a row isn't asked again in this call.
    static let strikes = 3
    private static let rate = 32_000

    private let phone: any Listener
    private let read: @Sendable (Data) async throws -> String
    private let missed: @Sendable () -> Void
    private let heard: AsyncThrowingStream<HeardWords, Error>, feed: AsyncThrowingStream<HeardWords, Error>.Continuation
    private let lock = NSLock()
    // All of these behind the lock.
    private var sound = Data(), talking = false, torn = false, failures = 0, closed = false
    private var waiting: (number: Int, words: HeardWords, job: Task<Void, Never>)?, count = 0
    private var pump: Task<Void, Never>?

    var mayRetry: Bool { phone.mayRetry }
    var refused: Bool { phone.refused }

    /// `read` sends the sound of a sentence away and brings back its words.
    init(_ phone: any Listener, missed: @escaping @Sendable () -> Void = {}, read: @escaping @Sendable (Data) async throws -> String) {
        self.phone = phone
        self.read = read
        self.missed = missed
        (heard, feed) = AsyncThrowingStream.makeStream()
    }
    func open() async throws {
        try await phone.open()
        let pump = Task { [weak self, phone] in
            do {
                while let words = try await phone.next() {
                    guard let self else { return }
                    self.take(words)
                }
                self?.feed.finish()
            } catch { self?.feed.finish(throwing: error) }
        }
        let late = lock.withLock { self.pump = pump; return closed }
        if late { pump.cancel(); throw CancellationError() }
    }
    func send(_ piece: Data) {
        phone.send(piece)
        lock.withLock {
            sound += piece
            // Silence, and somebody who never pauses.
            let most = Int((talking ? 25 : Self.lead) * Double(Self.rate))
            if sound.count > most + Self.rate { sound = Data(sound.suffix(most)) }
        }
    }
    func next() async throws -> HeardWords? {
        for try await words in heard { return words }
        throw CancellationError()
    }
    func close() {
        let (pump, job) = lock.withLock {
            defer { closed = true; waiting = nil; sound = Data() }
            return (self.pump, waiting?.job)
        }
        job?.cancel()
        pump?.cancel()
        phone.close()
        feed.finish(throwing: CancellationError())
    }

    /// Everything the iPhone hears comes through here, in order.
    private func take(_ words: HeardWords) {
        lock.withLock {
            guard !closed else { return }
            // Nothing was said after all.
            if !words.final, words.text.isEmpty { feed.yield(words); return }
            // Whoever goes on talking doesn't wait for the sentence before.
            settle(nil)
            guard words.final else {
                talking = true
                feed.yield(words)
                return
            }
            // What came after the pause may be the beginning of the next sentence.
            let whole = sound
            sound = Data(sound.suffix(Self.rate / 2))
            talking = false
            // It already is, so the server would get that one without its first words.
            let begins = !torn
            torn = words.more
            guard begins, failures < Self.strikes, Self.worth(words.text) else { feed.yield(words); return }
            count += 1
            let number = count
            waiting = (number, words, Task { [weak self, read] in
                let text = await Self.within(Self.limit) { try await read(whole) }
                self?.answer(number, text)
            })
        }
    }
    private func answer(_ number: Int, _ text: String?) {
        // Writing down nothing where the iPhone heard words is a failure, too.
        let text = text?.isEmpty == false ? text : nil
        let failed = lock.withLock {
            guard !closed, waiting?.number == number else { return false }
            failures = text == nil ? failures + 1 : 0
            settle(text)
            return text == nil
        }
        if failed { missed() }
    }
    /// Passes the sentence on, with the better words if they came.
    private func settle(_ text: String?) {
        guard let (_, words, job) = waiting else { return }
        waiting = nil
        job.cancel()
        let better = text.flatMap { Self.fits($0, words.text) ? $0 : nil }
        feed.yield(HeardWords(text: better ?? words.text, final: true, finished: words.finished, latest: better == nil ? words.latest : nil))
    }

    /// Stop words, a yes and commands without a model have to work at once.
    static func worth(_ words: String) -> Bool {
        words.contains { $0.isLetter || $0.isNumber } && !SpeechCue.stops(words) && !SpeechCue.nod(words) && !SpeechCue.hum(words) && PhoneMove.instant(words) == nil
    }
    /// Speech models invent whole sentences for noise and leave some out, so far
    /// more or far fewer words than the iPhone heard don't count.
    static func fits(_ text: String, _ words: String) -> Bool {
        // A Chinese character says about as much as three Latin letters.
        func size(_ text: String) -> Double { text.unicodeScalars.reduce(0) { $0 + (!CharacterSet.alphanumerics.contains($1) ? 0 : $1.value >= 0x2E80 ? 3 : 1) } }
        let one = size(text), other = size(words)
        return one > 0 && one <= 2.5 * other + 12 && other <= 2.5 * one + 12
    }
    private static func within(_ seconds: Double, _ work: @escaping @Sendable () async throws -> String) async -> String? {
        await withTaskGroup(of: String?.self) { group in
            group.addTask { try? await work() }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }
}
