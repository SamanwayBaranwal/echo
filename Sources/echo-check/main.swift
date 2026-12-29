import FlowCore
import FlowUI
import Foundation

let args = CommandLine.arguments
func library() -> ModelLibrary {
    let models = URL(fileURLWithPath: "Models")
    return ModelLibrary(bundled: models, downloads: URL(fileURLWithPath: ProcessInfo.processInfo.environment["ECHO_DOWNLOADS"] ?? NSTemporaryDirectory() + "echo-models"))
}

switch args.dropFirst().first {
case "langs":
    // echo-check langs <vad> <model.tzf>
    print(SpeechEngine.languages(inModel: args[3], vad: args[2]).joined(separator: ","))
case "wav":
    // echo-check wav <languages> <vocabulary> <file>…
    let engine = SpeechEngine(library: library())
    let langs = args[2].split(separator: ",").map(String.init), vocab = args[3].split(separator: ",").map(String.init)
    for f in args.dropFirst(4) {
        let pcm = try Resampler.file(URL(fileURLWithPath: f))
        let t = Date()
        let r = try await engine.transcribe(pcm, languages: langs, vocabulary: vocab)
        let asr = Date().timeIntervalSince(t)
        let light = TextProcessor.clean(r.text, language: r.language)
        let t2 = Date()
        let smart = await AIEditor.cleanup(light, language: r.language)
        print(String(format: "%@ | %.1fs audio, speech %.2fs, AI %.2fs | %@\n  raw   %@\n  light %@\n  smart %@", (f as NSString).lastPathComponent,
                     Double(pcm.count) / 16000, asr, Date().timeIntervalSince(t2), r.language, r.text, light, smart ?? "(kept light)"))
    }
case "bench":
    // echo-check bench <whisper|tiny> <language> <tsv of path, text> [max seconds of each clip, for language detection only]
    let engine = SpeechEngine(library: library())
    engine.useWhisper = args[2] == "whisper"
    let rows = try String(contentsOfFile: args[4], encoding: .utf8).split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
    func words(_ s: String) -> [String] {
        String(s.lowercased().precomposedStringWithCanonicalMapping.unicodeScalars.map {
            CharacterSet.letters.union(.nonBaseCharacters).union(.decimalDigits).contains($0) || $0 == "'" ? Character($0) : " " }).split(separator: " ").map(String.init)
    }
    _ = try await engine.transcribe([Float](repeating: 0.001, count: 16000), languages: [args[3]], vocabulary: [])
    var errors = 0, total = 0, times: [Double] = [], detected = [2: 0, 4: 0]
    for (i, r) in rows.enumerated() {
        let pcm = try Resampler.file(URL(fileURLWithPath: r[0]))
        let t = Date()
        let got = try await engine.transcribe(pcm, languages: [args[3]], vocabulary: []).text
        times.append(Date().timeIntervalSince(t))
        let a = words(r[1]), b = words(got)
        var d = Array(0...b.count)
        for x in a.indices { var prev = d[0]; d[0] = x + 1; for y in b.indices { let c = d[y + 1]; d[y + 1] = min(c + 1, d[y] + 1, prev + (a[x] == b[y] ? 0 : 1)); prev = c } }
        errors += d[b.count]; total += a.count
        for n in detected.keys where engine.detect(Array(pcm.dropFirst(8000).prefix(16000 * n)), among: ["en", "hi"]) == args[3] { detected[n]! += 1 }
        if i < 3 { print("  want \(r[1])\n  got  \(got)") }
    }
    print(String(format: "%@ %@: %.1f%% word errors, median %.2fs, slowest %.2fs per clip; language detected from 2s: %d/%d, 4s: %d/%d", args[2], args[3],
                 100 * Double(errors) / Double(total), times.sorted()[times.count / 2], times.max()!, detected[2]!, rows.count, detected[4]!, rows.count))
case "lid":
    // echo-check lid <language> <tsv>: language choice on the first seconds of each clip
    let engine = SpeechEngine(library: library())
    let rows = try String(contentsOfFile: args[3], encoding: .utf8).split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
    for n in [1.0, 2.0, 3.0, 6.0] {
        var old = 0, new = 0, wrong: [String] = [], time = 0.0
        for r in rows {
            let pcm = Array(try Resampler.file(URL(fileURLWithPath: r[0])).dropFirst(r[0].contains("/real/") ? 12000 : 0).prefix(Int(16000 * n)))
            if engine.detect(pcm, among: ["en", "hi"]) == args[2] { old += 1 }
            let t = Date()
            if engine.choose(pcm, among: ["en", "hi"]) == args[2] { new += 1 } else { wrong.append(String(format: "%.2f", engine.lastShare)) }
            time += Date().timeIntervalSince(t)
        }
        print(args[2], "\(n)s: detector \(old)/\(rows.count), with script check \(new)/\(rows.count),", String(format: "%.0fms", 1000 * time / Double(rows.count)), "| Latin share when wrong:", wrong.joined(separator: " "))
    }
case "roman":
    print(Hinglish.romanize(args[2]))
case "ai":
    for t in args.dropFirst(2) {
        let start = Date()
        let r = await AIEditor.cleanup(t, language: "en")
        print(String(format: "%.2fs  %@\n   ->  %@", Date().timeIntervalSince(start), t, r ?? "(kept as is)"))
    }
case "command":
    print(await AIEditor.command(args[2], selection: args.count > 3 ? args[3] : nil) ?? "(failed)")
case "snapshot":
    await Snapshot.render(to: URL(fileURLWithPath: args[2]))
case "download-large":
    try await library().downloadWhisper { p in if Int(p * 1000) % 100 == 0 { print(Int(p * 100), terminator: " ") } }
    print("\ninstalled", library().file(ModelLibrary.whisperFile) != nil)
case "download":
    let lib = library()
    guard let p = lib.pack(for: args[2]) else { fatalError("unknown language") }
    try await lib.download(p)
    print("installed", p.id, lib.isInstalled(p))
default:
    runTests()
}
