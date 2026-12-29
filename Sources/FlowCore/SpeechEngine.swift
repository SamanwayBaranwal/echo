import CTinyASR
import CryptoKit
import Foundation

public struct FlowError: LocalizedError {
    public let message: String
    public init(_ m: String) { message = m }
    public var errorDescription: String? { message }
}

public struct LanguagePack: Identifiable, Hashable, Sendable {
    public let id: String          // file name without extension, e.g. "en-ru-uk"
    public let sha256: String      // of the .tzf.gz
    public let bytes: Int
    public let languages: [String]
}

public enum Languages {
    public static func name(_ code: String) -> String {
        let special = ["ku-Sorani": "Kurdish (Sorani)", "ku-Kurmanji": "Kurdish (Kurmanji)", "ja-Hira": "Japanese (Hiragana)",
                       "ja-Kana": "Japanese (Katakana)", "yue": "Cantonese", "hi": "Hindi (with English words)", "hi-Deva": "Hindi (Devanagari only)",
                       "mr": "Marathi (with English words)", "mr-Deva": "Marathi (Devanagari only)", "sr_latn": "Serbian (Latin)",
                       "no-Bokmål": "Norwegian (Bokmål)", "no-Nynorsk": "Norwegian (Nynorsk)", "ar-Levantine": "Arabic (Levantine)",
                       "ar-Gulf": "Arabic (Gulf)", "uz-Latin-Russian": "Uzbek (Latin, with Russian)"]
        return special[code] ?? Locale(identifier: "en").localizedString(forIdentifier: code) ?? code
    }
    public static let all: [String] = Array(Set(LanguagePack.catalog.flatMap(\.languages))).sorted { name($0) < name($1) }

    /// The pack for a language: one that is already on disk if possible, else the first that has it.
    public static func pack(for code: String, installed: (LanguagePack) -> Bool) -> LanguagePack? {
        let c = LanguagePack.catalog.filter { $0.languages.contains(code) }
        return c.first(where: installed) ?? c.first
    }
}

/// Where model files live: inside the app (English) or downloaded to Application Support.
public struct ModelLibrary {
    public let bundled: URL
    public let downloads: URL
    public init(bundled: URL, downloads: URL) {
        self.bundled = bundled; self.downloads = downloads
        try? FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
    }
    public func file(_ name: String) -> URL? {
        [bundled, downloads].map { $0.appendingPathComponent(name) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
    public func isInstalled(_ p: LanguagePack) -> Bool { file(p.id + ".tzf") != nil }
    public func pack(for language: String) -> LanguagePack? { Languages.pack(for: language, installed: isInstalled) }

    public static let whisperFile = "thewhisper-large-v3-turbo-q8_0.bin"
    public static let whisperBytes: Int64 = 874_207_906
    static let whisperSHA = "7607eb47d5fe50ff9a5994cbbb3e585649ff77536471df29314a46cbac6aef2e"
    static let whisperSource = "https://huggingface.co/cstr/thewhisper-large-v3-turbo-GGML/resolve/6ca65424f45f7b73365e2808cfa74d7d62cc3be8/"
    static let source = "https://raw.githubusercontent.com/dkaraush/tinyasr/\(LanguagePack.commit)/models/"

    static func sha256(_ url: URL) throws -> String {
        let f = try FileHandle(forReadingFrom: url)
        defer { try? f.close() }
        var h = SHA256()
        while let d = try f.read(upToCount: 8 << 20), !d.isEmpty { h.update(data: d) }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The high-accuracy model. `progress` runs 0…1 on a background thread.
    public func downloadWhisper(progress: @escaping @Sendable (Double) -> Void) async throws {
        guard file(Self.whisperFile) == nil else { return }
        let part = downloads.appendingPathComponent(Self.whisperFile + ".part")
        try? FileManager.default.removeItem(at: part)
        try await Download(to: part, expected: Self.whisperBytes, progress: progress).run(URL(string: Self.whisperSource + Self.whisperFile)!)
        guard try Self.sha256(part) == Self.whisperSHA else {
            try? FileManager.default.removeItem(at: part)
            throw FlowError("The downloaded file was damaged. Please try again.")
        }
        try FileManager.default.moveItem(at: part, to: downloads.appendingPathComponent(Self.whisperFile))
    }

    public func download(_ p: LanguagePack) async throws {
        guard !isInstalled(p) else { return }
        let (tmp, resp) = try await URLSession.shared.download(from: URL(string: Self.source + p.id + ".tzf.gz")!)
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw FlowError("The download server refused the request.") }
        guard try Self.sha256(tmp) == p.sha256 else { throw FlowError("The downloaded file was damaged. Please try again.") }

        let part = downloads.appendingPathComponent(p.id + ".part")
        FileManager.default.createFile(atPath: part.path, contents: nil)
        let gunzip = Process()
        gunzip.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip")
        gunzip.arguments = ["-c"]
        gunzip.standardInput = try FileHandle(forReadingFrom: tmp)
        gunzip.standardOutput = try FileHandle(forWritingTo: part)
        try gunzip.run()
        gunzip.waitUntilExit()
        guard gunzip.terminationStatus == 0 else {
            try? FileManager.default.removeItem(at: part)
            throw FlowError("The language could not be unpacked. Is the disk full?")
        }
        try FileManager.default.moveItem(at: part, to: downloads.appendingPathComponent(p.id + ".tzf"))
    }
}

/// One large file with progress, straight to disk.
private final class Download: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let target: URL, expected: Int64, progress: @Sendable (Double) -> Void
    var done: CheckedContinuation<Void, Error>?
    var failure: Error?
    init(to: URL, expected: Int64, progress: @escaping @Sendable (Double) -> Void) { target = to; self.expected = expected; self.progress = progress }

    func run(_ url: URL) async throws {
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await withCheckedThrowingContinuation { c in done = c; session.downloadTask(with: url).resume() }
    }
    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten n: Int64, totalBytesExpectedToWrite: Int64) {
        progress(min(1, Double(n) / Double(expected)))
    }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo tmp: URL) {
        guard (t.response as? HTTPURLResponse)?.statusCode == 200 else { failure = FlowError("The download server refused the request."); return }
        do { try FileManager.default.moveItem(at: tmp, to: target) } catch { failure = error }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
        if let e = e ?? failure { done?.resume(throwing: e) } else { done?.resume() }
        done = nil
    }
}

