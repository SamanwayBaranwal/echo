import AppKit
import AVFoundation
import FlowCore
import os
import ServiceManagement
import SwiftUI

@MainActor public final class AppModel: ObservableObject {
    enum Phase: Equatable { case idle, recording, processing, message(String) }

    @Published var phase = Phase.idle
    @Published var handsFree = false
    @Published var commandMode = false
    @Published var levels = [Float](repeating: 0, count: 14)

    @Published var settings: FlowSettings { didSet { disk.save("settings", settings); apply(old: oldValue) } }
    @Published var dictionary: [DictionaryEntry] { didSet { disk.save("dictionary", dictionary) } }
    @Published var snippets: [Snippet] { didSet { disk.save("snippets", snippets) } }
    @Published var history: [HistoryItem] { didSet { disk.save("history", history) } }
    @Published var notes: [Note] { didSet { disk.save("notes", notes) } }
    @Published var stats: Stats { didSet { disk.save("stats", stats) } }

    @Published var hasAccessibility = false
    @Published var hasMicrophone = false
    @Published var wisprRunning = false
    @Published var downloading: Set<String> = []
    @Published var downloadError: String?
    @Published var largeProgress: Double?        // while the high-accuracy model downloads

    let disk: Disk
    let library: ModelLibrary
    let engine: SpeechEngine
    let recorder = AudioRecorder()
    let audioQueue = DispatchQueue(label: "echo.audio", qos: .userInteractive)
    let hotkeys = HotkeyMonitor()
    private var targetApp: NSRunningApplication?
    private var job = 0                 // a finished job whose number is stale was cancelled
    private var lastText: String?
    private var timer: Timer?

    public init(dataDirectory: URL = Disk.appSupport, models: URL) {
        disk = Disk(dir: dataDirectory)
        library = ModelLibrary(bundled: models, downloads: dataDirectory.appendingPathComponent("Models"))
        engine = SpeechEngine(library: library)
        settings = disk.load("settings", FlowSettings())
        dictionary = disk.load("dictionary", [])
        snippets = disk.load("snippets", [])
        history = disk.load("history", [])
        notes = disk.load("notes", [])
        stats = disk.load("stats", Stats())
    }

    private func apply(old: FlowSettings) {
        hotkeys.choice = settings.hotkey
        engine.whisperForHindi = settings.whisperForHindi
        if old.microphoneUID != settings.microphoneUID { readyMicrophone() }
        if old.whisperForHindi != settings.whisperForHindi { engine.warmUp(settings.languages) }
        if let l = settings.lockedLanguage, !settings.languages.contains(l) { settings.lockedLanguage = nil }
    }
    private func readyMicrophone() {
        guard hasMicrophone else { return }
        let uid = settings.microphoneUID
        audioQueue.async { [recorder] in recorder.makeReady(microphoneUID: uid) }
    }
    private let log = Logger(subsystem: "local.murmur.dictation", category: "timing")

    // MARK: Start-up and permissions

    public func launch() {
        hotkeys.choice = settings.hotkey
        hotkeys.onAction = { [weak self] in self?.handle($0) }
        hotkeys.onPasteLast = { [weak self] in self?.pasteLast() }
        hotkeys.isBusy = { [weak self] in self?.phase == .processing }
        recorder.onLevel = { [weak self] v in
            DispatchQueue.main.async { guard let self else { return }; self.levels.removeFirst(); self.levels.append(v) }
        }
        lastText = history.first?.text
        engine.whisperForHindi = settings.whisperForHindi
        engine.warmUp(settings.languages)
        refresh()
        timer = .scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
    }

