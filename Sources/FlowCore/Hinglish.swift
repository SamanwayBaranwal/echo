import Foundation

/// Devanagari to the everyday English-letter spelling people use in chats: "कल मिलते हैं" -> "kal milte hain".
public enum Hinglish {
    static let consonants: [Character: String] = [
        "क": "k", "ख": "kh", "ग": "g", "घ": "gh", "ङ": "n", "च": "ch", "छ": "chh", "ज": "j", "झ": "jh", "ञ": "n",
        "ट": "t", "ठ": "th", "ड": "d", "ढ": "dh", "ण": "n", "त": "t", "थ": "th", "द": "d", "ध": "dh", "न": "n",
        "प": "p", "फ": "ph", "ब": "b", "भ": "bh", "म": "m", "य": "y", "र": "r", "ल": "l", "व": "v", "ळ": "l",
        "श": "sh", "ष": "sh", "स": "s", "ह": "h"]
    static let nukta: [Character: String] = ["क": "q", "ख": "kh", "ग": "g", "ज": "z", "ड": "d", "ढ": "dh", "फ": "f", "य": "y"]
    static let vowels: [Character: String] = [
        "अ": "a", "आ": "aa", "इ": "i", "ई": "i", "उ": "u", "ऊ": "u", "ऋ": "ri", "ए": "e", "ऐ": "ai", "ओ": "o", "औ": "au", "ऑ": "o", "ऍ": "e"]
    static let signs: [Character: String] = [
        "ा": "a", "ि": "i", "ी": "i", "ु": "u", "ू": "u", "ृ": "ri", "े": "e", "ै": "ai", "ो": "o", "ौ": "au", "ॉ": "o", "ॅ": "e"]
    /// Words whose usual spelling does not follow from the letters.
    static let common: [String: String] = [
        "मैं": "main", "में": "mein", "है": "hai", "हैं": "hain", "हूँ": "hoon", "हूं": "hoon", "हो": "ho", "नहीं": "nahi", "नही": "nahi",
        "हाँ": "haan", "हां": "haan", "यह": "yeh", "ये": "ye", "वह": "woh", "वो": "wo", "और": "aur", "क्या": "kya", "क्यों": "kyun",
        "कि": "ki", "की": "ki", "को": "ko", "तो": "to", "भी": "bhi", "था": "tha", "थी": "thi", "थे": "the", "आप": "aap", "आज": "aaj",
        "अब": "ab", "कहाँ": "kahan", "कहां": "kahan", "यहाँ": "yahan", "यहां": "yahan", "वहाँ": "wahan", "वहां": "wahan", "मुझे": "mujhe",
        "तुझे": "tujhe", "ठीक": "theek", "अच्छा": "accha", "अच्छी": "acchi", "अच्छे": "acche", "बहुत": "bahut", "कुछ": "kuch",
        "सकता": "sakta", "सकते": "sakte", "सकती": "sakti", "करना": "karna", "करते": "karte", "करता": "karta", "करती": "karti",
        "आना": "aana", "आओ": "aao", "जाओ": "jao", "आया": "aaya", "आई": "aayi", "गई": "gayi", "गयी": "gayi", "गए": "gaye", "हुआ": "hua", "हुई": "hui",
        "भाई": "bhai", "दोस्त": "dost", "समझ": "samajh", "लिए": "liye", "लिये": "liye", "चाहिए": "chahiye", "चाहिये": "chahiye", "दीजिए": "dijiye",
        "कीजिए": "kijiye", "रहा": "raha", "रहे": "rahe", "रही": "rahi", "वाला": "wala", "वाली": "wali", "वाले": "wale", "पानी": "paani",
        "खाना": "khana", "काम": "kaam", "बात": "baat", "नाम": "naam", "साथ": "saath", "बाद": "baad", "रात": "raat", "शाम": "shaam", "घर": "ghar",
        "फिर": "phir", "पाँच": "paanch", "पांच": "paanch", "छह": "chhah", "रुपए": "rupaye", "रुपये": "rupaye", "वजह": "wajah", "जगह": "jagah", "तरह": "tarah", "सुबह": "subah"]

    public static func romanize(_ s: String) -> String {
        // Nukta letters come precomposed or as letter + dot; vowel signs must stay separate from their consonant.
        var out = "", word: [Character] = []
        func flush() { if !word.isEmpty { out += self.word(word); word = [] } }
        for u in s.decomposedStringWithCanonicalMapping.unicodeScalars {
            switch u.value {
            case 0x0964, 0x0965: flush(); out += "."
            case 0x0966...0x096F: flush(); out += String(u.value - 0x0966)
            case 0x0900...0x097F: word.append(Character(u))
            case 0x200C, 0x200D: continue
            default: flush(); out.unicodeScalars.append(u)
            }
        }
        flush()
        return TextProcessor.capitalizeSentences(out.precomposedStringWithCanonicalMapping, only: true)
    }

    static func word(_ w: [Character]) -> String {
        if let c = common[String(String.UnicodeScalarView(w.flatMap(\.unicodeScalars))).precomposedStringWithCanonicalMapping] ?? common[String(w)] { return c }
        struct Unit { var c: String; var v: String?; var nasal = false }     // v nil: the unwritten "a"
        var units: [Unit] = [], i = 0
        while i < w.count {
            let ch = w[i]
            if let c = consonants[ch] {
                var u = Unit(c: c, v: nil)
                if i + 1 < w.count, w[i + 1] == "\u{093C}" { u.c = nukta[ch] ?? c; i += 1 }
                if i + 1 < w.count {
                    if w[i + 1] == "\u{094D}" { u.v = ""; i += 1 } else if let s = signs[w[i + 1]] { u.v = s; i += 1 }
                }
                units.append(u)
            } else if let v = vowels[ch] { units.append(Unit(c: "", v: v)) }
            else if ch == "\u{0901}" || ch == "\u{0902}", !units.isEmpty { units[units.count - 1].nasal = true }
            else if ch == "\u{0903}" { units.append(Unit(c: "h", v: "")) }
            i += 1
        }
        // The unwritten "a" is silent at the end of a word, and between two sounded syllables inside it.
        let n = units.count
        for k in stride(from: n - 1, through: 0, by: -1) where units[k].v == nil {
            let last = k == n - 1
            let afterCluster = k > 0 && units[k - 1].v == ""
            if last { units[k].v = n > 1 && !units[k].nasal ? (afterCluster && units[k].c == "y" ? "a" : "") : "a" }
            else if k > 0, !units[k].nasal, units[k - 1].v != "", !units[k].c.isEmpty, let next = units[k + 1].v, !next.isEmpty,
                    !units[k + 1].c.isEmpty { units[k].v = "" }
            else { units[k].v = "a" }
        }
        var r = ""
        for (k, u) in units.enumerated() {
            r += u.c + (u.v ?? "a")
            if u.nasal { r += k + 1 < n && ["p", "b", "m"].contains(String(units[k + 1].c.prefix(1))) ? "m" : "n" }
        }
        return r
    }
}
