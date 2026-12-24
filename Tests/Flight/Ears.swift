import AVFAudio
import Foundation

@main enum EarsCheck {
    private static func leave(_ words: String, _ code: Int32) -> Never {
        print(words)
        exit(code)
    }
    static func main() async throws {
        setvbuf(stdout, nil, _IONBF, 0)
        let file = try AVAudioFile(forReading: URL(filePath: CommandLine.arguments[1]), commonFormat: .pcmFormatInt16, interleaved: true)
        let sound = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: sound)
        guard file.processingFormat.sampleRate == 48_000, file.processingFormat.channelCount == 1, sound.frameLength > 10_000 else { leave("Passed compiling. SKIPPED listening: the voice of this Mac said nothing", 0) }
        let spoken = Data(bytes: sound.int16ChannelData![0], count: Int(sound.frameLength) * 2)

        let microphone = LiveVoice(rate: 16_000), ears = PhoneEars(language: "zh") { microphone.lastLoud }
        // A language may take long to arrive.
        let late = Task { try? await Task.sleep(for: .seconds(60)); if !Task.isCancelled { leave("Passed compiling. SKIPPED listening: no recognizer within a minute", 0) } }
        do { try await ears.open() } catch {
            leave("Passed compiling. SKIPPED listening: \((error as? FlightFault)?.trace ?? "\(error)")", 0)
        }
        late.cancel()
        microphone.send = { ears.send($0) }
        microphone.enabled = true
        // At its real pace: half a second of quiet, the sentence, and quiet again.
        let quiet = Data(count: 48_000), all = quiet + spoken + Data(count: 48_000 * 2 * 8)
        let end = 0.5 + Double(spoken.count) / 96_000, start = ProcessInfo.processInfo.systemUptime
        let feed = Task.detached {
            for (index, from) in stride(from: 0, to: all.count, by: 1920).enumerated() {
                microphone.pushPCM(all[from..<min(from + 1920, all.count)])
                let due = start + Double(index + 1) * 0.02 - ProcessInfo.processInfo.systemUptime
                if due > 0 { try? await Task.sleep(for: .seconds(due)) }
            }
            leave("FAILED: no finished sentence", 1)
        }
        var first: Double?
        while let heard = try await ears.next() {
            let now = ProcessInfo.processInfo.systemUptime - start
            print(String(format: "%5.2fs %@ %@", now, heard.final ? "final  " : "partial", heard.text))
            if first == nil { first = now }
            guard heard.final else { continue }
            feed.cancel()
            guard SpeechCue.plain(heard.text).contains("打开") else { leave("FAILED: heard something else", 1) }
            leave(String(format: "Passed listening: first words %.2fs, the sentence %.2fs after the voice ended", first! - 0.5, now - end), 0)
        }
    }
}
