import Foundation

public enum HotkeyChoice: String, Codable, CaseIterable, Identifiable {
    case fn, rightOption, rightCommand
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .fn: "Fn (Globe)"
        case .rightOption: "Right Option"
        case .rightCommand: "Right Command"
        }
    }
    public var short: String {
        switch self {
        case .fn: "Fn"
        case .rightOption: "Right ⌥"
        case .rightCommand: "Right ⌘"
        }
    }
}

public enum CleanupLevel: String, Codable, CaseIterable, Identifiable {
    case off, light, smart
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .off: "Off"
        case .light: "Light"
        case .smart: "Smart"
        }
    }
    public var detail: String {
        switch self {
        case .off: "Exactly what the speech model heard."
        case .light: "Removes ums, stutters and “scratch that”. Instant."
        case .smart: "Light, plus on-device AI that resolves self-corrections and formats lists."
        }
    }
}

public enum Tone: String, Codable, CaseIterable, Identifiable {
    case formal, casual, veryCasual
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .formal: "Formal"
        case .casual: "Casual"
        case .veryCasual: "Very casual"
        }
    }
    public var detail: String {
        switch self {
        case .formal: "Capitals and full punctuation"
        case .casual: "Capitals, no final period"
        case .veryCasual: "No capitals, no final period"
        }
    }
}

public enum AppCategory: String, Codable, CaseIterable, Identifiable {
    case personal, work, email, other
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .personal: "Personal messages"
        case .work: "Work messages"
        case .email: "Email"
        case .other: "Everything else"
        }
    }
    public var examples: String {
        switch self {
        case .personal: "Messages, WhatsApp, Telegram, Discord, Signal"
        case .work: "Slack, Teams, Zoom"
        case .email: "Mail, Outlook, Spark, Superhuman"
        case .other: "Browsers, notes, editors and all other apps"
        }
    }
    public static func of(bundleID: String?) -> AppCategory {
        guard let id = bundleID?.lowercased() else { return .other }
        func has(_ keys: [String]) -> Bool { keys.contains { id.contains($0) } }
        if has(["mobilesms", "whatsapp", "telegram", "discord", "signal", "messenger", "imessage"]) { return .personal }
        if has(["slack", "teams", "zoom"]) { return .work }
        if has(["com.apple.mail", "outlook", "sparkmail", "readdle", "superhuman", "airmail", "mimestream"]) { return .email }
        return .other
    }
}

public struct FlowSettings: Codable, Equatable {
    public var hotkey: HotkeyChoice = .fn
    public var cleanup: CleanupLevel = .smart
    public var languages: [String] = ["en"]
    public var tones: [String: Tone] = [:]
    public var microphoneUID: String? = nil
    public var sounds = true
    public var saveHistory = true
    public var lockedLanguage: String? = nil     // nil: detect among `languages`
    public var whisperForHindi = false
    public var hinglish = false                  // write Hindi in English letters
    public var showIdleBar = true
    public init() {}

    // Missing keys fall back to defaults, so adding a setting never resets the others.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let z = FlowSettings()
        hotkey = (try? c.decode(HotkeyChoice.self, forKey: .hotkey)) ?? z.hotkey
        cleanup = (try? c.decode(CleanupLevel.self, forKey: .cleanup)) ?? z.cleanup
        languages = (try? c.decode([String].self, forKey: .languages)) ?? z.languages
        tones = (try? c.decode([String: Tone].self, forKey: .tones)) ?? z.tones
        microphoneUID = try? c.decode(String.self, forKey: .microphoneUID)
        sounds = (try? c.decode(Bool.self, forKey: .sounds)) ?? z.sounds
        saveHistory = (try? c.decode(Bool.self, forKey: .saveHistory)) ?? z.saveHistory
        lockedLanguage = try? c.decode(String.self, forKey: .lockedLanguage)
        whisperForHindi = (try? c.decode(Bool.self, forKey: .whisperForHindi)) ?? z.whisperForHindi
        hinglish = (try? c.decode(Bool.self, forKey: .hinglish)) ?? z.hinglish
        showIdleBar = (try? c.decode(Bool.self, forKey: .showIdleBar)) ?? z.showIdleBar
    }
    public func tone(_ c: AppCategory) -> Tone { tones[c.rawValue] ?? .formal }
}

public struct DictionaryEntry: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var word: String
    public var misheard: [String]
    public init(word: String, misheard: [String] = []) { self.word = word; self.misheard = misheard }
}

public struct Snippet: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var trigger: String
    public var expansion: String
    public init(trigger: String, expansion: String) { self.trigger = trigger; self.expansion = expansion }
}

public struct HistoryItem: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var date: Date
    public var text: String
    public var raw: String
    public var app: String?
    public var language: String
    public var seconds: Double
    public init(date: Date = Date(), text: String, raw: String, app: String?, language: String, seconds: Double) {
        self.date = date; self.text = text; self.raw = raw; self.app = app; self.language = language; self.seconds = seconds
    }
}

public struct Note: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var date = Date()
    public var text: String
    public init(text: String) { self.text = text }
}

/// Totals are kept apart from history, so they survive clearing it (or never saving it).
public struct Stats: Codable, Equatable {
    public var words = 0
    public var seconds = 0.0
    public var dictations = 0
    public var days: Set<String> = []
    public init() {}

    static func key(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    public mutating func add(text: String, seconds s: Double, date: Date = Date(), calendar: Calendar = .current) {
        words += TextProcessor.wordCount(text)
        seconds += s
        dictations += 1
        days.insert(Self.key(date, calendar))
    }
    public var wpm: Int { seconds < 1 ? 0 : Int((Double(words) / seconds * 60).rounded()) }
    /// Consecutive days up to today; a streak is still alive if today has no dictation yet.
    public func streak(today: Date = Date(), calendar: Calendar = .current) -> Int {
        var day = today, n = 0
        if !days.contains(Self.key(day, calendar)) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        while days.contains(Self.key(day, calendar)) {
            n += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return n
    }
}

/// Small JSON files, readable only by this user.
public struct Disk {
    public let dir: URL
    public init(dir: URL) {
        self.dir = dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
    }
    public static var appSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Echo")
    }
    public func load<T: Decodable>(_ name: String, _ fallback: T) -> T {
        let url = dir.appendingPathComponent(name + ".json")
        guard let data = try? Data(contentsOf: url) else { return fallback }
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            // Keep an unreadable file aside instead of overwriting the user's data on the next save.
            let aside = dir.appendingPathComponent("\(name).unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            return fallback
        }
    }
    public func save<T: Encodable>(_ name: String, _ value: T) {
        let url = dir.appendingPathComponent(name + ".json")
        do {
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch { NSLog("Echo: could not save \(name): \(error)") }
    }
}
