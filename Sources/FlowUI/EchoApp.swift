import AppKit
import FlowCore
import SwiftUI

public struct EchoApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @Environment(\.openWindow) private var openWindow
    public init() {}

    @MainActor final class Delegate: NSObject, NSApplicationDelegate {
        let model = AppModel(models: Bundle.main.resourceURL!.appendingPathComponent("Models"))
        var bar: FlowBarPanel?
        func applicationDidFinishLaunching(_ n: Notification) {
            model.launch()
            bar = FlowBarPanel(model: model)
        }
        func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
    }

    public var body: some Scene {
        Window("Echo", id: "main") { MainWindow(model: delegate.model) }
            .defaultSize(width: 940, height: 660)
        MenuBarExtra("Echo", systemImage: "waveform") {
            Button("Open Echo") { openWindow(id: "main"); NSApp.activate() }
            Button("Start Hands-Free Dictation") { delegate.model.startHandsFree() }
            Button("Paste Last Dictation") { delegate.model.pasteLast() }
            LanguageMenu(model: delegate.model)
            Divider()
            Button("Quit Echo") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }
}

struct LanguageMenu: View {
    @ObservedObject var model: AppModel
    var body: some View {
        if model.settings.languages.count > 1 {
            Picker("Language", selection: $model.settings.lockedLanguage) {
                Text("Detect Automatically").tag(String?.none)
                ForEach(model.settings.languages, id: \.self) { Text(Languages.name($0)).tag(String?.some($0)) }
            }
        }
    }
}

/// Renders every page with sample data to PNG files, for checking the design without driving the real app.
@MainActor public enum Snapshot {
    public static func render(to dir: URL) async {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let data = FileManager.default.temporaryDirectory.appendingPathComponent("echo-snapshot-\(UUID().uuidString)")
        let m = AppModel(dataDirectory: data, models: URL(fileURLWithPath: "Models"))
        m.hasMicrophone = true
        m.hasAccessibility = true
        m.settings.languages = ["en", "hi"]
        let samples = [("Can you send the report on Wednesday? What time is the meeting?", "Slack", 5.0, 300.0),
                       ("For the launch, we need:\n- The landing page\n- The email campaign\n- The demo video", "Mail", 7, 4000),
                       ("Running ten minutes late, sorry", "Messages", 2, 90000)]
        for s in samples {
            m.history.append(HistoryItem(date: Date(timeIntervalSinceNow: -s.3), text: s.0, raw: s.0, app: s.1, language: "en", seconds: s.2))
            m.stats.add(text: s.0, seconds: s.2, date: Date(timeIntervalSinceNow: -s.3))
        }
        m.dictionary = [.init(word: "Supabase", misheard: ["super base"]), .init(word: "Kubernetes")]
        m.snippets = [.init(trigger: "my calendar link", expansion: "https://cal.example.com/me")]
        m.notes = [Note(text: "Ideas for the launch\n\nStart with the demo, then the price.")]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fresh = AppModel(dataDirectory: data.appendingPathComponent("fresh"), models: URL(fileURLWithPath: "Models"))
        await shoot(MainWindow(model: fresh), 940, 660, false, dir.appendingPathComponent("first-run.png"))
        fresh.hasMicrophone = true
        fresh.hasAccessibility = true
        fresh.largeProgress = 0.42
        await shoot(MainWindow(model: fresh), 940, 660, false, dir.appendingPathComponent("first-try.png"))
        for p in Page.allCases {
            await shoot(MainWindow(model: m, page: p), 940, 660, p == .style, dir.appendingPathComponent("\(p.rawValue).png"))
        }
        m.levels = (0..<14).map { Float(abs(sin(Double($0) * 0.9))) }
        let bars: [(String, AppModel.Phase, Bool, Bool)] = [("idle", .idle, false, false), ("hold", .recording, false, false),
            ("handsfree", .recording, true, false), ("command", .recording, false, true), ("writing", .processing, false, false),
            ("message", .message("Didn’t catch that"), false, false)]
        for (n, ph, hf, cmd) in bars {
            m.phase = ph; m.handsFree = hf; m.commandMode = cmd
            await shoot(FlowBar(model: m), 380, 64, false, dir.appendingPathComponent("bar-\(n).png"))
        }
    }
    private static func shoot<V: View>(_ v: V, _ w: CGFloat, _ h: CGFloat, _ dark: Bool, _ url: URL) async {
        let win = NSWindow(contentRect: .init(x: -5000, y: -5000, width: w, height: h), styleMask: .borderless, backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: v)
        host.frame = .init(x: 0, y: 0, width: w, height: h)
        win.contentView = host
        try? await Task.sleep(for: .milliseconds(350))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
