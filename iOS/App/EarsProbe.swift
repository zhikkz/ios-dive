import AVFoundation
import Foundation

/// Whether a speech model writes down what it hears. It gets a sentence in the
/// voice of iOS, never its owner's.
enum EarsProbe {
    enum Outcome: Equatable { case heard(String, seconds: Double), nothing, failed(String) }
    private static let slowest = 20.0

    static func run(_ setup: RouterSetup) async -> Outcome {
        let chinese = setup.language.map { $0.hasPrefix("zh") } ?? HomeLanguage.chinese
        guard let sound = await say(chinese ? "打开地图，找一家附近的咖啡店。" : "Open Maps and find a coffee shop nearby.", in: chinese ? "zh-CN" : "en-US") else {
            return .failed(L("This iPhone couldn’t make the test sentence. Try again."))
        }
        let key = OwnVault.read(setup.server), server = setup.server, start = ContinuousClock.now
        do {
            let words: String
            if setup.streams { words = try await live(setup, key: key ?? "", sound) } else {
                // A computer at home may have to load the model first.
                let (reply, response) = try await URLSession(configuration: .ephemeral).data(for: setup.transcribe(sound, key: key, within: server.near ? 120 : 30), delegate: Straight())
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200 else { return .failed(FlightFault.declined(by: server.host, status: OwnServer.meant(status, reply), words: OwnServer.reason(reply)).message) }
                words = OwnServer.heard(reply) ?? ""
            }
            return words.contains(where: { $0.isLetter }) ? .heard(words, seconds: (ContinuousClock.now - start) / .seconds(1)) : .nothing
        } catch let fault as FlightFault { return .failed(fault.message) } catch {
            guard (error as? URLError)?.code != .timedOut else { return .failed(L("No answer in time.")) }
            let fault = FlightFault.silent(server, error)
            return .failed(([fault.message] + fault.steps.prefix(1)).joined(separator: " "))
        }
    }
    /// The same line as in a call. A pause after the sentence ends it.
    private static func live(_ setup: RouterSetup, key: String, _ sound: Data) async throws -> String {
        let ears = RouterEars(server: setup.server, key: key, model: setup.ears ?? "", language: setup.language)
        defer { ears.close() }
        let start = ContinuousClock.now
        let late = Task { try? await Task.sleep(for: .seconds(slowest)); if !Task.isCancelled { ears.close() } }
        defer { late.cancel() }
        do {
            try await ears.open()
            let whole = sound + Data(count: 48_000), piece = 1600
            for start in stride(from: 0, to: whole.count, by: piece) {
                ears.send(whole.subdata(in: start..<min(start + piece, whole.count)))
                try await Task.sleep(for: .milliseconds(10))
            }
            while let words = try await ears.next() { if words.final { return words.text } }
            return ""
        } catch {
            throw ContinuousClock.now - start > .seconds(slowest - 1) ? URLError(.timedOut) : error
        }
    }

    /// 16 kHz mono Int16, like the microphone of a call.
    @MainActor private static func say(_ words: String, in language: String) async -> Data? {
        let line = AVSpeechUtterance(string: words), speaker = AVSpeechSynthesizer()
        line.voice = AVSpeechSynthesisVoice(language: language)
        let (pieces, feed) = AsyncStream<AVAudioPCMBuffer>.makeStream()
        speaker.write(line) { buffer in
            // An empty one ends the sentence.
            guard let piece = buffer as? AVAudioPCMBuffer, piece.frameLength > 0 else { feed.finish(); return }
            feed.yield(piece)
        }
        let late = Task { try? await Task.sleep(for: .seconds(8)); feed.finish() }
        defer { late.cancel(); speaker.stopSpeaking(at: .immediate) }
        let wanted = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
        var sound = Data(), converter: AVAudioConverter?
        for await piece in pieces {
            if converter == nil { converter = AVAudioConverter(from: piece.format, to: wanted) }
            guard let converter, let result = AVAudioPCMBuffer(pcmFormat: wanted, frameCapacity: AVAudioFrameCount(Double(piece.frameLength) * 16_000 / piece.format.sampleRate) + 64) else { return nil }
            var given = false
            converter.convert(to: result, error: nil) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : piece
            }
            if let samples = result.int16ChannelData?[0] { sound += Data(bytes: samples, count: Int(result.frameLength) * 2) }
        }
        return sound.count > 16_000 ? sound + Data(count: 9_600) : nil
    }
}
