import FlowCore
import Foundation

func runTests() {
    var failed = 0, n = 0
    func eq<T: Equatable>(_ got: T, _ want: T, line: Int = #line) {
        n += 1
        if got != want { failed += 1; print("FAIL line \(line)\n  got  \(got)\n  want \(want)") }
    }
    func clean(_ s: String) -> String { TextProcessor.clean(s, language: "en") }

    eq(clean("Um, so I think, uh, we should go."), "So I think we should go.")
    eq(clean("Yes. Um. So we go."), "Yes. So we go.")
    eq(clean("The the umbrella is in in the hummus aisle."), "The umbrella is in the hummus aisle.")
    eq(clean("Uh-huh, that that works."), "Uh-huh, that that works.")
    eq(clean("Send it Monday. Scratch that. Send it Tuesday."), "Send it Tuesday.")
    eq(clean("Buy milk. Call Bob, scratch that, call Ann."), "Buy milk. Call Ann.")
    eq(clean("Dear Sam, new line, thanks for coming. New paragraph. See you."), "Dear Sam\nThanks for coming.\n\nSee you.")
    eq(clean("We launched a new line of shoes."), "We launched a new line of shoes.")
    eq(clean("It costs 3.50 at example.com today."), "It costs 3.50 at example.com today.")
    eq(clean("Um, it costs 3.50 at example.com today."), "It costs 3.50 at example.com today.")
    eq(clean("Um."), "")
    eq(TextProcessor.clean("Um dia bonito.", language: "pt"), "Um dia bonito.")

    eq(TextProcessor.applyTone("Hello there. Bye.", .formal), "Hello there. Bye.")
    eq(TextProcessor.applyTone("Hello there. Bye.", .casual), "Hello there. Bye")
    eq(TextProcessor.applyTone("Hello there. Bye?", .veryCasual), "hello there. bye?")

    let d = [DictionaryEntry(word: "Wispr", misheard: ["whisper"]), DictionaryEntry(word: "C++", misheard: ["c plus plus"]), DictionaryEntry(word: "$HOME")]
    eq(TextProcessor.applyDictionary("Open Whisper, not whispers, in C plus plus.", d), "Open Wispr, not whispers, in C++.")
    eq(TextProcessor.applyDictionary("a $home b", d), "a $HOME b")

    let s = [Snippet(trigger: "my email", expansion: "me@example.com"), Snippet(trigger: "my email signature", expansion: "Best,\nMe (my email)")]
    eq(TextProcessor.applySnippets("My email.", s), "me@example.com")
    eq(TextProcessor.applySnippets("Write to my email today.", s), "Write to me@example.com today.")
    eq(TextProcessor.applySnippets("Add my email signature here", s), "Add Best,\nMe (my email) here")
    eq(TextProcessor.applySnippets("Nothing here.", s), "Nothing here.")

    eq(TextProcessor.spaced("Hello", after: "."), " Hello")
    eq(TextProcessor.spaced("Hello", after: " "), "Hello")
    eq(TextProcessor.spaced("Hello", after: nil), "Hello")
    eq(TextProcessor.spaced("Hello", after: "("), "Hello")

    eq(AIEditor.isFaithful("The sea.", to: "Write me a poem about the sea."), false)
    eq(AIEditor.isFaithful("The capital of France is Paris.", to: "What is the capital of France?"), false)
    eq(AIEditor.isFaithful("Sure! Here is a lovely poem for you about waves and wind.", to: "Write me a poem about the sea."), false)
    eq(AIEditor.isFaithful("Can you send the report on Wednesday? What time is the meeting?",
                           to: "So can you send the report on Tuesday, no actually Wednesday, and what time is the meeting?"), true)
    eq(AIEditor.isFaithful("I'll be there in 20 minutes.", to: "Hey, I'll be there in ten minutes, sorry I mean twenty minutes."), true)

    var st = Stats(), cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let day = { (i: Int) in Date(timeIntervalSince1970: 1_790_000_000 + Double(i) * 86400) }
    for i in [0, 1, 3, 4, 5] { st.add(text: "one two three four", seconds: 2, date: day(i), calendar: cal) }
    eq(st.streak(today: day(5), calendar: cal), 3)
    eq(st.streak(today: day(6), calendar: cal), 3)
    eq(st.streak(today: day(7), calendar: cal), 0)
    eq(st.wpm, 120)

    eq(try? JSONDecoder().decode(FlowSettings.self, from: Data(#"{"hotkey":"rightOption","future":1}"#.utf8)).hotkey, .rightOption)
    eq(AppCategory.of(bundleID: "com.tinyspeck.slackmacgap"), .work)
    eq(AppCategory.of(bundleID: "com.apple.MobileSMS"), .personal)
    eq(LanguagePack.catalog.count, 38)
    eq(Languages.pack(for: "en") { $0.id == "en-ru-uk" }?.id, "en-ru-uk")

    eq(AIEditor.isUseful("Can you send me the file by tomorrow evening?"), false)
    eq(AIEditor.isUseful("Let's meet Monday, no, Tuesday."), true)
    eq(AIEditor.isUseful("Bring three things: the laptop, the charger, and the contract."), true)
    eq(AIEditor.isUseful("Send it Tuesday? No, actually Wednesday."), true)

    // Carrying on from what is already there
    eq(clean("If I write half a sentence and..."), "If I write half a sentence and...")
    eq(Continuation.openEnding("If I write half a sentence and..."), "If I write half a sentence and")
    eq(Continuation.openEnding("Can you please go and check the?"), "Can you please go and check the")
    eq(Continuation.openEnding("Fix the page because."), "Fix the page because")
    eq(Continuation.openEnding("Is that what it was?"), "Is that what it was?")
    eq(Continuation.openEnding("He said that we should."), "He said that we should")
    eq(Continuation.openEnding("Yes, you should."), "Yes, you should.")
    eq(Continuation.openEnding("See you tomorrow."), "See you tomorrow.")
    func join(_ t: String, _ b: String?, after: String? = nil, just: Bool = false, keep: [String] = []) -> Continuation.Edit {
        Continuation.join(t, before: b, after: after, justTyped: just, language: "en", keep: keep)
    }
    eq(join("By the way, hi.", "It's working better now."), .init(" By the way, hi."))
    eq(join("To the market with my brother.", "I want to go"), .init(" to the market with my brother."))
    eq(join("To the market.", "I want to go "), .init("to the market."))
    eq(join("I think so.", "He said"), .init(" I think so."))
    eq(join("API keys.", "Check the"), .init(" API keys."))
    eq(join("Rahul and Priya are coming.", "Tell me if"), .init(" Rahul and Priya are coming."))
    eq(join("Monday works.", "I think"), .init(" Monday works."))
    eq(join("Blip is open.", "I think", keep: ["Blip"]), .init(" Blip is open."))
    eq(join("And then send it.", "I fixed the page.", just: true), .init(" and then send it.", deleteBefore: 1))
    eq(join("And then send it.", "I fixed the page.", just: false), .init(" And then send it."))
    eq(join("Hello there.", ""), .init("Hello there."))
    eq(join("Hello there.", nil), .init("Hello there."))
    eq(join("Hello there.", "Line one\n"), .init("Hello there."))
    eq(join("Buy milk.", "- "), .init("Buy milk."))
    eq(join("Very big.", "This is a ", after: "house."), .init("very big "))
    var tail = TypedTail()
    tail.typed("Hello.", app: 7)
    eq(tail.before(app: 7)?.untouched, true)
    eq(tail.before(app: 8)?.text, nil)
    tail.key("\u{8}", app: 7); tail.key(" ", app: 7)
    eq(tail.before(app: 7)?.text, "Hello ")
    eq(tail.before(app: 7)?.untouched, false)
    tail.key("\n", app: 7)
    eq(tail.before(app: 7)?.text, "\n")
    tail.key(nil, app: 7)
    eq(tail.before(app: 7)?.text, nil)

    for (h, r) in [("कल मिलते हैं।", "Kal milte hain."), ("खाना में क्या बना है?", "Khana mein kya bana hai?"), ("मैं घर जा रहा हूँ", "Main ghar ja raha hoon"),
                   ("मुझे meeting cancel करनी है", "Mujhe meeting cancel karni hai"), ("तुम कब आओगे?", "Tum kab aaoge?"), ("ज़रूरी बात है", "Zaruri baat hai"),
                   ("पाँच लड़के", "Paanch ladke"), ("समझना मुश्किल है", "Samajhna mushkil hai"), ("Hello, open Blip.", "Hello, open Blip.")] {
        eq(Hinglish.romanize(h), r)
    }
    eq(SpeechEngine.latinShare("एक any open blip."), 0.75)
    eq(SpeechEngine.latinShare("..."), nil)

    // Hotkey gestures
    func run(_ events: [(HotkeyLogic.Event, Double)]) -> [HotkeyLogic.Action] {
        var h = HotkeyLogic()
        return events.map { h.handle($0.0, at: $0.1).action }.filter { $0 != .none }
    }
    eq(run([(.down(control: false), 0), (.up, 2)]), [.start(command: false), .finish])
    eq(run([(.down(control: true), 0), (.up, 2)]), [.start(command: true), .finish])
    eq(run([(.down(control: false), 0), (.control, 0.2), (.up, 2)]), [.start(command: false), .command, .finish])
    eq(run([(.down(control: false), 0), (.up, 0.1), (.tick, 0.6)]), [.start(command: false), .cancel])
    eq(run([(.down(control: false), 0), (.up, 0.1), (.down(control: false), 0.25), (.up, 0.3), (.tick, 0.6), (.down(control: false), 9), (.up, 9.1)]),
       [.start(command: false), .lock, .finish])
    eq(run([(.down(control: false), 0), (.key(49), 0.5), (.up, 0.8), (.key(0), 3), (.down(control: false), 9)]), [.start(command: false), .lock, .finish])
    eq(run([(.down(control: false), 0), (.key(123), 0.1), (.up, 0.8)]), [.start(command: false), .cancel])
    eq(run([(.down(control: false), 0), (.key(0), 4), (.up, 5)]), [.start(command: false), .finish])
    eq(run([(.down(control: false), 0), (.key(53), 4), (.up, 5)]), [.start(command: false), .cancel])
    eq(run([(.key(53), 0), (.key(49), 1), (.up, 2)]), [])

    print(failed == 0 ? "All \(n) checks passed" : "\(failed) of \(n) checks failed")
    exit(failed == 0 ? 0 : 1)
}
