import FlowCore
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case home = "Home", dictionary = "Dictionary", snippets = "Snippets", style = "Style", scratchpad = "Scratchpad",
         languages = "Languages", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: "house"
        case .dictionary: "character.book.closed"
        case .snippets: "text.badge.plus"
        case .style: "textformat"
        case .scratchpad: "note.text"
        case .languages: "globe"
        case .settings: "gearshape"
        }
    }
}

struct MainWindow: View {
    @ObservedObject var model: AppModel
    @State var page: Page = .home

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Echo").font(.system(size: 17, weight: .semibold)).padding(.horizontal, 10).padding(.bottom, 14)
                ForEach(Page.allCases) { p in
                    Button { page = p } label: {
                        Label { Text(p.rawValue) } icon: { Image(systemName: p.icon).frame(width: 18) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 7).fill(page == p ? Color.primary.opacity(0.09) : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == p ? .isSelected : [])
                }
                Spacer()
                Text("Everything stays on this Mac").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10)
            }
            .padding(12).padding(.top, 8)
            .frame(width: 190)
            .background(Color(nsColor: .windowBackgroundColor))
            Divider()
            Group {
                switch page {
                case .home: HomePage(model: model, page: $page)
                case .dictionary: DictionaryPage(model: model)
                case .snippets: SnippetsPage(model: model)
                case .style: StylePage(model: model)
                case .scratchpad: ScratchpadPage(model: model)
                case .languages: LanguagesPage(model: model)
                case .settings: SettingsPage(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .textBackgroundColor))
        }
        .frame(minWidth: 780, minHeight: 520)
        .tint(.accent)
    }
}

struct PageLayout<Content: View>: View {
    let title: String, subtitle: String
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 24, weight: .semibold))
                    Text(subtitle).foregroundStyle(.secondary)
                }
                content
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

struct Empty: View {
    let text: String
    var body: some View { Text(text).foregroundStyle(.secondary).padding(.vertical, 24) }
}

// MARK: Home

struct HomePage: View {
    @ObservedObject var model: AppModel
    @Binding var page: Page
    @State private var search = ""

    private var days: [(Date, [HistoryItem])] {
        let items = search.isEmpty ? model.history : model.history.filter { $0.text.localizedCaseInsensitiveContains(search) }
        return Dictionary(grouping: items.prefix(300)) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }
    }
    private func title(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? "Today" : Calendar.current.isDateInYesterday(d) ? "Yesterday"
            : d.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    var body: some View {
        PageLayout(title: "Hold \(model.settings.hotkey.short) and speak",
                   subtitle: "Let go, and the text appears wherever your cursor is. Double-tap for hands-free.") {
            SetupCard(model: model)
            HStack(spacing: 8) {
                Image(systemName: "globe").foregroundStyle(.secondary)
                Text("Listening for " + (model.settings.lockedLanguage.map { [$0] } ?? model.settings.languages).map(Languages.name)
                    .formatted(.list(type: .and).locale(Locale(identifier: "en"))))
                Button("Change") { page = .languages }.controlSize(.small)
            }
            TryItBox(model: model)
            LargeModelRow(model: model)
            HStack(spacing: 32) {
                stat(model.stats.words.formatted(), "words")
                stat("\(model.stats.wpm)", "words per minute")
                stat("\(model.stats.streak())", "day streak")
            }
            if !model.history.isEmpty {
                TextField("Search history", text: $search).textFieldStyle(.roundedBorder)
            }
            if days.isEmpty { Empty(text: model.history.isEmpty ? "Your dictations will show up here." : "No matches.") }
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(days, id: \.0) { day, items in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title(day)).font(.headline).padding(.bottom, 6)
                        ForEach(items) { HistoryRow(model: model, item: $0); Divider() }
                    }
                }
            }
        }
    }
    private func stat(_ n: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(n).font(.system(size: 26, weight: .semibold)).monospacedDigit()
            Text(label).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }
}

struct HistoryRow: View {
    @ObservedObject var model: AppModel
    let item: HistoryItem
    @State private var hover = false
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading) {
                Text(item.date.formatted(date: .omitted, time: .shortened)).monospacedDigit()
                if let a = item.app { Text(a).font(.caption).lineLimit(1) }
            }.foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
            Text(item.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Button { model.copy(item.text) } label: { Image(systemName: "doc.on.doc") }.help("Copy").accessibilityLabel("Copy")
                Button { model.history.removeAll { $0.id == item.id } } label: { Image(systemName: "trash") }.help("Delete").accessibilityLabel("Delete")
            }.buttonStyle(.borderless).opacity(hover ? 1 : 0.35)
        }
        .padding(.vertical, 10).contentShape(Rectangle()).onHover { hover = $0 }
        .contextMenu {
            Button("Copy") { model.copy(item.text) }
            Button("Copy Without Cleanup") { model.copy(item.raw) }
        }
    }
}