/// TinyASR. All calls run on one queue: the library's objects are not thread-safe.
public final class SpeechEngine: @unchecked Sendable {
    public struct Result: Sendable { public var text: String; public var language: String }

    let library: ModelLibrary
    let queue = DispatchQueue(label: "echo.speech", qos: .userInteractive)
    var packs: [String: OpaquePointer] = [:]
    var lid: OpaquePointer?
    var whisper: WhisperModel?

    public init(library: ModelLibrary) { self.library = library }

    deinit {
        packs.values.forEach(tinyasr_free)
        tinylid_free(lid)
    }

    static var threads: UInt32 {
        var n: Int32 = 0, size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.perflevel0.physicalcpu", &n, &size, nil, 0) == 0, n > 0 else { return 4 }
        return UInt32(min(n, 4))
    }

    func load(_ language: String) throws -> OpaquePointer {
        guard let pack = library.pack(for: language), let url = library.file(pack.id + ".tzf") else {
            throw FlowError("\(Languages.name(language)) is not downloaded yet.")
        }
        if let m = packs[pack.id] { return m }
        var err = [CChar](repeating: 0, count: 512)
        guard let m = tinyasr_load_file(url.path, library.file("silero_vad.onnx")?.path, &err, err.count) else {
            throw FlowError("Could not load the speech model: \(String(cString: err))")
        }
        if let p = library.file("tinypar.tpar"), tinyasr_set_para_file(m, p.path, &err, err.count) != 1 {
            NSLog("Echo: paragraph model not loaded: \(String(cString: err))")
        }
        tinyasr_set_threads(m, Self.threads)
        packs[pack.id] = m
        return m
    }

