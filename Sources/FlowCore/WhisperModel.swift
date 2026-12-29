import Foundation
import whisper

/// TheWhisper Large v3 Turbo (TheStage AI, CC-BY-4.0) on the Mac's GPU through whisper.cpp.
/// Not thread-safe: SpeechEngine calls it on its own queue.
final class WhisperModel {
    private let ctx: OpaquePointer

    init(path: String) throws {
        whisper_log_set({ _, _, _ in }, nil)
        var p = whisper_context_default_params()
        p.use_gpu = true
        p.flash_attn = true
        guard let c = whisper_init_from_file_with_params(path, p) else { throw FlowError("The high-accuracy model could not be loaded.") }
        ctx = c
        _ = run([Float](repeating: 0, count: 16000), language: "en", vocabulary: [])   // compiles the GPU code once, up front
    }
    deinit { whisper_free(ctx) }

    static func supports(_ code: String) -> Bool { whisper_lang_id(base(code)) >= 0 }
    /// "hi-Deva" -> "hi": Whisper has one code per language.
    static func base(_ code: String) -> String { String(code.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "en") }

    func transcribe(_ pcm: [Float], language: String, vocabulary: [String]) -> String {
        Self.chunks(pcm).map { run(Array(pcm[$0]), language: Self.base(language), vocabulary: vocabulary) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Pieces of at most 28 s, cut at the quietest moment, since the model hears 30 s at a time.
    static func chunks(_ pcm: [Float]) -> [Range<Int>] {
        let sr = 16000, hop = sr / 20
        var out: [Range<Int>] = [], start = 0
        while pcm.count - start > 28 * sr {
            var best = (Float.infinity, start + 28 * sr)
            for i in stride(from: start + 16 * sr, to: start + 28 * sr - 6 * hop, by: hop) {
                let e = pcm[i..<(i + 6 * hop)].reduce(0) { $0 + $1 * $1 }
                if e < best.0 { best = (e, i + 3 * hop) }
            }
            out.append(start..<best.1)
            start = best.1
        }
        out.append(start..<pcm.count)
        return out
    }

    /// Slower but surer than tinylid on a second or two of speech.
    func detect(_ pcm: [Float], among languages: [String]) -> String? {
        let audio = pcm + [Float](repeating: 0, count: max(3200, 20800 - pcm.count))
        guard whisper_pcm_to_mel(ctx, audio, Int32(audio.count), 4) == 0 else { return nil }
        var probs = [Float](repeating: 0, count: Int(whisper_lang_max_id()) + 1)
        guard whisper_lang_auto_detect(ctx, 0, 4, &probs) >= 0 else { return nil }
        return languages.filter(Self.supports).max { probs[Int(whisper_lang_id(Self.base($0)))] < probs[Int(whisper_lang_id(Self.base($1)))] }
    }

    private func run(_ pcm: [Float], language: String, vocabulary: [String]) -> String {
        var p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        p.print_progress = false; p.print_realtime = false; p.print_timestamps = false; p.print_special = false
        p.no_context = true
        p.no_timestamps = true
        p.single_segment = true
        p.suppress_blank = true
        p.n_threads = 4
        // The model is trained for 10, 15, 20 and 30 s windows; a short one is several times faster.
        // Under 4 s only the full window is safe: with a short one it repeats the phrase two or three times.
        let s = Double(pcm.count) / 16000
        p.audio_ctx = s < 4 ? 1500 : s <= 9.5 ? 500 : s <= 14.5 ? 750 : s <= 19.5 ? 1000 : 1500
        // whisper.cpp ignores clips under 1 s, so short ones are padded with silence.
        let audio = pcm + [Float](repeating: 0, count: max(3200, 20800 - pcm.count))
        let ok = language.withCString { l in
            (vocabulary.isEmpty ? "" : vocabulary.joined(separator: ", ") + ".").withCString { v in
                p.language = l
                p.initial_prompt = vocabulary.isEmpty ? nil : v
                return whisper_full(ctx, p, audio, Int32(audio.count))
            }
        }
        guard ok == 0 else { return "" }
        return (0..<whisper_full_n_segments(ctx)).compactMap { whisper_full_get_segment_text(ctx, $0).map { String(cString: $0) } }
            .joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
