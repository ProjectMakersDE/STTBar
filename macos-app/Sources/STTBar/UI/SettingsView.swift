import AppKit
import SwiftUI

/// Native settings window content bound to `SettingsModel`.
struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var dataFolders: DataFolderModel
    @ObservedObject private var loc = Localization.shared
    var openEditor: (String) -> Void

    var body: some View {
        TabView {
            ServerTab(model: model).tabItem { Label(L("Server", "Server"), systemImage: "server.rack") }
            ProfilesTab(model: model).tabItem { Label(L("Profile", "Profiles"), systemImage: "switch.2") }
            VocabularyTab(model: model).tabItem { Label(L("Wörterbuch", "Vocabulary"), systemImage: "text.book.closed") }
            PromptsTab(model: model, openEditor: openEditor).tabItem { Label(L("Prompts", "Prompts"), systemImage: "text.bubble") }
            ShortcutsTab(model: model).tabItem { Label(L("Shortcuts", "Shortcuts"), systemImage: "command") }
            DisplayTab(model: model).tabItem { Label(L("Anzeige", "Display"), systemImage: "rectangle.on.rectangle") }
            PrivacyTab(model: model).tabItem { Label(L("Datenschutz", "Privacy"), systemImage: "lock") }
            GeneralTab(model: model, dataFolders: dataFolders).tabItem { Label(L("Allgemein", "General"), systemImage: "gearshape") }
        }
        .frame(width: 780, height: 620)
        .padding()
    }
}