struct SetupCard: View {
    @ObservedObject var model: AppModel
    var body: some View {
        if !model.hasMicrophone || !model.hasAccessibility || model.wisprRunning {
            VStack(alignment: .leading, spacing: 14) {
                if !model.hasMicrophone {
                    step("Allow the microphone", "So Echo can hear you while you dictate.", "Allow") { model.requestMicrophone() }
                }
                if !model.hasAccessibility {
                    step("Allow Accessibility", "So Echo can notice the \(model.settings.hotkey.short) key and type into other apps.", "Allow") { model.requestAccessibility() }
                }
                if model.wisprRunning {
                    step("Wispr Flow is also running", "Both apps may react to the same key. Quit Wispr Flow, or pick another key in Settings.", nil) {}
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.accent.opacity(0.10)))
        }
    }
    private func step(_ t: String, _ d: String, _ button: String?, _ go: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) { Text(t).fontWeight(.semibold); Text(d).foregroundStyle(.secondary) }
            Spacer()
            if let button { Button(button, action: go).buttonStyle(.borderedProminent) }
        }
    }
}

/// The first dictation, right inside the app.
struct TryItBox: View {
    @ObservedObject var model: AppModel
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        if model.hasMicrophone, model.hasAccessibility, model.stats.dictations == 0 || !text.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(text.isEmpty ? "Try it now" : "That’s it. It works the same in every app.").font(.headline)
                TextField("Hold \(model.settings.hotkey.short), say something, and let go", text: $text, axis: .vertical)
                    .lineLimit(2...5).textFieldStyle(.roundedBorder).focused($focused)
                if model.settings.hotkey == .fn, text.isEmpty {
                    HStack {
                        Text("Does Fn open emoji instead? Set “Press Globe key to” to “Do Nothing”.").font(.callout).foregroundStyle(.secondary)
                        Button("Keyboard Settings") { model.open("x-apple.systempreferences:com.apple.Keyboard-Settings.extension") }.controlSize(.small)
                    }
                }
            }.onAppear { focused = true }
        }
    }
}

struct LargeModelRow: View {
    @ObservedObject var model: AppModel
    var body: some View {
        if !model.engine.hasWhisper {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Make English more accurate").fontWeight(.medium)
                    Text("Echo works already. The larger model makes fewer mistakes in longer sentences.").font(.callout).foregroundStyle(.secondary)
                    if let e = model.downloadError { Text(e).font(.callout).foregroundStyle(.orange) }
                }
                Spacer()
                if let p = model.largeProgress {
                    ProgressView(value: p).frame(width: 110)
                    Text("\(Int(p * 100))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                } else {
                    Button("Download \(ModelLibrary.whisperBytes / 1_000_000) MB") { model.downloadLarge() }
                }
            }
        }
    }
}

// MARK: Dictionary and snippets

struct DictionaryPage: View {
    @ObservedObject var model: AppModel
    @State private var word = ""
    @State private var misheard = ""
    var body: some View {
        PageLayout(title: "Dictionary", subtitle: "Names and terms Echo should spell your way.") {
            HStack {
                TextField("Word, such as Supabase", text: $word)
                TextField("Heard as (optional, comma separated)", text: $misheard)
                Button("Add", action: add).disabled(word.trimmingCharacters(in: .whitespaces).isEmpty)
            }.textFieldStyle(.roundedBorder).onSubmit(add)
            if model.dictionary.isEmpty { Empty(text: "No words yet. If a name keeps coming out wrong, add it with the wrong spelling under “Heard as”.") }
            VStack(spacing: 0) {
                ForEach(model.dictionary) { e in
                    HStack {
                        Text(e.word).fontWeight(.medium)
                        if !e.misheard.isEmpty { Text("heard as " + e.misheard.joined(separator: ", ")).foregroundStyle(.secondary) }
                        Spacer()
                        Button { model.dictionary.removeAll { $0.id == e.id } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).accessibilityLabel("Delete \(e.word)")
                    }.padding(.vertical, 9)
                    Divider()
                }
            }
        }
    }
    private func add() {
        let w = word.trimmingCharacters(in: .whitespaces)
        guard !w.isEmpty else { return }
        let m = misheard.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        model.dictionary.removeAll { $0.word == w }
        model.dictionary.insert(DictionaryEntry(word: w, misheard: m), at: 0)
        word = ""; misheard = ""
    }
}

