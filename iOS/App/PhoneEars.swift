import AVFAudio
import CoreMedia
import Foundation
import Speech

/// The recognizer that comes with iOS. What was said never leaves this iPhone.
enum PhoneSpeech {
    enum Module: Sendable {
        case speech(SpeechTranscriber), dictation(DictationTranscriber)
        var parts: [any SpeechModule] {
            switch self {
            case .speech(let one): [one]
            case .dictation(let one): [one]
            }
        }
        /// Text, whether it stays that way, and where it ends in the sound.
        func read(_ take: (String, Bool, Double) -> Void) async throws {
            switch self {
            case .speech(let one): for try await part in one.results { take(String(part.text.characters), part.isFinal, part.range.end.seconds) }
            case .dictation(let one): for try await part in one.results { take(String(part.text.characters), part.isFinal, part.range.end.seconds) }
            }
        }
    }
    /// The newer recognizer where this iPhone has it, else the one for dictation.
    static func find(_ language: String?) async -> Module? {
        let names = SpeechTurn.languages(language, preferred: Locale.preferredLanguages).map { Locale(identifier: $0) }
        if SpeechTranscriber.isAvailable {
            for name in names {
                guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: name) else { continue }
                return .speech(SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: []))
            }
        }
        for name in names {
            guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: name) else { continue }
            return .dictation(DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
                                                   reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: []))
        }
        return nil
    }
    /// Downloads the language from Apple if this iPhone doesn't have it yet.
    @discardableResult static func ready(_ language: String?) async throws -> Module {
        guard let module = await find(language) else { throw FlightFault.deaf.traced("speech language") }
        do { try await install(module) } catch {
            try Task.checkCancellation()
            // An app may only keep a few languages.
            for old in await AssetInventory.reservedLocales { _ = await AssetInventory.release(reservedLocale: old) }
            do { try await install(module) } catch {
                try Task.checkCancellation()
                throw FlightFault.deaf.traced("speech download \((error as NSError).domain) \((error as NSError).code)")
            }
        }
        return module
    }
    private static func install(_ module: Module) async throws {
        try await AssetInventory.assetInstallationRequest(supporting: module.parts)?.downloadAndInstall()
    }
}

/// Listens during a call with the recognizer above. SpeechTurn decides when a
/// sentence is over.
final class PhoneEars: Listener, @unchecked Sendable {
    private(set) var mayRetry = true
    private(set) var refused = false
    private let language: String?, loud: @Sendable () -> Double
    private let heard: AsyncThrowingStream<HeardWords, Error>, feed: AsyncThrowingStream<HeardWords, Error>.Continuation
    private let lock = NSLock()
    // All of these behind the lock.
    private var turn = SpeechTurn(), sound = 0.0, closed = false
    private var input: AsyncStream<AnalyzerInput>.Continuation?, format: AVAudioFormat?, converter: AVAudioConverter?
    private var analyzer: SpeechAnalyzer?, jobs = [Task<Void, Never>]()
    private static let own = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    /// `loud` tells when the microphone last heard something loud.
    init(language: String?, loud: @escaping @Sendable () -> Double) {
        self.language = language
        self.loud = loud
        (heard, feed) = AsyncThrowingStream.makeStream()
    }

    func open() async throws {
        let module: PhoneSpeech.Module
        do { module = try await PhoneSpeech.ready(language) } catch {
            refused = language != nil && error is FlightFault
            throw error
        }
        let analyzer = SpeechAnalyzer(modules: module.parts, options: .init(priority: .userInitiated, modelRetention: .lingering))
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        do {
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: module.parts) else { throw FlightFault.deaf.traced("speech format") }
            try await analyzer.prepareToAnalyze(in: format)
            try await analyzer.start(inputSequence: stream)
            let late = lock.withLock {
                self.format = format
                if format.sampleRate != Self.own.sampleRate || format.commonFormat != .pcmFormatInt16 || format.channelCount != 1 {
                    converter = AVAudioConverter(from: Self.own, to: format)
                }
                self.input = input
                self.analyzer = analyzer
                return closed
            }
            if late { throw CancellationError() }
        } catch {
            input.finish()
            await analyzer.cancelAndFinishNow()
            throw error is FlightFault || error is CancellationError ? error : Self.broken(error)
        }
        let read = Task { [weak self] in
            do {
                try await module.read { self?.hear($0, $1, $2) }
                self?.feed.finish(throwing: FlightFault.deaf.traced("speech ended"))
            } catch { self?.feed.finish(throwing: Self.broken(error)) }
        }
        let watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self else { return }
                self.look()
            }
        }
        lock.withLock { jobs += [read, watch] }
    }
    private static func broken(_ error: Error) -> FlightFault { .deaf.traced("speech \((error as NSError).domain) \((error as NSError).code)") }

    func send(_ data: Data) {
        lock.withLock {
            guard let input, let format, let buffer = buffer(data, for: format) else { return }
            sound += Double(buffer.frameLength) / format.sampleRate
            input.yield(AnalyzerInput(buffer: buffer))
        }
    }
    private func buffer(_ data: Data, for format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let count = AVAudioFrameCount(data.count / 2)
        guard count > 0, let piece = AVAudioPCMBuffer(pcmFormat: converter == nil ? format : Self.own, frameCapacity: count), let samples = piece.int16ChannelData?[0] else { return nil }
        piece.frameLength = count
        data.copyBytes(to: UnsafeMutableRawBufferPointer(start: samples, count: Int(count) * 2))
        guard let converter else { return piece }
        guard let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(count) * format.sampleRate / Self.own.sampleRate) + 64) else { return nil }
        var given = false
        converter.convert(to: result, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : piece
        }
        return result.frameLength > 0 ? result : nil
    }

    private func hear(_ text: String, _ final: Bool, _ end: Double) {
        let words = lock.withLock { turn.hear(text, final: final, through: end, at: now) ? turn.words : nil }
        if let words { feed.yield(HeardWords(text: words, final: false, finished: 0)) }
    }
    private func look() {
        let last = loud()
        switch lock.withLock({ turn.step(at: now, loud: last, sound: sound) }) {
        case .wait: break
        case .done(let text): feed.yield(HeardWords(text: text, final: true, finished: 1))
        case .settle(let end):
            guard let analyzer = lock.withLock({ analyzer }) else { return }
            Task { [weak self] in
                try? await analyzer.finalize(through: CMTime(seconds: end, preferredTimescale: 48_000))
                guard let self else { return }
                self.lock.withLock { self.turn.answered(at: self.now) }
            }
        }
    }
    func next() async throws -> HeardWords? {
        for try await words in heard { return words }
        throw CancellationError()
    }
    func close() {
        let (old, input, jobs) = lock.withLock {
            defer { closed = true; analyzer = nil; self.input = nil; self.jobs = [] }
            return (analyzer, self.input, self.jobs)
        }
        jobs.forEach { $0.cancel() }
        input?.finish()
        feed.finish(throwing: CancellationError())
        if let old { Task { await old.cancelAndFinishNow() } }
    }
}