    func loadDetector() {
        if lid == nil, let url = library.file("tinylid.bin"), let data = try? Data(contentsOf: url) {
            lid = data.withUnsafeBytes { tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, data.count) }
            if let v = library.file("silero_vad.onnx"), let vad = try? Data(contentsOf: v) {
                _ = vad.withUnsafeBytes { tinylid_set_vad(lid, $0.bindMemory(to: UInt8.self).baseAddress, vad.count) }
            }
            tinylid_set_threads(lid, Self.threads)
        }
    }

    /// Seconds of actual speech, so silence and noise are never "transcribed" into invented words.
    func speechSeconds(_ pcm: [Float]) -> Double {
        loadDetector()
        var out = [Float](repeating: 0, count: pcm.count)
        let n = tinylid_speech(lid, pcm, pcm.count, &out)
        return n < 0 ? Double(pcm.count) / 16000 : Double(n) / 16000
    }

    /// Hindi or English? Accents and short phrases fool the detector, but the Hindi model writes English words in
    /// English letters: a transcript that is nearly all English letters was English speech.
    public func choose(_ pcm: [Float], among languages: [String]) -> String {
        let guess = detect(pcm, among: languages)
        guard languages.contains("hi"), languages.contains("en"), guess == "hi" || guess == "en",
              let m = try? load("hi"), let text = try? tiny(m, Array(pcm.prefix(16000 * 12)), "hi", []) else { return guess }
        guard let share = Self.latinShare(text) else { return guess }
        lastShare = share
        return share >= 0.7 ? "en" : share <= 0.4 ? "hi" : guess
    }
    public private(set) var lastShare = 0.0

    /// The share of words written in Latin letters; nil without words.
    public static func latinShare(_ s: String) -> Double? {
        let w = s.split(whereSeparator: \.isWhitespace).compactMap { $0.unicodeScalars.first(where: CharacterSet.letters.contains) }
        return w.isEmpty ? nil : Double(w.filter { $0.value < 0x250 }.count) / Double(w.count)
    }

    public private(set) var lastConfidence: Float = 0
    public func detectAccurately(_ pcm: [Float], among languages: [String]) -> String? { accurate("en")?.detect(pcm, among: languages) }

    public func detect(_ pcm: [Float], among languages: [String]) -> String {
        loadDetector()
        var out = [CChar](repeating: 0, count: 64), p: Float = 0
        let ok = tinylid_detect(lid, pcm, pcm.count, languages.joined(separator: ","), &out, out.count, &p)
        lastConfidence = ok == 1 ? p : 0
        return ok == 1 ? String(cString: out) : languages[0]
    }

    /// The high-accuracy model, when it is on disk and speaks this language.
    func accurate(_ language: String) -> WhisperModel? {
        guard prefersWhisper(language), let url = library.file(ModelLibrary.whisperFile) else { return nil }
        if whisper == nil { whisper = try? WhisperModel(path: url.path) }
        return whisper
    }
    public var useWhisper = true
    public var whisperForHindi = false

    /// TinyASR matches or beats it on Indian languages, at a quarter of the time (echo-check bench).
    static let indic: Set<String> = ["hi", "mr", "ur", "bn", "ta", "te", "kn", "ml", "gu", "pa", "or", "as", "si"]
    func prefersWhisper(_ language: String) -> Bool {
        let b = WhisperModel.base(language)
        return useWhisper && WhisperModel.supports(language) && (!Self.indic.contains(b) || (b == "hi" && whisperForHindi))
    }
    public var hasWhisper: Bool { library.file(ModelLibrary.whisperFile) != nil }
    /// Whether a language works right now, with whichever model is on disk.
    public func isReady(_ l: String) -> Bool {
        (hasWhisper && prefersWhisper(l)) || (library.pack(for: l).map(library.isInstalled) ?? false)
    }

    /// Loads the models ahead of the first dictation.
    public func warmUp(_ languages: [String]) {
        queue.async {
            self.loadDetector()
            languages.forEach { _ = self.accurate($0); _ = try? self.load($0) }
        }
    }

    public func transcribe(_ pcm: [Float], languages: [String], vocabulary: [String]) async throws -> Result {
        try await withCheckedThrowingContinuation { c in
            queue.async { c.resume(with: Swift.Result { try self.run(pcm, languages, vocabulary) }) }
        }
    }

    func run(_ pcm: [Float], _ languages: [String], _ vocabulary: [String]) throws -> Result {
        let usable = languages.filter(isReady)
        guard let first = usable.first else { throw FlowError("No language is downloaded yet. Open Echo and pick one.") }
        let lang = usable.count > 1 ? choose(pcm, among: usable) : first
        if let w = accurate(lang) {
            guard speechSeconds(pcm) > 0 else { return Result(text: "", language: lang) }
            // A word or a short phrase: TinyASR is as accurate and answers at once.
            if pcm.count < 4 * 16000, let m = try? load(lang) {
                let t = try tiny(m, pcm, lang, vocabulary)
                if !t.isEmpty { return Result(text: t, language: lang) }
            }
            return Result(text: w.transcribe(pcm, language: lang, vocabulary: vocabulary), language: lang)
        }
        return Result(text: try tiny(try load(lang), pcm, lang, vocabulary), language: lang)
    }

    private func tiny(_ m: OpaquePointer, _ pcm: [Float], _ lang: String, _ vocabulary: [String]) throws -> String {
        var err = [CChar](repeating: 0, count: 512)
        guard let f = tinyasr_file_new(m, lang, 0, &err, err.count) else { throw FlowError(String(cString: err)) }
        defer { tinyasr_file_free(f) }
        if !vocabulary.isEmpty { tinyasr_file_set_context(f, vocabulary.joined(separator: ", "), nil, nil, 0) }

        var text = ""
        func drain() {
            while let json = tinyasr_file_next(f) {
                struct Word: Decodable { var text: String; var join: Bool? }
                guard let words = try? JSONDecoder().decode([Word].self, from: Data(String(cString: json).utf8)) else { continue }
                for w in words {
                    if w.text == "\n" || w.text == "\n\n" { text += w.text; continue }
                    text += (text.isEmpty || text.last!.isNewline || w.join == true ? "" : " ") + w.text
                }
            }
        }
        pcm.withUnsafeBufferPointer { b in
            var i = 0
            while i < b.count {
                let n = min(16000 * 10, b.count - i)
                tinyasr_file_push(f, b.baseAddress! + i, n)
                drain()
                i += n
            }
        }
        tinyasr_file_finish(f)
        drain()
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Languages named by a model file (used to generate the catalog).
    public static func languages(inModel path: String, vad: String) -> [String] {
        guard let m = tinyasr_load_file(path, vad, nil, 0) else { return [] }
        defer { tinyasr_free(m) }
        return (0..<tinyasr_lang_count(m)).compactMap { tinyasr_lang(m, $0).map { String(cString: $0) } }
    }
}
