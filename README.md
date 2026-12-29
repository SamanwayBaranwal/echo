# Echo

Private voice typing for the Mac. Hold **Fn**, speak, let go, and clean text appears at the cursor in any app.
I built it for my own use on my MacBook. Speech is processed on the Mac: no account, no subscription, no cloud.

## What it does

- **Dictate anywhere.** Hold Fn to talk, or double-tap it for hands-free. Esc cancels.
- **English, Hindi and more.** It detects which language you spoke. Dozens more languages can be downloaded.
- **Hinglish.** Hindi can be written in Devanagari or in English letters ("Kal milte hain").
- **Cleanup.** Removes "um" and stutters. Apple's on-device model resolves self-corrections and formats lists.
- **Carries on.** A second dictation continues the first, with the right space, capital and punctuation.
- **Command Mode.** Select text, hold Fn + Control, and say "make this shorter".
- **Dictionary, snippets, tone per app, history and a scratchpad.**

## Install

You need an Apple silicon Mac with macOS 26 or later and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/SamanwayBaranwal/echo.git
cd echo
./get-models.sh large     # leave out "large" to skip the 874 MB high-accuracy English model
./build.sh install
```

Open Echo and allow the microphone and Accessibility. If Fn also opens the emoji picker, set
System Settings > Keyboard > "Press Globe key to" to "Do Nothing".
Smart cleanup and Command Mode need Apple Intelligence turned on.

## How it works

| Speech | Model |
|---|---|
| English and European languages, 4 seconds or longer | TheWhisper Large v3 Turbo, through whisper.cpp |
| Short phrases, Hindi and other Indian languages | TinyASR |

Results from `echo-check bench` on an M5 MacBook Air, with 50 FLEURS test recordings per language:

| | TinyASR | TheWhisper |
|---|---|---|
| English word errors | 6.5% | 4.7% |
| English word errors, noise and echo added | 12.2% | 7.7% |
| Hindi word errors | 10.6% | 11.6% |

## Development

- Checks: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift run echo-check`
- Your data stays in `~/Library/Application Support/Echo`.
- `Vendor/tinyasr/lib/libtinyasr.a` is TinyASR at commit c2e03f2, built with `cargo build --release --features c-api`.
- `Vendor/whisper` is the macOS part of whisper.cpp release b5907.
- Without a `Signing` folder the app is signed ad hoc, and macOS asks for its permissions again after each rebuild.

## Credits

[TinyASR](https://github.com/dkaraush/tinyasr) by Telegram (Apache 2.0),
[TheWhisper Large v3 Turbo](https://huggingface.co/TheStageAI/thewhisper-large-v3-turbo) by TheStage AI (CC BY 4.0),
[whisper.cpp](https://github.com/ggml-org/whisper.cpp) (MIT) and [Silero VAD](https://github.com/snakers4/silero-vad) (MIT).
