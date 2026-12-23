import AppKit
import Vision

/// Reads the stills of the Chinese app back. Fails when a page is still in
/// English, and lists every text that was cut off, for a person to look at.
/// swift Tests/Flight/Stills.swift <folder>
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let stills = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
guard !stills.isEmpty else { print("There are no stills in \(folder.path)"); exit(1) }

func chinese(_ text: String) -> Int { text.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count }

var failed = false
for still in stills {
    guard let image = NSImage(contentsOf: still)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        print("FAIL \(still.lastPathComponent): not a picture"); failed = true; continue
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["zh-Hans", "en-US"]
    try VNImageRequestHandler(cgImage: image).perform([request])
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    let signs = lines.map(chinese).reduce(0, +)
    // A sentence of four or more words with no Chinese in it was not translated.
    let english = lines.filter { chinese($0) == 0 && $0.split(separator: " ").filter { $0.count > 1 && $0.allSatisfy(\.isLetter) }.count >= 4 }
    let cut = lines.filter { $0.hasSuffix("…") || $0.hasSuffix("...") }
    let ok = signs >= 8
    if !ok { failed = true }
    print("\(ok ? "ok" : "FAIL") \(still.lastPathComponent): \(signs) Chinese characters")
    print("   " + lines.joined(separator: " | "))
    if !english.isEmpty { print("   English: " + english.joined(separator: " | ")) }
    if !cut.isEmpty { print("   Cut off: " + cut.joined(separator: " | ")) }
}
exit(failed ? 1 : 0)
