import Foundation

public enum TextProcessor {
    // MARK: Rules that run on every dictation

    /// Fillers, stutters, "scratch that", "new line" / "new paragraph".
    public static func clean(_ text: String, language: String) -> String {
        var s = text
        if language.hasPrefix("en") {
            s = applyScratchThat(s)
            s = removeFillers(s)
            s = removeStutters(s)
            s = applyLineCommands(s)
        }
        return tidy(s)
    }

    static func sub(_ s: String, _ pattern: String, _ template: String) -> String {
        s.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }

    static func removeFillers(_ s: String) -> String {
        let filler = #"(?i)(?<![\w'’-])(?:um+|uh+|uhm+|erm+|hmm+|mhm+)(?![\w'’-])"#
        var t = sub(s, #",?[ \t]*"# + filler + #"(?:,|\.{3}|…)?"#, "")
        guard t != s else { return s }
        t = sub(t, #"([.!?])(\s*[.!?])+(?=\s)"#, "$1")      // "Yes. Um. So" -> "Yes. So"
        t = sub(t, #"^[\s,.!?…]+"#, "")
        return capitalizeSentences(t, only: s != t)
    }

    static func removeStutters(_ s: String) -> String {
        sub(s, #"(?i)\b(the|a|an|i|to|and|we|is|it|in|of|you|my|so|but|for|on|with|he|she|they|this)(?:,?\s+\1\b)+"#, "$1")
    }

    static func applyScratchThat(_ s: String) -> String {
        guard s.range(of: #"(?i)\bscratch that\b"#, options: .regularExpression) != nil else { return s }
        var out: [String] = []
        for sentence in sentences(s) {
            var rest = sentence
            while let r = rest.range(of: #"(?i)[,\s]*\bscratch that\b[\s,.!?]*"#, options: .regularExpression) {
                let before = rest[..<r.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if before.isEmpty, !out.isEmpty { out.removeLast() }
                rest = String(rest[r.upperBound...])
            }
            let t = rest.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { out.append(t) }
        }
        return capitalizeSentences(out.joined(separator: " "), only: true)
    }

    static func applyLineCommands(_ s: String) -> String {
        let guardWords = #"(?i)(?<!\ba )(?<!\bthe )(?<!\bthis )(?<!\bour )(?<!\bmy )(?<!\banother )(?<!\beach )(?<!\bevery )"#
        var t = sub(s, #"[,\s]*"# + guardWords + #"\bnew paragraph\b(?! of\b)[,.!?]*\s*"#, "\n\n")
        t = sub(t, #"[,\s]*"# + guardWords + #"\bnew line\b(?! of\b)[,.!?]*\s*"#, "\n")
        return t == s ? s : capitalizeSentences(t, only: true)
    }

    static func capitalizeSentences(_ s: String, only: Bool) -> String {
        guard only else { return s }
        var out = "", up = true, pendingEnd = false
        for ch in s {
            if up, ch.isLetter { out += String(ch).uppercased(); up = false; pendingEnd = false; continue }
            if ch.isNewline { up = true } else if ".!?".contains(ch) { pendingEnd = true }
            else if ch.isWhitespace { if pendingEnd { up = true; pendingEnd = false } }
            else { pendingEnd = false; if ch.isLetter || ch.isNumber { up = false } }
            out.append(ch)
        }
        return out
    }

    static func tidy(_ s: String) -> String {
        var t = sub(s, #"[ \t]+"#, " ")
        t = sub(t, #" +([,.!?;:])"#, "$1")
        t = sub(t, #" *\n *"#, "\n")
        t = sub(t, #"\n{3,}"#, "\n\n")
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func sentences(_ s: String) -> [String] {
        var out: [String] = [], cur = "", ended = false
        for ch in s {
            if ended, ch.isWhitespace { out.append(cur); cur = ""; ended = false; continue }
            ended = ".!?。？！".contains(ch)
            cur.append(ch)
        }
        if !cur.trimmingCharacters(in: .whitespaces).isEmpty { out.append(cur) }
        return out
    }

    public static func wordCount(_ s: String) -> Int {
        var n = 0
        s.enumerateSubstrings(in: s.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in n += 1 }
        return n
    }

    // MARK: Personalisation

    public static func applyTone(_ s: String, _ tone: Tone) -> String {
        guard tone != .formal else { return s }
        var t = s
        if t.hasSuffix("."), !t.hasSuffix("..") { t.removeLast() }
        return tone == .veryCasual ? t.lowercased() : t
    }

    static func wholeWord(_ phrase: String) -> String {
        let words = phrase.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
        return #"(?i)(?<![\p{L}\p{M}\p{N}])"# + words.joined(separator: #"[\s-]+"#) + #"(?![\p{L}\p{M}\p{N}])"#
    }

    public static func applyDictionary(_ s: String, _ entries: [DictionaryEntry]) -> String {
        var t = s
        for e in entries where !e.word.trimmingCharacters(in: .whitespaces).isEmpty {
            for form in (e.misheard + [e.word]) where !form.trimmingCharacters(in: .whitespaces).isEmpty {
                t = sub(t, wholeWord(form), NSRegularExpression.escapedTemplate(for: e.word))
            }
        }
        return t
    }

    public static func applySnippets(_ s: String, _ snippets: [Snippet]) -> String {
        let live = snippets.filter { !$0.trigger.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.trigger.count > $1.trigger.count }
        let bare = s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        for sn in live where bare.range(of: "^(?:" + wholeWord(sn.trigger) + ")$", options: .regularExpression) != nil {
            return sn.expansion
        }
        // One pass over the original text, so an expansion is never expanded again.
        var out = "", rest = s[...]
        while true {
            let hits = live.compactMap { sn in
                rest.range(of: wholeWord(sn.trigger), options: .regularExpression).map { ($0, sn) }
            }
            guard let (r, sn) = hits.min(by: { $0.0.lowerBound < $1.0.lowerBound }) else { break }
            out += rest[..<r.lowerBound] + sn.expansion
            rest = rest[r.upperBound...]
        }
        return out + rest
    }

    /// A space is needed when the cursor sits right after a word or sentence.
    public static func spaced(_ text: String, after previous: Character?) -> String {
        guard let p = previous, let f = text.first, !p.isWhitespace, !f.isWhitespace,
              !"([{\"'“‘/@#-_".contains(p), !",.!?;:)]}".contains(f),
              p.unicodeScalars.first!.value < 0x2E80 else { return text }
        return " " + text
    }
}
