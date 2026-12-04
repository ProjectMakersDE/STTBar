import XCTest
import AVFoundation
@testable import STTBar

private func makeConfig(language: String = "de", provider: String = "lmstudio") -> TranscriptionConfig {
    TranscriptionConfig(whisperURL: "http://localhost:8000/v1/audio/transcriptions",
                        whisperModel: "Systran/faster-whisper-base", language: language,
                        postprocessEnabled: false, provider: provider, lmStudioURL: "http://localhost:1234/api/v1/chat",
                        llmModel: "m", promptBody: "SYS", transcribeTimeout: 30,
                        postprocessTimeout: 60, temperature: 0, reasoning: "off",
                        replacements: ReplacementStore(directory: FileManager.default.temporaryDirectory),
                        source: "server", localModel: "")
}

final class TranscriptionConfigTests: XCTestCase {
    // The Whisper timeout field must drive the transcribe timeout; it was
    // accidentally wired to the LLM (postprocess) timeout.
    func testFromModelKeepsTranscribeAndPostprocessTimeoutsApart() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sttbar-config-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = SettingsModel(installDir: dir)
        model.transcribeTimeout = "45"
        model.postprocessTimeout = "90"
        let config = TranscriptionConfig.from(model)
        XCTAssertEqual(config.transcribeTimeout, 45)
        XCTAssertEqual(config.postprocessTimeout, 90)
    }

    func testLanguageOmittedWhenAuto() {
        XCTAssertNil(TranscriptionConfig.languageParam(for: "auto"))
        XCTAssertNil(TranscriptionConfig.languageParam(for: "  AUTO "))
        XCTAssertNil(TranscriptionConfig.languageParam(for: ""))
        XCTAssertEqual(TranscriptionConfig.languageParam(for: "de"), "de")
    }
}

final class WhisperClientTests: XCTestCase {
    func testBodyIncludesModelResponseFormatAndLanguage() {
        let body = WhisperClient().multipartBody(audioData: Data([0x52, 0x49, 0x46, 0x46]),
            filename: "recording.wav", config: makeConfig(language: "de"), boundary: "B")
        let s = String(decoding: body, as: UTF8.self)
        XCTAssertTrue(s.contains("name=\"model\"\r\n\r\nSystran/faster-whisper-base"))
        XCTAssertTrue(s.contains("name=\"response_format\"\r\n\r\njson"))
        XCTAssertTrue(s.contains("name=\"language\"\r\n\r\nde"))
        XCTAssertTrue(s.contains("name=\"file\"; filename=\"recording.wav\""))
    }

    func testBodyOmitsLanguageWhenAuto() {
        let body = WhisperClient().multipartBody(audioData: Data([0x00]),
            filename: "r.wav", config: makeConfig(language: "auto"), boundary: "B")
        let s = String(decoding: body, as: UTF8.self)
        XCTAssertFalse(s.contains("name=\"language\""))
    }

