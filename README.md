<p align="center">
  <img src="./assets/icon.png" width="96" height="96" alt="Echo logo" />
</p>

<h1 align="center">Echo</h1>

<p align="center">Free, private voice typing for your Mac.</p>

<p align="center">
  <a href="https://samanwaybaranwal.github.io/echo/"><strong>Website</strong></a> ·
  <a href="#install">Install</a> ·
  <a href="#shortcuts">Shortcuts</a> ·
  <a href="#models">Models</a> ·
  <a href="#build-and-test">Build</a> ·
  <a href="#license">License</a>
</p>

<p align="center">
  <img src="./assets/hero.png" width="100%" alt="The Echo window with dictation history, and the floating bar listening below it" />
</p>

Hold **Fn**, speak, and let go. Clean text appears wherever your cursor is: chats, email, notes, your code editor.

I built Echo for my own MacBook and use it there to type by voice in English and Hindi. Now it's open source, so you can use it too.

## What you get

- **Free.** No account, no subscription, no word limit.
- **Private.** Your voice is turned into text on your Mac. It is never uploaded.
- **Fast.** On an M5 MacBook Air, short dictations usually appear in under half a second.
- **English, Hindi and many more.** Echo detects which of your languages you spoke. Models for 75 languages are a click away.
- **Hinglish.** Write Hindi as हिंदी or in English letters: "Kal milte hain".
- **Clean text.** Ums and stutters are removed. "Monday, no actually Tuesday" becomes "Tuesday", and spoken lists become real lists.
- **Picks up where you left off.** Stop halfway, dictate again, and the space, capital and punctuation fit the sentence.
- **Command Mode.** Select text and say "make this shorter" or "make this more formal".
- **Yours.** Personal dictionary, snippets, a tone for each kind of app, searchable history and a scratchpad.
- **Open.** The source code is MIT licensed.

## Install

You need a Mac with Apple silicon (M1 or later) and macOS 26 or later.

**[Download Echo.dmg](https://github.com/SamanwayBaranwal/echo/releases/latest/download/Echo.dmg)** (42 MB), open it, and drag Echo into Applications.

The first time you open it, macOS blocks it, because Echo isn't from a paid Apple developer account. Click **Done**, then go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

Or install it from Terminal, which skips that step. Run it again to update:

```bash
curl -fsSL https://samanwaybaranwal.github.io/echo/install.sh | sh
```

Then open **Echo**:

1. Allow the **microphone** and **Accessibility** when asked.
2. Open **Languages** and turn on the ones you speak.
3. For better English, click **Download 874 MB** on the Home page. Echo works without it, using TinyASR for everything.
4. If Fn also opens the emoji picker, set System Settings > Keyboard > "Press Globe key to" to "Do Nothing".

Self-corrections, lists and Command Mode use Apple's on-device model, so they need Apple Intelligence turned on. Everything else works without it.

## Shortcuts

| Press | What happens |
| --- | --- |
| Hold `Fn` | Dictate until you let go |
| Double-tap `Fn`, or `Fn` + `Space` | Hands-free. Press `Fn` again to finish |
| `Fn` + `Control` | Command Mode: say how to change the selected text |
| `Control` + `Command` + `V` | Paste the last dictation again |
| `Esc` | Cancel |

You can use Right Option or Right Command instead of `Fn`.

## Models

Echo picks the model that does best for what you said. All of them run on your Mac.

| Model | Used for | License |
| --- | --- | --- |
| [TheWhisper Large v3 Turbo](https://huggingface.co/TheStageAI/thewhisper-large-v3-turbo) by TheStage AI | English and European languages, 4 seconds or longer | CC BY 4.0 |
| [TinyASR](https://github.com/dkaraush/tinyasr) by Telegram | Short phrases, Hindi and other Indian languages, language detection | Apache 2.0 |
| [Silero VAD](https://github.com/snakers4/silero-vad) | Telling speech from silence | MIT |
| Apple's on-device model | Self-corrections, lists and Command Mode | Part of macOS |

Word errors on 50 [FLEURS](https://huggingface.co/datasets/google/fleurs) test recordings per language, lower is better:

| | TinyASR | TheWhisper |
| --- | --- | --- |
| English | 6.5% | **4.7%** |
| English with noise and echo added | 12.2% | **7.7%** |
| Hindi | **10.6%** | 11.6% |

This is a small test. Your voice, accent and microphone will give different numbers.

## Good to know

- Echo is Mac only. There is no iPhone or Windows version.
- Unusual names can come out wrong until you add them to the Dictionary.
- Very short clips can be mistaken for another language. You can fix the language from the menu bar.
- Your history and settings stay in `~/Library/Application Support/Echo`.

## Build and test

You also need the Xcode Command Line Tools: `xcode-select --install`

```bash
git clone https://github.com/SamanwayBaranwal/echo.git && cd echo
./build.sh            # builds build/Echo.app; add "install" to copy it to Applications
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift run echo-check
```

Full Xcode is not needed. Without a `Signing` folder the app is signed ad hoc, and macOS asks for its permissions again after each rebuild.

`Vendor/tinyasr/lib/libtinyasr.a` is TinyASR at commit `c2e03f2`, built with `cargo build --release --features c-api`. `Vendor/whisper` is the macOS part of [whisper.cpp](https://github.com/ggml-org/whisper.cpp) release `b5907`.

## License

Echo's source code is licensed under the [MIT License](./LICENSE).

The bundled libraries and the speech models keep their own licenses: see [TinyASR](./Vendor/tinyasr/LICENSE), [whisper.cpp](./Vendor/whisper/LICENSE) and the [credits](./Resources/CREDITS.txt).