struct SnippetsPage: View {
    @ObservedObject var model: AppModel
    @State private var trigger = ""
    @State private var expansion = ""
    private var ready: Bool { !trigger.trimmingCharacters(in: .whitespaces).isEmpty && !expansion.isEmpty }
    var body: some View {
        PageLayout(title: "Snippets", subtitle: "Say a short phrase, get the full text.") {
            VStack(alignment: .leading, spacing: 8) {
                TextField("When I say, such as my calendar link", text: $trigger).textFieldStyle(.roundedBorder)
                TextField("Type this", text: $expansion, axis: .vertical).lineLimit(3...8).textFieldStyle(.roundedBorder)
                Button("Add Snippet") {
                    let t = trigger.trimmingCharacters(in: .whitespaces)
                    model.snippets.removeAll { $0.trigger.lowercased() == t.lowercased() }
                    model.snippets.insert(Snippet(trigger: t, expansion: expansion), at: 0)
                    trigger = ""; expansion = ""
                }.disabled(!ready)
            }
            if model.snippets.isEmpty { Empty(text: "No snippets yet. Links, addresses and sign-offs work well.") }
            VStack(spacing: 0) {
                ForEach(model.snippets) { s in
                    HStack(alignment: .top) {
                        Text(s.trigger).fontWeight(.medium).frame(width: 190, alignment: .leading)
                        Text(s.expansion).foregroundStyle(.secondary).lineLimit(3)
                        Spacer()
                        Button { model.snippets.removeAll { $0.id == s.id } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).accessibilityLabel("Delete \(s.trigger)")
                    }.padding(.vertical, 9)
                    Divider()
                }
            }
        }
    }
}

// MARK: Style