    func testParseTextReadsTextField() {
        let json = #"{"text":"hallo welt"}"#.data(using: .utf8)!
        XCTAssertEqual(WhisperClient.parseText(json), "hallo welt")
        XCTAssertNil(WhisperClient.parseText(#"{"text":""}"#.data(using: .utf8)!))
        XCTAssertNil(WhisperClient.parseText(Data("not json".utf8)))
    }
}

final class LLMClientTests: XCTestCase {
    func testOpenAIBodyHasSystemAndUserMessages() {
        let data = LLMClient.body(provider: "openai", model: "m", prompt: "SYS", transcript: "USR", temperature: 0, reasoning: "off")
        let obj = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        let messages = obj["messages"] as! [[String: String]]
        XCTAssertEqual(messages[0]["role"], "system")
        XCTAssertEqual(messages[0]["content"], "SYS")
        XCTAssertEqual(messages[1]["role"], "user")
        XCTAssertEqual(messages[1]["content"], "USR")
        XCTAssertEqual(obj["stream"] as? Bool, false)
    }

    func testOpenRouterProviderOrderIsSentOnlyWhenSet() {
        let plain = try! JSONSerialization.jsonObject(with: LLMClient.body(
            provider: "openai", model: "m", prompt: "S", transcript: "U", temperature: 0, reasoning: "off")) as! [String: Any]
        XCTAssertNil(plain["provider"])

        let routed = try! JSONSerialization.jsonObject(with: LLMClient.body(
            provider: "openai", model: "m", prompt: "S", transcript: "U", temperature: 0, reasoning: "off",
            providerOrder: ["relace/fp4", "deepinfra"], allowFallbacks: false)) as! [String: Any]
        let routing = routed["provider"] as! [String: Any]
        XCTAssertEqual(routing["order"] as? [String], ["relace/fp4", "deepinfra"])
        XCTAssertEqual(routing["allow_fallbacks"] as? Bool, false)
    }

    func testProviderOrderParsingAndHostCheck() {
        XCTAssertEqual(LLMClient.parseProviderOrder(" relace/fp4 ,, deepinfra\n"), ["relace/fp4", "deepinfra"])
        XCTAssertTrue(LLMClient.isOpenRouter(LLMClient.openRouterURL))
        XCTAssertFalse(LLMClient.isOpenRouter("http://localhost:1234/v1/chat/completions"))
        XCTAssertFalse(LLMClient.isOpenRouter("https://evil.example/openrouter.ai"))
    }

    func testRequestToOtherHostNeverCarriesProviderRouting() throws {
        var config = makeConfig()
        config.provider = "openai"
        config.lmStudioURL = "http://localhost:1234/v1/chat/completions"
        config.llmProviderOrder = "relace/fp4"
        let req = try XCTUnwrap(LLMClient.makeRequest(transcript: "t", config: config, prompt: "SYS"))
        let obj = try JSONSerialization.jsonObject(with: try XCTUnwrap(req.httpBody)) as! [String: Any]
        XCTAssertNil(obj["provider"])
        config.lmStudioURL = LLMClient.openRouterURL
        let routed = try XCTUnwrap(LLMClient.makeRequest(transcript: "t", config: config, prompt: "SYS"))
        let routedObj = try JSONSerialization.jsonObject(with: try XCTUnwrap(routed.httpBody)) as! [String: Any]
        XCTAssertNotNil(routedObj["provider"])
    }

    func testLMStudioBodyUsesInputField() {
        let data = LLMClient.body(provider: "lmstudio", model: "m", prompt: "SYS", transcript: "USR", temperature: 0, reasoning: "off")
        let obj = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(obj["input"] as? String, "SYS\n\nUSR")
        XCTAssertEqual(obj["store"] as? Bool, false)
        XCTAssertEqual(obj["reasoning"] as? String, "off")
    }

    func testParseOpenAIResponse() {
        let json = #"{"choices":[{"message":{"content":"ok"}}]}"#.data(using: .utf8)!
        XCTAssertEqual(LLMClient.parse(provider: "openai", json), "ok")
    }

    func testParseLMStudioResponseConcatenatesMessageContent() {
        let json = #"{"output":[{"type":"reasoning","content":"x"},{"type":"message","content":"ok"}]}"#.data(using: .utf8)!
        XCTAssertEqual(LLMClient.parse(provider: "lmstudio", json), "ok")
    }
}

final class AudioRecorderTests: XCTestCase {
    func testTargetFormatIs16kMono16bit() {
        XCTAssertEqual(AudioRecorder.targetSettings[AVSampleRateKey] as? Int, 16000)
        XCTAssertEqual(AudioRecorder.targetSettings[AVNumberOfChannelsKey] as? Int, 1)
        XCTAssertEqual(AudioRecorder.targetSettings[AVLinearPCMBitDepthKey] as? Int, 16)
    }

    // After sleep/wake or display/dock changes the cached AVAudioEngine input
    // can report a dead format (0 Hz / 0 channels). Installing a tap with such
    // a format raises an Objective-C exception that Swift cannot catch, so the
    // recorder must reject it up front instead of crashing the app.
    func testDeadInputFormatsAreRejected() {
        XCTAssertFalse(AudioRecorder.isUsableInputFormat(sampleRate: 0, channelCount: 0))
        XCTAssertFalse(AudioRecorder.isUsableInputFormat(sampleRate: 0, channelCount: 1))
        XCTAssertFalse(AudioRecorder.isUsableInputFormat(sampleRate: 48_000, channelCount: 0))
    }

    func testLiveInputFormatsAreAccepted() {
        XCTAssertTrue(AudioRecorder.isUsableInputFormat(sampleRate: 48_000, channelCount: 1))
        XCTAssertTrue(AudioRecorder.isUsableInputFormat(sampleRate: 16_000, channelCount: 2))
        XCTAssertTrue(AudioRecorder.isUsableInputFormat(sampleRate: 44_100, channelCount: 1))
    }

    func testChannelSelectionClampsToTheDevice() {
        XCTAssertEqual(AudioRecorder.effectiveChannel(requested: 0, hardware: 4), 0)
        XCTAssertEqual(AudioRecorder.effectiveChannel(requested: 4, hardware: 4), 4)
        XCTAssertEqual(AudioRecorder.effectiveChannel(requested: 5, hardware: 4), 0)
        XCTAssertEqual(AudioRecorder.effectiveChannel(requested: 2, hardware: 1), 0)
        XCTAssertEqual(AudioRecorder.effectiveChannel(requested: -1, hardware: 18), 0)
    }

    func testNoAudioInputErrorExplainsItself() {
        let message = AudioRecorderError.noAudioInput.localizedDescription
        XCTAssertFalse(message.isEmpty)
    }
}

final class TranscriptionSourceTests: XCTestCase {
    func testSourceMapping() {
        XCTAssertEqual(TranscriptionSource(rawValue: "local"), .local)
        XCTAssertEqual(TranscriptionSource(rawValue: "selfhost"), .selfHost)
        XCTAssertEqual(TranscriptionSource(rawValue: "server"), .server)
        XCTAssertNil(TranscriptionSource(rawValue: "bogus"))
    }

    func testIsLocalOnlyForLocal() {
        XCTAssertTrue(Transcribers.isLocal(.local))
        XCTAssertFalse(Transcribers.isLocal(.server))
        XCTAssertFalse(Transcribers.isLocal(.selfHost))
    }
}

final class WhisperModelManagerTests: XCTestCase {
    func testRecommendsParakeetOnEveryMac() {
        let m = WhisperModelManager()
        XCTAssertEqual(m.recommendedModel(physicalMemoryBytes: 8 * 1_073_741_824), "parakeet-ultra")
        XCTAssertEqual(m.recommendedModel(physicalMemoryBytes: 32 * 1_073_741_824), "parakeet-ultra")
    }
}

final class NativeBackendModeTests: XCTestCase {
    func testModeMapping() {
        XCTAssertTrue(NativeBackend.usesLLM(.full))
        XCTAssertTrue(NativeBackend.usesLLM(.second))
        XCTAssertFalse(NativeBackend.usesLLM(.raw))
    }

    // Each LLM hotkey sends its own prompt, unchanged: the app adds nothing,
    // a translation is whatever the prompt asks for.
    func testEachLLMModeUsesItsOwnPrompt() throws {
        var config = makeConfig(provider: "openai")
        config.secondPromptBody = "SECOND"
        XCTAssertEqual(config.prompt(for: .full), "SYS")
        XCTAssertEqual(config.prompt(for: .second), "SECOND")
        let request = try XCTUnwrap(LLMClient.makeRequest(transcript: "USR", config: config, prompt: config.prompt(for: .second)))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
        let messages = try XCTUnwrap(body["messages"] as? [[String: String]])
        XCTAssertEqual(messages.map { $0["content"] }, ["SECOND", "USR"])
    }

    // Hotkey preferences and history entries were written with this raw value.
    func testSecondModeKeepsItsStoredName() {
        XCTAssertEqual(SttMode.second.rawValue, "english")
    }
}

// STT_PROMPT: a formatted sentence sent as Whisper `prompt` so the decoder keeps
// casing and punctuation even on poor audio. It must never leak into the output.
final class WhisperPromptTests: XCTestCase {
    func testPromptParamFallsBackToLanguageDefault() {
        let de = TranscriptionConfig.promptParam(for: "", language: "de")
        XCTAssertNotNil(de)
        XCTAssertTrue(de!.contains("."), "default prompt must carry punctuation")
        XCTAssertNotNil(TranscriptionConfig.promptParam(for: "  ", language: "en"))
        XCTAssertNotEqual(TranscriptionConfig.promptParam(for: "", language: "de"),
                          TranscriptionConfig.promptParam(for: "", language: "en"))
        XCTAssertNil(TranscriptionConfig.promptParam(for: "", language: "auto"))
        XCTAssertNil(TranscriptionConfig.promptParam(for: "", language: "fr"))
    }

    func testPromptParamHonoursExplicitValueAndOff() {
        XCTAssertEqual(TranscriptionConfig.promptParam(for: " Hallo Welt. ", language: "de"), "Hallo Welt.")
        XCTAssertNil(TranscriptionConfig.promptParam(for: "off", language: "de"))
        XCTAssertNil(TranscriptionConfig.promptParam(for: " OFF ", language: "en"))
    }

    func testBodyIncludesPrompt() {
        var config = makeConfig(language: "de")
        config.whisperPrompt = "Hallo, das ist ein Test."
        let s = String(decoding: WhisperClient().multipartBody(audioData: Data([1]), filename: "r.wav", config: config, boundary: "B"), as: UTF8.self)
        XCTAssertTrue(s.contains("name=\"prompt\"\r\n\r\nHallo, das ist ein Test."))
    }

    func testBodyOmitsPromptWhenOff() {
        var config = makeConfig(language: "de")
        config.whisperPrompt = "off"
        let s = String(decoding: WhisperClient().multipartBody(audioData: Data([1]), filename: "r.wav", config: config, boundary: "B"), as: UTF8.self)
        XCTAssertFalse(s.contains("name=\"prompt\""))
    }

    func testEchoedPromptIsStrippedFromTranscript() {
        let p = "Hallo, das ist ein Test."
        XCTAssertEqual(WhisperClient.stripEchoedPrompt("Hallo, das ist ein Test. Bitte Milch kaufen.", prompt: p), "Bitte Milch kaufen.")
        XCTAssertEqual(WhisperClient.stripEchoedPrompt("hallo, das ist ein test.\nBitte Milch kaufen.", prompt: p), "Bitte Milch kaufen.")
        XCTAssertEqual(WhisperClient.stripEchoedPrompt("Bitte Milch kaufen.", prompt: p), "Bitte Milch kaufen.")
        XCTAssertEqual(WhisperClient.stripEchoedPrompt("Bitte Milch kaufen.", prompt: nil), "Bitte Milch kaufen.")
        // A transcript that is only the echoed prompt yields nothing (caller reports noText).
        XCTAssertEqual(WhisperClient.stripEchoedPrompt("Hallo, das ist ein Test.", prompt: p), "")
    }
}

// Decoding fields understood by the ProjectMakers whisper.cpp server:
// Silero VAD, beam search and disabling the temperature fallback.
final class WhisperDecodeFieldTests: XCTestCase {
    private func body(_ edit: (inout TranscriptionConfig) -> Void) -> String {
        var config = makeConfig(language: "de")
        edit(&config)
        return String(decoding: WhisperClient().multipartBody(audioData: Data([1]), filename: "r.wav", config: config, boundary: "B"), as: UTF8.self)
    }

    func testDefaultsRequestVadBeamAndNoFallback() {
        let s = body { _ in }
        XCTAssertTrue(s.contains("name=\"vad_filter\"\r\n\r\ntrue"))
        XCTAssertTrue(s.contains("name=\"beam_size\"\r\n\r\n5"))
        XCTAssertTrue(s.contains("name=\"temperature\"\r\n\r\n0"))
        XCTAssertTrue(s.contains("name=\"temperature_inc\"\r\n\r\n0"))
    }

    func testFieldsCanBeTurnedOff() {
        let s = body { $0.vadFilter = false; $0.beamSize = ""; $0.temperatureFallback = true }
        XCTAssertFalse(s.contains("name=\"vad_filter\""))
        XCTAssertFalse(s.contains("name=\"beam_size\""))
        XCTAssertFalse(s.contains("name=\"temperature\""))
        XCTAssertFalse(s.contains("name=\"temperature_inc\""))
    }

    func testBeamSizeIsValidated() {
        XCTAssertEqual(TranscriptionConfig.beamSizeParam(for: " 3 "), "3")
        XCTAssertNil(TranscriptionConfig.beamSizeParam(for: ""))
        XCTAssertNil(TranscriptionConfig.beamSizeParam(for: "0"))
        XCTAssertNil(TranscriptionConfig.beamSizeParam(for: "abc"))
        XCTAssertEqual(TranscriptionConfig.beamSizeParam(for: "99"), "8")
    }
}
