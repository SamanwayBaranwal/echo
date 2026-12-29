import Foundation
import NaturalLanguage

/// Makes a dictation carry on from the text already at the cursor: spacing, capitals and full stops.
public enum Continuation {
    /// Words no sentence ends on. ("to", "is" or "in" can: "Come in.")
    static let neverLast: Set<String> = [
        "and", "or", "but", "because", "the", "a", "an", "my", "your", "our", "their", "और", "कि", "लेकिन", "क्योंकि", "मगर", "या", "aur", "lekin", "kyunki", "magar"]
    /// Openings that carry on the sentence before when they follow straight after it.
    static let joiners: Set<String> = ["and", "or", "because", "than", "of", "aur", "lekin", "kyunki", "और", "लेकिन", "क्योंकि", "या"]

    static func bareWord(_ s: Substring?) -> String {
        (s.map(String.init) ?? "").trimmingCharacters(in: .punctuationCharacters).lowercased().precomposedStringWithCanonicalMapping
    }

    /// Leaves a sentence open when the speaker stopped halfway: the model writes "..." there, or it ends on "and", "the"…
    public static func openEnding(_ s: String) -> String {
        var t = s
        if t.hasSuffix("...") { t.removeLast(3) } else if t.hasSuffix("…") { t.removeLast() }
        else if let e = t.last, ".?।".contains(e), neverLast.contains(bareWord(t.split(whereSeparator: \.isWhitespace).last))
                    || t.range(of: #"(?i)\bthat (i|we|you|he|she|they|it) (should|would|could|can|will|is|are|was|were)\.$"#, options: .regularExpression) != nil { t.removeLast() }
        return t.trimmingCharacters(in: .whitespaces)
    }

    public struct Edit: Equatable {
        public var text: String
        public var deleteBefore: Int      // characters to remove before the cursor first
        public init(_ text: String, deleteBefore: Int = 0) { self.text = text; self.deleteBefore = deleteBefore }
    }

    /// - before: text left of the cursor; nil when unknown.
    /// - justTyped: `before` is what Echo typed moments ago, so its last full stop may be taken back.
    public static func join(_ text: String, before: String?, after: String? = nil, justTyped: Bool = false,
                            language: String, keep: [String] = []) -> Edit {
        guard !text.isEmpty else { return Edit(text) }
        var t = text, delete = 0
        if let next = after?.first, !next.isNewline {              // in the middle of a line
            if t.hasSuffix("."), after!.contains(where: \.isLetter) { t.removeLast() }
            if next.isLetter || next.isNumber { t += " " }
        }
        guard let before, let last = before.last, !last.isNewline else { return Edit(t) }

        let trimmed = before.trimmingCharacters(in: .whitespaces)
        guard let end = trimmed.last else { return Edit(t) }
        var continues = !".!?।。？！:".contains(end) && !end.isNewline && !isBullet(trimmed)
        if !continues, justTyped, last == ".", joiners.contains(bareWord(t.split(whereSeparator: \.isWhitespace).first)) {
            delete = 1
            continues = true
        }
        if continues, !language.hasPrefix("de") { t = lowercaseFirst(t, keep: keep) }
        return Edit(TextProcessor.spaced(t, after: last), deleteBefore: delete)
    }

    static func isBullet(_ s: String) -> Bool {
        let line = s.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
        return line.range(of: #"^\s*([-*•]|\d+[.)])$"#, options: .regularExpression) != nil
    }

    static func lowercaseFirst(_ s: String, keep: [String]) -> String {
        guard let first = s.split(whereSeparator: \.isWhitespace).first, let c = first.first, c.isUppercase else { return s }
        let word = first.trimmingCharacters(in: .punctuationCharacters)
        if word == "I" || word.hasPrefix("I'") || word.hasPrefix("I’") { return s }
        if word.dropFirst().contains(where: \.isUppercase) || (word.count == 1 && word != "A") { return s }    // API, iPhone, B
        if keep.contains(where: { $0.lowercased().hasPrefix(word.lowercased()) && $0.first?.isUppercase == true }) { return s }
        let names: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february", "april",
                                  "june", "july", "august", "september", "october", "november", "december", "english", "hindi", "god"]
        if names.contains(word.lowercased()) || isName(word, in: s) { return s }
        return c.lowercased() + s.dropFirst()
    }

    static func isName(_ word: String, in s: String) -> Bool {
        let tagger = NLTagger(tagSchemes: [.nameType])
        // Mid-sentence, so that the capital is not mistaken for a sentence opening.
        let probe = "Yesterday I saw that " + s
        tagger.string = probe
        guard let at = probe.range(of: word, range: probe.index(probe.startIndex, offsetBy: 21)..<probe.endIndex) else { return false }
        let tag = tagger.tag(at: at.lowerBound, unit: .word, scheme: .nameType).0
        return tag == .personalName || tag == .placeName || tag == .organizationName
    }
}

/// What Echo typed last, kept in memory only while nothing else has happened to it. For apps that do not say what is
/// at the cursor (VS Code, Slack and other Electron apps).
public struct TypedTail {
    var text = "", app: Int32 = -1, untouched = false
    public init() {}

    public mutating func typed(_ s: String, app: Int32) {
        text = String(((app == self.app ? text : "") + s).suffix(200)); self.app = app; untouched = true
    }
    public mutating func delete(_ n: Int) { text = String(text.dropLast(n)) }
    public mutating func forget() { text = ""; app = -1; untouched = false }

    /// A key the person pressed. `character` is nil for keys that may move the cursor or change text in other ways.
    public mutating func key(_ character: Character?, app: Int32) {
        guard app == self.app else { return }
        untouched = false
        guard let c = character else { return forget() }
        if c == "\u{8}" { text = String(text.dropLast()); if text.isEmpty { forget() } }
        else if c.isNewline { text = "\n" }
        else { text = String((text + String(c)).suffix(200)) }
    }
    public func before(app: Int32) -> (text: String, untouched: Bool)? { app == self.app && !text.isEmpty ? (text, untouched) : nil }
}