private struct ServerTab: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var loc = Localization.shared
    @StateObject private var models = WhisperModelManager()
    @ObservedObject private var localStatus = LocalModelStatus.shared
    @State private var autostart = LoginItem.isEnabled
    @State private var audioDevices: [String] = []
    @State private var stopObservingDevices: (() -> Void)?

    var body: some View {
        Form {
            Section(L("Transkriptions-Quelle", "Transcription source")) {
                Picker(L("Quelle", "Source"), selection: $model.transcriptionSource) {
                    Text(L("Server-URL", "Server URL")).tag(TranscriptionSource.server.rawValue)
                    Text(L("Selbst hosten", "Self-host")).tag(TranscriptionSource.selfHost.rawValue)
                    Text(L("Eingebaut / lokal", "Built-in / local")).tag(TranscriptionSource.local.rawValue)
                }
                .pickerStyle(.segmented)
                Text(L("Lokal läuft offline auf dem Mac (Parakeet oder WhisperKit). Server und Selbst-Host nutzen einen Whisper-Endpunkt. Wird nach Anwenden aktiv.",
                       "Local runs offline on the Mac (Parakeet or WhisperKit). Server and Self-host use a Whisper endpoint. Takes effect after Apply."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Audio-Eingang", "Audio input")) {
                Picker(L("Mikrofon", "Microphone"), selection: $model.audioInputDevice) {
                    ForEach(AudioInputCatalog.deviceIds(available: audioDevices, current: model.audioInputDevice), id: \.self) { id in
                        Text(audioDeviceLabel(id)).tag(id)
                    }
                }
                Text(L("Automatisch nutzt das Standard-Mikrofon. Wird nach Anwenden aktiv.",
                       "Automatic uses the default microphone. Takes effect after Apply."))
                    .font(.caption).foregroundStyle(.secondary)
                Picker(L("Eingangskanal", "Input channel"), selection: $model.audioInputChannel) {
                    Text(L("Kanal 1+2 gemischt", "Channels 1+2 mixed")).tag(0)
                    ForEach(1...32, id: \.self) { Text(L("Kanal \($0)", "Channel \($0)")).tag($0) }
                }
                Text(L("Für Audio-Interfaces mit mehreren Eingängen: nimmt nur diesen Kanal auf. Gibt es den Kanal am Gerät nicht, gilt „1+2 gemischt“. Wird nach Anwenden aktiv.",
                       "For multi-input audio interfaces: records only this channel. If the device has no such channel, “1+2 mixed” is used. Takes effect after Apply."))
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(L("Bluetooth-Mikrofone vermeiden", "Avoid Bluetooth microphones"),
                       isOn: $model.avoidBluetoothMic)
                Text(L("Aufnahmen über AirPods & Co. schalten das Headset in den Konversationsmodus: Musik wird dumpf und die Lautstärke springt. Bei „Automatisch“ weicht STTBar dann auf das eingebaute Mikrofon aus. Ein bewusst gewähltes Bluetooth-Mikrofon wird trotzdem benutzt.",
                       "Recording through AirPods & co. switches the headset into conversation mode: music turns dull and the volume jumps. On “Automatic” STTBar falls back to the built-in microphone instead. A Bluetooth microphone you pick yourself is still used."))
                    .font(.caption).foregroundStyle(.secondary)
                Picker(L("Bluetooth-Mikro bereithalten", "Keep Bluetooth mic ready"), selection: $model.bluetoothWarmSeconds) {
                    Text(L("Aus", "Off")).tag(0)
                    Text(L("30 Sekunden", "30 seconds")).tag(30)
                    Text(L("2 Minuten", "2 minutes")).tag(120)
                    Text(L("10 Minuten", "10 minutes")).tag(600)
                }
                Text(L("AirPods brauchen etwa 2 Sekunden, bis sie nach dem Start Audio liefern. Mit Bereithalten bleibt das Mikrofon nach einem Diktat so lange offen und die nächste Aufnahme startet sofort. Währenddessen bleiben die AirPods im Headset-Modus. Beim ersten Start ertönt ein kurzer Ton, sobald Audio ankommt.",
                       "AirPods need about 2 seconds after the start before they deliver audio. With keep-ready the microphone stays open for this long after a dictation and the next recording starts instantly. The AirPods stay in headset mode meanwhile. On a cold start a short tone sounds once audio arrives."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if model.transcriptionSource != TranscriptionSource.local.rawValue {
                Section("Whisper") {
                    TextField(L("Whisper-URL", "Whisper URL"), text: $model.whisperURL)
                    SecureField(L("API-Key (optional)", "API key (optional)"), text: $model.whisperAPIKey)
                    Text(L("Nur nötig, wenn der Server einen Key verlangt. STTBar legt ihn im Schlüsselbund ab und schickt ihn nur an diesen Server.",
                           "Only needed if the server asks for a key. STTBar keeps it in the keychain and sends it only to this server."))
                        .font(.caption).foregroundStyle(.secondary)
                    Picker(L("Whisper-Modell", "Whisper model"), selection: $model.whisperModel) {
                        ForEach(SettingsModel.whisperPresets, id: \.self) { Text($0).tag($0) }
                        if !SettingsModel.whisperPresets.contains(model.whisperModel) {
                            Text(model.whisperModel).tag(model.whisperModel)
                        }
                    }
                    TextField(L("Whisper-Modell", "Whisper model"), text: $model.whisperModel)
                    TextField(L("Sprache", "Language"), text: $model.language)
                    TextField(L("Whisper-Timeout (s)", "Whisper timeout (s)"), text: $model.transcribeTimeout)
                    TextField(L("Stil-Prompt", "Style prompt"), text: $model.whisperPrompt,
                              prompt: Text(TranscriptionConfig.defaultPrompt(language: model.language) ?? L("leer = kein Prompt", "empty = no prompt")))
                    Text(L("Ein sauber formatierter Satz, den Whisper als Vorkontext sieht. Hält Groß-/Kleinschreibung und Satzzeichen auch bei schlechtem Ton stabil und landet nie im Text. Leer = Standard für die Sprache, „off“ = kein Prompt.",
                           "A well-formed sentence Whisper sees as preceding context. Keeps casing and punctuation stable on poor audio and never ends up in the text. Empty = default for the language, “off” = no prompt."))
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle(L("Stille und Geräusche entfernen (VAD)", "Remove silence and noise (VAD)"), isOn: $model.vadFilter)
                    TextField(L("Beam-Search-Breite", "Beam search width"), text: $model.beamSize,
                              prompt: Text(L("leer = Server-Standard", "empty = server default")))
                    Toggle(L("Temperatur-Fallback", "Temperature fallback"), isOn: $model.temperatureFallback)
                    Text(L("Für den whisper.cpp-Server. VAD schneidet Stille weg, Beam Search stabilisiert die ersten Wörter, ohne Fallback bleibt die Schreibweise gleichmäßiger. Andere Endpunkte kennen diese Felder eventuell nicht.",
                           "For the whisper.cpp server. VAD trims silence, beam search steadies the first words, and without fallback the formatting stays consistent. Other endpoints may not know these fields."))
                        .font(.caption).foregroundStyle(.secondary)
                    if model.transcriptionSource == TranscriptionSource.selfHost.rawValue {
                        Button(L("localhost einsetzen + Anleitung öffnen", "Use localhost + open guide")) {
                            model.whisperURL = "http://localhost:8082/v1/audio/transcriptions"
                            if let url = URL(string: "https://github.com/ProjectMakersDE/STTBar#local-whisper-server-nvidia-gpu-only") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            }
            if model.transcriptionSource == TranscriptionSource.local.rawValue {
                Section(L("Lokales Modell", "Local model")) {
                    Picker(L("Modell", "Model"), selection: $model.localModel) {
                        Text(L("Automatisch (empfohlen)", "Automatic (recommended)")).tag("")
                        ForEach(WhisperModelManager.presets, id: \.self) { Text(LocalModels.label($0)).tag($0) }
                        if !model.localModel.isEmpty && !WhisperModelManager.presets.contains(model.localModel) {
                            Text(model.localModel).tag(model.localModel)
                        }
                    }
                    Text(L("Empfehlung für diesen Mac: ", "Recommended for this Mac: ") + LocalModels.label(models.recommendedForThisMac()))
                        .font(.caption).foregroundStyle(.secondary)
                    if !localStatus.isReady(OnboardingReadiness.requestedLocalModel(model.localModel)) {
                        Text(LocalModels.firstLoadNotice)
                            .font(.callout.weight(.semibold)).foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Button(L("Modell laden", "Load model")) { models.loadModel(model.localModel) }
                            .disabled(models.working || localStatus.isLoading)
                        if models.working || localStatus.isLoading { ProgressView().controlSize(.small) }
                        if let s = localStatus.text ?? models.status { Text(s).font(.caption).foregroundStyle(.secondary) }
                    }
                    Toggle(L("Modell beim App-Start laden", "Load model when the app starts"), isOn: $model.localPreload)
                    Toggle(L("STTBar beim Login starten", "Launch STTBar at login"), isOn: $autostart)
                        .onChange(of: autostart) { _, on in
                            if !LoginItem.setEnabled(on) { autostart = LoginItem.isEnabled }
                        }
                    Text(L("Beides zusammen lädt das Modell direkt nach dem Systemstart, damit das erste Diktat nicht warten muss.",
                           "Together they load the model right after the system starts, so the first dictation does not wait."))
                        .font(.caption).foregroundStyle(.secondary)
                    TextField(L("Sprache", "Language"), text: $model.language)
                }
            }
            Section(L("Nachbearbeitung", "Post-processing")) {
                Toggle(L("LLM aktiv", "LLM enabled"), isOn: $model.postprocessEnabled)
                Text(L("Optional. Ohne LLM fügen alle Modi das Transkript direkt ein.",
                       "Optional. Without an LLM every mode inserts the transcript as is."))
                    .font(.caption).foregroundStyle(.secondary)
                if model.postprocessEnabled {
                    Picker(L("Provider", "Provider"), selection: $model.provider) {
                        Text("LM Studio").tag("lmstudio")
                        Text(L("OpenAI-kompatibel", "OpenAI-compatible")).tag("openai")
                    }
                    TextField(L("LLM-URL", "LLM URL"), text: $model.lmStudioURL)
                    SecureField(L("API-Key (optional)", "API key (optional)"), text: $model.llmAPIKey)
                    TextField(L("LLM-Modell", "LLM model"), text: $model.llmModel)
                    if LLMClient.isOpenRouter(model.lmStudioURL) {
                        TextField(L("OpenRouter-Provider (Reihenfolge)", "OpenRouter providers (order)"),
                                  text: $model.llmProviderOrder, prompt: Text("relace/fp4, deepinfra/fp8"))
                        Toggle(L("Fallback auf andere Provider", "Fall back to other providers"),
                               isOn: $model.llmProviderFallbacks)
                        Text(L("Kommagetrennte Provider-Slugs, in dieser Reihenfolge versucht. Leer lässt OpenRouter wählen. Ohne Fallback schlägt der Aufruf fehl, wenn kein gelisteter Provider antwortet.",
                               "Comma-separated provider slugs, tried in this order. Empty lets OpenRouter choose. Without fallback the call fails when none of the listed providers answers."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(L("Lokal zum Beispiel LM Studio oder Ollama, gehostet zum Beispiel OpenRouter. Der Key liegt im Schlüsselbund und geht nur an den Server dieser URL.",
                               "Local, for example LM Studio or Ollama; hosted, for example OpenRouter. The key stays in the keychain and only goes to the server of this URL."))
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(L("OpenRouter einsetzen", "Use OpenRouter")) {
                            model.lmStudioURL = LLMClient.openRouterURL
                            model.provider = "openai"
                        }
                    }
                    TextField(L("LLM-Timeout (s)", "LLM timeout (s)"), text: $model.postprocessTimeout)
                    TextField(L("Warnschwelle (s)", "Warn threshold (s)"), text: $model.postprocessWarnSeconds)
                    Toggle(L("Bei LLM-Fehler das Transkript einfügen", "Insert the transcript when the LLM fails"),
                           isOn: $model.autoRawFallback)
                    Text(L("Empfohlen. Ausgeschaltet geht ein Diktat verloren, wenn das LLM nicht antwortet.",
                           "Recommended. When off, a dictation is lost if the LLM does not answer."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                HStack {
                    Button(L("Anwenden", "Apply")) { model.applyEnvChanges() }
                        .keyboardShortcut("s")
                    Button(L("Rückgängig", "Revert")) { model.revertEnvChanges() }
                    Spacer()
                    if let message = model.validationMessage ?? model.saveMessage {
                        Text(message).font(.caption)
                            .foregroundStyle(model.validationMessage == nil ? Color.secondary : Color.red)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            audioDevices = AudioInputDevices.available()
            stopObservingDevices?()
            stopObservingDevices = AudioDevices.observeDeviceList { audioDevices = AudioInputDevices.available() }
        }
        .onDisappear { stopObservingDevices?(); stopObservingDevices = nil }
    }

    /// Display label for an audio-device env value in the picker.
    private func audioDeviceLabel(_ id: String) -> String {
        if id.isEmpty { return L("Automatisch", "Automatic") }
        return audioDevices.contains(id) ? id : id + L(" (nicht verbunden)", " (disconnected)")
    }
}

private struct ProfilesTab: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var loc = Localization.shared
    @State private var selected: String?
    @State private var profileName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(L("Profilname", "Profile name"), text: $profileName)
                Button(L("Aktuelles Profil speichern", "Save current profile")) {
                    model.saveCurrentProfile(name: profileName.isEmpty ? L("Neues Profil", "New profile") : profileName)
                    selected = model.profiles.activeId
                }
            }
            List(selection: $selected) {
                ForEach(model.profiles.profiles) { profile in
                    VStack(alignment: .leading) {
                        Text(profile.name)
                        Text("\(profile.whisperModel) · \(profile.postprocessEnabled ? profile.postprocessModel : L("Raw", "Raw"))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(profile.id)
                }
            }
            HStack {
                Button(L("Aktivieren", "Activate")) {
                    if let id = selected, let p = model.profiles.profiles.first(where: { $0.id == id }) {
                        model.applyProfile(p)
                    }
                }
                .disabled(selected == nil)
                Button(L("Löschen", "Delete"), role: .destructive) { if let id = selected { model.removeProfile(id); selected = nil } }
                    .disabled(selected == nil)
            }
            SettingsFeedback(model: model)
        }
        .padding(.top, 4)
        .onAppear { selected = model.profiles.activeId }
    }
}

private struct VocabularyTab: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var loc = Localization.shared
    @State private var entries: [ReplacementEntry] = []
    @State private var previewInput = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(L("Eintrag hinzufügen", "Add entry")) { entries.append(ReplacementEntry(from: "", to: "")) }
                Button(L("Speichern", "Save")) { model.saveReplacements(entries) }
                Button(L("Neu laden", "Reload")) { entries = model.replacements.entries }
                Spacer()
                Text(model.replacements.url.path).font(.caption).foregroundStyle(.secondary)
            }
            List {
                ForEach($entries) { $entry in
                    HStack {
                        Toggle("", isOn: $entry.enabled).labelsHidden()
                        TextField(L("von", "from"), text: $entry.from)
                        Image(systemName: "arrow.right")
                        TextField(L("nach", "to"), text: $entry.to)
                        TextField(L("Kategorie", "Category"), text: $entry.category)
                        TextField(L("Kommentar", "Comment"), text: $entry.comment)
                        Button {
                            entries.removeAll { $0.id == entry.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            HStack {
                TextField(L("Vorschau-Text", "Preview text"), text: $previewInput)
                Text(preview(entries, input: previewInput)).foregroundStyle(.secondary)
            }
        }
        .onAppear { entries = model.replacements.entries }
    }

    private func preview(_ entries: [ReplacementEntry], input: String) -> String {
        var output = input
        for entry in entries where entry.enabled && !entry.from.isEmpty {
            output = output.replacingOccurrences(of: entry.from, with: entry.to, options: [.caseInsensitive, .diacriticInsensitive])
        }
        return output
    }
}

private struct PromptsTab: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var loc = Localization.shared
    var openEditor: (String) -> Void
    @State private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            List(selection: $selection) {
                ForEach(model.prompts.prompts) { p in
                    HStack {
                        Image(systemName: p.id == model.prompts.activeId ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(p.id == model.prompts.activeId ? Color.accentColor : .secondary)
                        VStack(alignment: .leading) {
                            Text(p.title)
                            Text("\(p.versions.count) \(L("Versionen", "versions"))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if p.id == model.prompts.secondId {
                            Text(L("Zweiter Prompt", "Second prompt")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                    .tag(p.id)
                }
            }
            .frame(minHeight: 170)
            HStack {
                Button(L("Aktiv setzen", "Set active")) { if let id = selection { model.setActive(id) } }
                    .disabled(selection == nil)
                Button(L("Als zweiten Prompt", "Set as second")) { if let id = selection { model.setSecondPrompt(id) } }
                    .disabled(selection == nil)
                Button(L("Bearbeiten…", "Edit…")) { if let id = selection ?? model.prompts.activePrompt?.id { openEditor(id) } }
                Button(L("Neu", "New")) {
                    model.addPrompt(title: L("Neuer Prompt", "New prompt"), body: "")
                    selection = model.prompts.prompts.last?.id
                }
                Button(L("Duplizieren", "Duplicate")) {
                    if let id = selection, let p = model.prompts.prompts.first(where: { $0.id == id }) {
                        model.addPrompt(title: p.title + L(" (Kopie)", " (copy)"), body: p.body)
                    }
                }
                Button(L("Löschen", "Delete"), role: .destructive) { if let id = selection { model.removePrompt(id) } }
                    .disabled(selection == nil || model.prompts.prompts.count <= 1)
            }
            Text(L("Der aktive Prompt gilt für das Kürzel „Bereinigt“, der zweite für das Kürzel „Zweiter Prompt“. Soll ein Kürzel übersetzen, schreib die Zielsprache in seinen Prompt.",
                   "The active prompt serves the “Cleaned” hotkey, the second one the “Second prompt” hotkey. To make a hotkey translate, name the target language in its prompt."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { selection = model.prompts.activeId }
        .padding(.top, 4)
    }
}

private struct ShortcutsTab: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var loc = Localization.shared

    var body: some View {
        Form {
            ForEach(SttMode.allCases, id: \.self) { mode in
                Section(mode.label) {
                    Text(mode.detail).font(.caption).foregroundStyle(.secondary)
                    HStack {
                        HotkeyRecorder(
                            hotkey: Binding(
                                get: { model.hotkey(mode) },
                                set: { model.setHotkey($0, for: mode) }),
                            onChange: {}
                        )
                        .frame(width: 180, height: 26)
                        Button(L("Standard", "Default")) { model.resetHotkey(mode) }
                    }
                    if let status = model.hotkeyStatuses.first(where: { $0.mode == mode }) {
                        Label(status.message, systemImage: status.state == .registered ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(status.state == .registered ? .green : .orange)
                    }
                    if let warning = model.hotkeyWarning(for: mode) {
                        Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct DisplayTab: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var loc = Localization.shared
    private let anchors = HudAnchor.allCases

    var body: some View {
        Form {
            Section(L("Position", "Position")) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(130)), count: 2), alignment: .leading) {
                    ForEach(anchors, id: \.self) { anchor in
                        Button {
                            model.hudAnchor = anchor
                        } label: {
                            Label(anchor.label, systemImage: model.hudAnchor == anchor ? "largecircle.fill.circle" : "circle")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                Toggle(L("Auf aktivem Monitor anzeigen", "Show on active monitor"), isOn: $model.hudFollowActiveScreen)
                Stepper(L("Versatz X: \(model.hudOffsetX) pt", "Offset X: \(model.hudOffsetX) pt"),
                        value: $model.hudOffsetX, in: -600...600, step: 4)
                Stepper(L("Versatz Y: \(model.hudOffsetY) pt", "Offset Y: \(model.hudOffsetY) pt"),
                        value: $model.hudOffsetY, in: -600...600, step: 4)
            }
            Section(L("Größe", "Size")) {
                HStack {
                    Text(L("Skalierung", "Scale"))
                    Slider(value: $model.hudScale, in: 0.7...2.0, step: 0.05)
                    Text("\(Int((model.hudScale * 100).rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                }
            }
            Section(L("Elemente", "Elements")) {
                Toggle(L("Symbol anzeigen", "Show icon"), isOn: $model.showHudIcon)
                Toggle(L("Timer anzeigen", "Show timer"), isOn: $model.showHudTimer)
                Toggle(L("Waveform anzeigen", "Show waveform"), isOn: $model.showHudWaveform)
            }
            Section("Waveform") {
                Picker(L("Stil", "Style"), selection: $model.hudWaveStyle) {
                    ForEach(HudWaveStyle.allCases, id: \.self) { style in
                        Text(style.label).tag(style)
                    }
                }
                .disabled(!model.showHudWaveform)
                HStack {
                    Text(L("Abkling-Geschwindigkeit", "Release speed"))
                    Slider(value: $model.hudWaveDecaySpeed, in: 0.3...3.0, step: 0.1)
                    Text(String(format: "%.1f×", model.hudWaveDecaySpeed)).monospacedDigit().frame(width: 44, alignment: .trailing)
                }
                .disabled(!model.showHudWaveform)
            }
            Section(L("Hintergrund", "Background")) {
                Toggle(L("Hintergrund anzeigen", "Show background"), isOn: $model.hudBackground)
                ColorPicker(L("Hintergrundfarbe & Transparenz", "Background color & opacity"),
                            selection: $model.hudBackgroundColor, supportsOpacity: true)
                    .disabled(!model.hudBackground)
            }
        }
        .formStyle(.grouped)
    }
}

private struct PrivacyTab: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var loc = Localization.shared

    var body: some View {
        Form {
            Section(L("Verlauf", "History")) {
                Toggle(L("Sensitive Mode", "Sensitive mode"), isOn: $model.sensitiveMode)
                Text(model.effectiveSensitiveMode
                     ? L("Sensitive Mode ist aktiv.", "Sensitive mode is active.")
                     : L("Sensitive Mode ist aus.", "Sensitive mode is off."))
                    .font(.caption).foregroundStyle(.secondary)
                Text(model.effectiveHistoryEnabled
                     ? L("Transkriptverlauf wird gespeichert.", "Transcript history is being saved.")
                     : L("Transkriptverlauf wird nicht gespeichert.", "Transcript history is not being saved."))
                    .font(.caption).foregroundStyle(.secondary)
                if model.privacyChangesPending {
                    Text(L("Änderungen sind noch nicht angewendet.", "Changes have not been applied yet."))
                        .font(.caption).foregroundStyle(.orange)
                }
                Toggle(L("Transkriptverlauf speichern", "Store transcript history"), isOn: $model.historyEnabled)
                    .disabled(model.sensitiveMode)
                TextField(L("Auto-Löschen nach Stunden", "Auto-delete after hours"), text: $model.historyRetentionHours)
                    .disabled(model.sensitiveMode || !model.historyEnabled)
                Button(L("Verlauf jetzt löschen", "Clear history now")) { model.clearHistory() }
            }
            Section(L("Laufzeit", "Runtime")) {
                TextField(L("Maximale Aufnahmedauer (s)", "Max recording duration (s)"), text: $model.maxRecordingSeconds)
                Toggle(L("Server warm halten", "Keep server warm"), isOn: $model.prewarmEnabled)
                TextField(L("Warmhalte-Intervall (s)", "Keep-warm interval (s)"), text: $model.keepModelWarmSeconds)
            }
            Section {
                HStack {
                    Button(L("Anwenden", "Apply")) { model.applyPrivacyChanges() }
                    Button(L("Rückgängig", "Revert")) { model.revertEnvChanges() }
                    Spacer()
                    SettingsFeedback(model: model)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct SettingsFeedback: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        if let message = model.validationMessage ?? model.saveMessage {
            Text(message).font(.caption)
                .foregroundStyle(model.validationMessage == nil ? Color.secondary : Color.red)
        }
    }
}

/// One permission: name, why it's needed, a status dot, and a grant button
/// that triggers the system prompt and opens the relevant settings pane.
private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool?
    let openLabel: String
    let grantLabel: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Image(systemName: granted == true ? "checkmark.circle.fill"
                      : (granted == false ? "exclamationmark.circle.fill" : "questionmark.circle"))
                    .foregroundStyle(granted == true ? Color.green
                                     : (granted == false ? Color.orange : Color.secondary))
                Text(title)
                Spacer()
                Button(granted == true ? openLabel : grantLabel, action: action)
            }
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

private struct GeneralTab: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var dataFolders: DataFolderModel
    @ObservedObject private var loc = Localization.shared
    @State private var autostart = LoginItem.isEnabled

    var body: some View {
        let version = VersionInfo.load(installDir: model.installDir)
        Form {
            Section(L("Sprache", "Language")) {
                Picker(L("App-Sprache", "App language"), selection: Binding(
                    get: { Localization.shared.language },
                    set: { model.setAppLanguage($0) })) {
                    Text("Deutsch").tag(AppLanguage.de)
                    Text("English").tag(AppLanguage.en)
                }
                .pickerStyle(.segmented)
                Text(L("Schaltet Oberfläche, Whisper-Sprache und den aktiven Prompt um.",
                       "Switches the interface, Whisper language and the active prompt."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Start", "Startup")) {
                Toggle(L("Beim Login automatisch starten", "Launch automatically at login"), isOn: $autostart)
                    .onChange(of: autostart) { _, on in
                        if !LoginItem.setEnabled(on) { autostart = LoginItem.isEnabled }
                    }
            }
            Section(L("Berechtigungen", "Permissions")) {
                PermissionRow(
                    title: L("Bedienungshilfen", "Accessibility"),
                    detail: L("Nötig zum Einfügen des Texts ins aktive Feld.", "Required to paste text into the active field."),
                    granted: Permissions.accessibilityTrusted,
                    openLabel: L("Öffnen", "Open"), grantLabel: L("Erlauben…", "Grant…"),
                    action: { Permissions.promptAccessibility(); Permissions.openAccessibility() })
                PermissionRow(
                    title: L("Mikrofon", "Microphone"),
                    detail: L("Nötig für die Audioaufnahme.", "Required for audio recording."),
                    granted: Permissions.microphoneStatus == .authorized,
                    openLabel: L("Öffnen", "Open"), grantLabel: L("Erlauben…", "Grant…"),
                    action: { Permissions.requestMicrophone(); Permissions.openMicrophone() })
            }
            Section("Import/Export") {
                HStack {
                    Button(L("Exportieren", "Export")) { model.exportBundle() }
                    Button(L("Importieren", "Import")) { model.importBundle() }
                }
                SettingsFeedback(model: model)
            }
            DataFolderSection(model: dataFolders)
            Section(L("Version", "Version")) {
                Text("App: v\(version.appVersion) (Build \(version.appBuild))")
                Text("App-Commit: \(version.appCommit)")
                // The App Store build ships without the backend scripts and must not
                // point to another download or update channel (App Review 2.4.5).
                #if !APPSTORE
                Text(L("Scripts-Commit: ", "Scripts commit: ") + version.scriptCommit)
                Text(L("Installiert: ", "Installed: ") + version.installedAt)
                HStack {
                    Link(L("GitHub-Repository", "GitHub repository"),
                         destination: URL(string: "https://github.com/ProjectMakersDE/STTBar")!)
                    Link(L("Releases öffnen", "Open releases"),
                         destination: URL(string: "https://github.com/ProjectMakersDE/STTBar/releases")!)
                }
                .font(.caption)
                #endif
            }
            Section(L("Lizenzen", "Acknowledgements")) {
                DisclosureGroup(L("Open-Source-Lizenzen (MIT)", "Open-source licenses (MIT)")) {
                    AcknowledgementsView().frame(height: 220)
                }
            }
            Section {
                HStack(spacing: 4) {
                    Spacer()
                    Text("made with")
                    Image(systemName: "heart.fill").foregroundStyle(.red)
                    Text("by")
                    Link("ProjectMakers.de", destination: URL(string: "https://projectmakers.de")!)
                    Spacer()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