    func refresh() {
        func set<T: Equatable>(_ k: ReferenceWritableKeyPath<AppModel, T>, _ v: T) { if self[keyPath: k] != v { self[keyPath: k] = v } }
        let trusted = AXIsProcessTrusted()
        set(\.hasAccessibility, trusted ? hotkeys.start() : false)
        let hadMicrophone = hasMicrophone
        set(\.hasMicrophone, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        if hasMicrophone, !hadMicrophone { readyMicrophone() }
        set(\.wisprRunning, !NSRunningApplication.runningApplications(withBundleIdentifier: "com.electron.wispr-flow").isEmpty)
    }

    func requestMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { self.refresh() } }
        } else { open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") }
    }
    func requestAccessibility() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
    func open(_ url: String) { NSWorkspace.shared.open(URL(string: url)!) }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { newValue ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { flash("Could not change the login item") }
            objectWillChange.send()
        }
    }

    // MARK: Dictation

    private func handle(_ a: HotkeyLogic.Action) {
        switch a {
        case .start(let command): start(command: command)
        case .lock: if phase == .recording { handsFree = true }
        case .command: if phase == .recording { commandMode = true }
        case .finish: finish()
        case .cancel: cancel()
        case .none: break
        }
    }

    func startHandsFree() {
        guard phase != .recording, phase != .processing else { return }
        start(command: false)
        guard phase == .recording else { return }
        handsFree = true
        hotkeys.logic.startedHandsFree()
    }

    private func start(command: Bool) {
        guard phase != .processing, phase != .recording else { hotkeys.logic.reset(); return }
        guard hasMicrophone else {
            hotkeys.logic.reset()
            requestMicrophone()
            return flash("Echo needs the microphone")
        }
        job += 1
        let j = job
        targetApp = NSWorkspace.shared.frontmostApplication
        commandMode = command
        handsFree = false
        levels = .init(repeating: 0, count: levels.count)
        phase = .recording
        play("Tink")
        if settings.cleanup == .smart { AIEditor.prewarm() }
        let uid = settings.microphoneUID
        audioQueue.async { [recorder] in
            do { try recorder.start(microphoneUID: uid) } catch {
                DispatchQueue.main.async {
                    guard self.job == j else { return }
                    self.hotkeys.logic.reset()
                    self.flash(error.localizedDescription)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20 * 60) { [weak self] in
            if let self, self.job == j, self.phase == .recording { self.finish() }
        }
    }

    func cancel() {
        guard phase == .recording || phase == .processing else { return }
        job += 1
        hotkeys.logic.reset()
        audioQueue.async { [recorder] in _ = recorder.stop() }
        phase = .idle
    }

    func finish() {
        guard phase == .recording else { return }
        hotkeys.logic.reset()
        phase = .processing
        play("Pop")
        let j = job, command = commandMode, app = targetApp, released = Date()
        let languages = settings.lockedLanguage.map { [$0] } ?? settings.languages
        Task {
            let pcm: [Float] = await withCheckedContinuation { c in audioQueue.async { [recorder] in c.resume(returning: recorder.stop(tail: 0.15)) } }
            readyMicrophone()
            guard pcm.count > 16000 / 3 else { return done(j, "Didn’t catch that") }
            do {
                let r = try await engine.transcribe(pcm, languages: languages, vocabulary: dictionary.map(\.word))
                let heard = Date()
                guard j == job else { return }
                guard !r.text.isEmpty else { return done(j, "Didn’t catch that") }
                let text: String
                if command {
                    let instruction = TextProcessor.clean(r.text, language: r.language)
                    let selected = await TextTarget.selection()
                    guard let out = await AIEditor.command(instruction, selection: selected) else {
                        return done(j, AIEditor.status.ok ? "That edit didn’t work" : AIEditor.status.message)
                    }
                    text = out
                } else {
                    text = await polish(r, app: app)
                }
                guard j == job else { return }
                guard !text.isEmpty else { return done(j, "Didn’t catch that") }
                record(HistoryItem(text: text, raw: r.text, app: app?.localizedName, language: r.language,
                                   seconds: Double(pcm.count) / 16000))
                phase = .idle
                log.notice("mic \(self.recorder.startDelay)ms, audio \(Double(pcm.count) / 16000, format: .fixed(precision: 1))s \(r.language, privacy: .public), speech \(Int(heard.timeIntervalSince(released) * 1000))ms, cleanup \(Int(Date().timeIntervalSince(heard) * 1000))ms")
                await insert(text, language: r.language, asIs: command)
            } catch { done(j, error.localizedDescription) }
        }
    }

    private func polish(_ r: SpeechEngine.Result, app: NSRunningApplication?) async -> String {
        var t = r.text
        if settings.cleanup != .off { t = TextProcessor.clean(t, language: r.language) }
        if settings.cleanup == .smart, AIEditor.isUseful(t), let better = await AIEditor.cleanup(t, language: r.language) { t = better }
        if settings.hinglish, r.language.hasPrefix("hi") { t = Hinglish.romanize(t) }
        t = Continuation.openEnding(t)
        t = TextProcessor.applyTone(t, settings.tone(.of(bundleID: app?.bundleIdentifier)))
        t = TextProcessor.applyDictionary(t, dictionary)
        return TextProcessor.applySnippets(t, snippets)
    }

    private func record(_ item: HistoryItem) {
        lastText = item.text
        stats.add(text: item.text, seconds: item.seconds)
        if settings.saveHistory { history = Array(([item] + history).prefix(5000)) }
    }

    private func done(_ j: Int, _ message: String) { if j == job { flash(message) } }

    func flash(_ m: String) {
        phase = .message(m)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in if self?.phase == .message(m) { self?.phase = .idle } }
    }

    func pasteLast() {
        guard let t = lastText else { return flash("Nothing to paste yet") }
        Task { await insert(t, language: "en", asIs: true) }
    }

    /// Types the text so that it carries on from whatever is before the cursor.
    private func insert(_ text: String, language: String, asIs: Bool) async {
        let app = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
        var edit = Continuation.Edit(text)
        if !asIs {
            let seen = TextTarget.context(), mine = hotkeys.tail.before(app: app)
            // An app that reports an empty field may simply not know; what Echo typed there a moment ago is certain.
            let before = seen?.before.isEmpty == false ? seen?.before : mine?.text ?? seen?.before
            edit = Continuation.join(text, before: before, after: seen?.after, justTyped: mine?.untouched ?? false,
                                     language: language, keep: dictionary.map(\.word))
            log.notice("cursor: \(seen?.before.isEmpty == false ? "app" : mine != nil ? "memory" : "unknown", privacy: .public)")
        }
        hotkeys.tail.delete(edit.deleteBefore)
        hotkeys.tail.typed(edit.text, app: app)
        await TextTarget.paste(edit.text, deleting: edit.deleteBefore)
    }

    func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    private func play(_ name: String) {
        guard settings.sounds, let s = NSSound(named: name)?.copy() as? NSSound else { return }
        s.volume = 0.35
        s.play()
    }

    // MARK: Languages

    func downloadLarge() {
        guard largeProgress == nil else { return }
        largeProgress = 0
        downloadError = nil
        Task {
            do {
                try await library.downloadWhisper { p in
                    DispatchQueue.main.async { if let old = self.largeProgress, p - old >= 0.01 { self.largeProgress = p } }
                }
                engine.warmUp(settings.languages)
            } catch { downloadError = "High-accuracy model: \(error.localizedDescription)" }
            largeProgress = nil
        }
    }

    func isReady(_ code: String) -> Bool { engine.isReady(code) }

    func toggle(_ code: String) {
        if settings.languages.contains(code) {
            if settings.languages.count > 1 { settings.languages.removeAll { $0 == code } }
            return
        }
        if isReady(code) { settings.languages.append(code); engine.warmUp([code]); return }
        guard let pack = library.pack(for: code), !downloading.contains(pack.id) else { return }
        downloading.insert(pack.id)
        downloadError = nil
        Task {
            do {
                try await library.download(pack)
                if !settings.languages.contains(code) { settings.languages.append(code) }
                engine.warmUp([code])
            } catch { downloadError = "\(Languages.name(code)): \(error.localizedDescription)" }
            downloading.remove(pack.id)
        }
    }
}