struct StylePage: View {
    @ObservedObject var model: AppModel
    var body: some View {
        PageLayout(title: "Style", subtitle: "How much Echo tidies up, and how it writes in each kind of app.") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Cleanup").font(.headline)
                Picker("Cleanup", selection: $model.settings.cleanup) { ForEach(CleanupLevel.allCases) { Text($0.label).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                Text(model.settings.cleanup.detail).foregroundStyle(.secondary)
                if model.settings.cleanup == .smart, !AIEditor.status.ok {
                    Label(AIEditor.status.message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            Text("Tone").font(.headline)
            VStack(spacing: 0) {
                ForEach(AppCategory.allCases) { c in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.label).fontWeight(.medium)
                            Text(c.examples).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker(c.label, selection: Binding(get: { model.settings.tone(c) }, set: { model.settings.tones[c.rawValue] = $0 })) {
                            ForEach(Tone.allCases) { Text($0.label).tag($0) }
                        }.labelsHidden().fixedSize()
                    }.padding(.vertical, 10)
                    Divider()
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Tone.allCases) { t in Text("\(t.label): \(t.detail.lowercased())") }
            }.font(.callout).foregroundStyle(.secondary)
        }
    }
}

// MARK: Scratchpad

struct ScratchpadPage: View {
    @ObservedObject var model: AppModel
    @State private var selected: UUID?
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Button { let n = Note(text: ""); model.notes.insert(n, at: 0); selected = n.id } label: { Label("New Note", systemImage: "plus") }
                    .padding(.bottom, 8)
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(model.notes) { n in
                            Button { selected = n.id } label: {
                                VStack(alignment: .leading) {
                                    Text(n.text.split(separator: "\n").first.map(String.init) ?? "Empty note").lineLimit(1)
                                    Text(n.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                                .background(RoundedRectangle(cornerRadius: 7).fill(current == n.id ? Color.primary.opacity(0.08) : .clear))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            .contextMenu { Button("Delete") { model.notes.removeAll { $0.id == n.id } } }
                        }
                    }
                }
            }.padding(16).frame(width: 210)
            Divider()
            if let i = model.notes.firstIndex(where: { $0.id == current }) {
                TextEditor(text: Binding(get: { i < model.notes.count ? model.notes[i].text : "" },
                                         set: { if i < model.notes.count { model.notes[i].text = $0 } }))
                    .font(.system(size: 15)).lineSpacing(4).scrollContentBackground(.hidden).padding(24)
            } else {
                Text("A place to think out loud. Make a note, click in it and dictate.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
    private var current: UUID? { model.notes.contains { $0.id == selected } ? selected : model.notes.first?.id }
}

// MARK: Languages

struct LanguagesPage: View {
    @ObservedObject var model: AppModel
    @State private var search = ""
    private var codes: [String] {
        let on = model.settings.languages
        let rest = Languages.all.filter { !on.contains($0) }
        return (on + rest).filter { search.isEmpty || Languages.name($0).localizedCaseInsensitiveContains(search) }
    }
    var body: some View {
        PageLayout(title: "Languages", subtitle: "Turn on the ones you speak. With more than one, Echo detects which you used each time.") {
            TextField("Search languages", text: $search).textFieldStyle(.roundedBorder)
            if let e = model.downloadError { Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            if model.settings.languages.contains(where: { $0.hasPrefix("hi") }) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Write Hindi as").fontWeight(.medium)
                        Text(model.settings.hinglish ? "Kal milte hain" : "कल मिलते हैं").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Write Hindi as", selection: $model.settings.hinglish) {
                        Text("हिंदी").tag(false)
                        Text("Hinglish").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            if model.settings.languages.contains(where: { $0.hasPrefix("hi") }), model.engine.hasWhisper {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hindi model").fontWeight(.medium)
                        Text(model.settings.whisperForHindi ? "Slower. May do better on casual, conversational Hindi." : "Fastest. Keeps English words in English letters.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Hindi model", selection: $model.settings.whisperForHindi) {
                        Text("TinyASR").tag(false)
                        Text("TheWhisper").tag(true)
                    }.labelsHidden().fixedSize()
                }
            }
            LazyVStack(spacing: 0) {
                ForEach(codes, id: \.self) { c in
                    HStack {
                        Text(Languages.name(c))
                        Spacer()
                        if let p = model.library.pack(for: c) {
                            if model.downloading.contains(p.id) {
                                ProgressView().controlSize(.small)
                            } else if model.isReady(c) {
                                Toggle(Languages.name(c), isOn: Binding(get: { model.settings.languages.contains(c) }, set: { _ in model.toggle(c) }))
                                    .toggleStyle(.switch).controlSize(.small).labelsHidden()
                                    .disabled(model.settings.languages == [c])
                            } else {
                                Button("Download \(p.bytes / 1_000_000) MB") { model.toggle(c) }.controlSize(.small)
                            }
                        }
                    }.frame(height: 38)
                    Divider()
                }
            }
        }
    }
}

// MARK: Settings

struct SettingsPage: View {
    @ObservedObject var model: AppModel
    @State private var confirmClear = false
    @State private var microphones = Microphone.all()
    var body: some View {
        PageLayout(title: "Settings", subtitle: "Shortcuts, sound and privacy.") {
            VStack(alignment: .leading, spacing: 0) {
                row("Dictation key") {
                    Picker("Dictation key", selection: $model.settings.hotkey) { ForEach(HotkeyChoice.allCases) { Text($0.label).tag($0) } }
                        .labelsHidden().fixedSize()
                }
                if model.settings.hotkey == .fn {
                    row("If Fn also opens emoji or switches keyboards, set “Press Globe key to” to “Do Nothing”.", secondary: true) {
                        Button("Keyboard Settings") { model.open("x-apple.systempreferences:com.apple.Keyboard-Settings.extension") }
                    }
                }
                row("Microphone") {
                    Picker("Microphone", selection: $model.settings.microphoneUID) {
                        Text("System default").tag(String?.none)
                        ForEach(microphones) { Text($0.name).tag(String?.some($0.uid)) }
                    }.labelsHidden().fixedSize()
                }
                toggle("Play sounds", $model.settings.sounds)
                toggle("Show the bar when idle", $model.settings.showIdleBar)
                toggle("Open at login", Binding(get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                toggle("Save dictation history on this Mac", $model.settings.saveHistory)
                row("Delete all history") { Button("Delete…", role: .destructive) { confirmClear = true }.disabled(model.history.isEmpty) }
            }
            Text("Shortcuts").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                let k = model.settings.hotkey.short
                shortcut("Hold \(k)", "Dictate until you let go")
                shortcut("Double-tap \(k), or \(k) + Space", "Hands-free. Press \(k) again to finish")
                shortcut("\(k) + Control", "Command Mode: select text, then say how to change it")
                shortcut("Control + Command + V", "Paste the last dictation again")
                shortcut("Esc", "Cancel")
            }
        }
        .onAppear { microphones = Microphone.all() }
        .confirmationDialog("Delete all dictation history?", isPresented: $confirmClear) {
            Button("Delete", role: .destructive) { model.history = [] }
        } message: { Text("This cannot be undone.") }
    }
    private func shortcut(_ k: String, _ d: String) -> some View {
        GridRow { Text(k).fontWeight(.medium); Text(d).foregroundStyle(.secondary) }
    }
    private func toggle(_ t: String, _ b: Binding<Bool>) -> some View {
        row(t) { Toggle(t, isOn: b).toggleStyle(.switch).controlSize(.small).labelsHidden() }
    }
    private func row<C: View>(_ t: String, secondary: Bool = false, @ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 0) {
            HStack { Text(t).foregroundStyle(secondary ? .secondary : .primary); Spacer(); c() }.frame(minHeight: 42)
            Divider()
        }
    }
}
