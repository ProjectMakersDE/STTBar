import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cancellables = Set<AnyCancellable>()
    private var menu: MenuBarController!
    private var hotkeys: HotkeyManager!
    private var runner: SttRunner!
    private var hud: HudOverlay!
    private var settingsWindow: SettingsWindow?
    private var onboardingWindow: OnboardingWindow?
    private var promptWindow: PromptEditorWindow?
    private var statusWindow: StatusWindow?
    private var healthModel: HealthCenterModel?
    private var model: SettingsModel!
    private var warmer: ServerWarmer?
    private var watchdogTimer: Timer?
    private let history = TranscriptHistoryStore()
    private var lastTranscript: String?
    private var lastTranscriptSensitive = false
    let installDir = InstallPaths.resolve()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single-instance guard: if another STTBar is already running (e.g. a
        // relaunch race during an in-app update), yield to it.
        let me = NSRunningApplication.current
        let dupes = NSRunningApplication.runningApplications(withBundleIdentifier: me.bundleIdentifier ?? "de.projectmakers.sttbar")
            .filter { $0.processIdentifier != me.processIdentifier }
        if !dupes.isEmpty {
            NSApp.terminate(nil)
            return
        }
        RuntimePaths.ensureDirectory()
        TempFileCleanup.removeOrphanedRecordings(runtime: RuntimePaths.directory,
            includeLegacy: ProcessInfo.processInfo.environment["STT_RUNTIME_DIR"] == nil)
        try? FileManager.default.createDirectory(at: installDir, withIntermediateDirectories: true)
        // Model first: the native backend snapshots its settings at start().
        model = SettingsModel(installDir: installDir, deferApiKeys: true)
        history.purgeExpired()
        let settingsModel = model!
        let backend = NativeBackend(config: { TranscriptionConfig.from(settingsModel) })
        runner = SttRunner(backend: backend)
        hud = HudOverlay(runner: runner)
        menu = MenuBarController()
        hotkeys = HotkeyManager()
        warmer = ServerWarmer(model: model)
        warmer?.reload()
        healthModel = HealthCenterModel(settings: model, runner: runner)
        model.onHotkeysChanged = { [weak self] in
            self?.hotkeys.reload()
            self?.warmer?.reload()
        }
        model.onClearHistory = { [weak self] in
            self?.history.clear()
            self?.lastTranscript = nil
            self?.lastTranscriptSensitive = false
            self?.menu.setLastTranscriptAvailable(false)
        }
        model.onPrivacySettingsChanged = { [weak self] in self?.history.purgeExpired() }
        model.onEnvApplied = { [weak self] in self?.preloadLocalModel() }
        LocalModelStatus.shared.$state
            .sink { [weak self] state in self?.menu.setLocalModelStatus(state) }
            .store(in: &cancellables)
        preloadLocalModel()
        model.loadApiKeysInBackground()

        runner.onState = { [weak self] state in
            self?.menu.setState(state)
            self?.hud.update(state)
            self?.onboardingWindow?.flow.liveState = state
            self?.settingsWindow?.setRunActive(self?.runner.isRunActive == true)
        }
        runner.onProblem = { [weak self] problem in
            guard let self else { return }
            self.menu.setLastProblem(problem)
            // Self-heal: a hard failure on an unusable config means the user is
            // stuck (e.g. today's "Rot") — bring the setup wizard back.
            if problem.severity == "error", OnboardingReadiness.needsOnboarding(model: self.model) {
                self.showOnboarding()
            }
        }
        runner.onTranscript = { [weak self] text, mode, paste in
            guard let self else { return }
            self.lastTranscript = text
            self.lastTranscriptSensitive = self.runner.currentRunSensitive || AppSettings.shared.sensitiveMode
            self.onboardingWindow?.flow.lastTestTranscript = text
            self.menu.setLastTranscriptAvailable(true)
            if !self.lastTranscriptSensitive { self.history.add(text: text, mode: mode) }
            self.updateLastRunSummary()
            switch paste {
            case .pasted: AppLogger.log("native_paste ok chars=\(text.count)")
            case .clipboardOnly(let reason): AppLogger.log("native_paste clipboard_only reason=\(reason)")
            }
        }
        let trigger: (SttMode, Date?) -> Void = { [weak self] mode, eventTime in self?.runner.trigger(mode: mode, eventTime: eventTime) }
        menu.onTrigger = trigger
        menu.onCancelRecording = { [weak self] in self?.runner.cancelRecording() }
        menu.onOpenStatus = { [weak self] in self?.showStatus() }
        menu.onOpenSettings = { [weak self] in self?.showSettings() }
        menu.onOpenOnboarding = { [weak self] in self?.showOnboarding(force: true) }
        menu.onEditPrompt = { [weak self] in self?.showPromptEditor() }
        menu.onShowLastError = { [weak self] in self?.showLastError() }
        menu.onCopyLastTranscript = { [weak self] in self?.copyLastTranscript() }
        menu.onReinsertLastTranscript = { [weak self] in self?.reinsertLastTranscript() }
        menu.onOpenDataFolder = { $0.reveal() }
        menu.onSetLanguage = { [weak self] lang in self?.model.setAppLanguage(lang) }
        Localization.shared.$language
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.menu.rebuild() }
            .store(in: &cancellables)
        hotkeys.onTrigger = trigger
        hotkeys.onStatusesChanged = { [weak self] statuses in self?.model.syncHotkeyStatuses(statuses) }
        hotkeys.install()
        Permissions.requestMicrophone()
        menu.setLastProblem(StatusStore.latestProblem())
        startWatchdog()
        AppLogger.log("app_started installDir=\(installDir.path)")
        // First run (no completion flag) or an unusable config opens the wizard.
        if OnboardingReadiness.needsOnboarding(model: model) { showOnboarding(force: true) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        watchdogTimer?.invalidate()
        if runner?.isRunActive == true { runner?.cancelRecording() }
    }

    /// Loads and warms the local model in the background at launch and after a
    /// settings save, so the first dictation does not wait for it.
    private func preloadLocalModel() {
        guard model.transcriptionSource == TranscriptionSource.local.rawValue, model.localPreload else { return }
        let name = model.localModel
        Task { try? await LocalTranscriber.shared.prepare(model: name) }
    }

    private func showOnboarding(force: Bool = false) {
        if onboardingWindow == nil {
            let w = OnboardingWindow(model: model)
            w.onStartRawTest = { [weak self] in self?.runner.trigger(mode: .raw, eventTime: nil) }
            w.onCompleted = { [weak self] in self?.menu.rebuild() }
            onboardingWindow = w
            // Steer a fresh, unconfigured user to local without clobbering a real
            // remote config. Only on first creation, so it never yanks an
            // in-progress selection.
            if !OnboardingReadiness.isCompleted {
                model.transcriptionSource = OnboardingReadiness.preferredInitialSource(model: model)
            }
        }
        onboardingWindow?.show(reset: force)
    }

    private func showSettings() {
        if settingsWindow == nil {
            // Cleanup must stay locked during whisper/llm too: the backend is
            // still reading the current WAV in those phases. Gate on isRunActive,
            // not `state == .idle` — `.error` is sticky (e.g. a clipboard-only
            // paste fallback) and would lock the button for the rest of the
            // session. With `self` nil this reads `nil == false`, i.e. `false`,
            // so the gate fails closed.
            settingsWindow = SettingsWindow(model: model,
                                            isIdle: { [weak self] in self?.runner.isRunActive == false })
        }
        settingsWindow?.show()
    }

    private func showPromptEditor() {
        if promptWindow == nil { promptWindow = PromptEditorWindow(model: model, promptId: nil) }
        promptWindow?.show()
    }

    private func showStatus() {
        if let healthModel, statusWindow == nil { statusWindow = StatusWindow(model: healthModel) }
        statusWindow?.show()
    }

    private func showLastError() {
        guard let problem = StatusStore.latestProblem() else { return }
        let alert = NSAlert()
        alert.messageText = problem.message
        alert.informativeText = [problem.event, problem.code ?? "", problem.detail ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        alert.alertStyle = problem.severity == "error" ? .critical : .warning
        alert.runModal()
    }

    private func copyLastTranscript() {
        guard let lastTranscript else { return }
        NativePaste.copyToClipboard(lastTranscript, sensitive: lastTranscriptSensitive || AppSettings.shared.sensitiveMode)
    }

    private func reinsertLastTranscript() {
        guard let lastTranscript else { return }
        NativePaste.copyAndPaste(lastTranscript, sensitive: lastTranscriptSensitive || AppSettings.shared.sensitiveMode,
                                shouldContinue: { true }) { [weak self] result in
            guard case .clipboardOnly(let reason) = result else { return }
            StatusStore.writeAppStatus(event: "last_transcript_clipboard_only", phase: "done", severity: "warning", code: "paste_permission_missing", message: L("Letztes Transkript liegt in der Zwischenablage.", "The last transcript is on the clipboard."), detail: reason)
            self?.menu.setLastProblem(StatusStore.latestProblem())
        }
    }

    private func startWatchdog() {
        watchdogTimer?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.history.purgeExpired()
            let report = self.runner.watchdog(maxDuration: TimeInterval(AppSettings.shared.maxRecordingSeconds))
            if report.isRecording && self.runner.state == .idle {
                self.menu.setState(.recording)
                self.hud.update(.recording)
            }
            if report.exceededLimit {
                // Stop and transcribe: hitting the limit must not throw away
                // everything the user just said.
                self.runner.stopAndTranscribe()
                StatusStore.writeAppStatus(event: "recording_max_duration_stopped", phase: "whisper", severity: "warning", code: "recording_max_duration", message: L("Maximale Aufnahmedauer erreicht - Aufnahme wird transkribiert.", "Max recording duration reached - transcribing what was captured."))
            }
            if report.stalePidRemoved || report.exceededLimit {
                self.menu.setLastProblem(StatusStore.latestProblem())
            }
            // Only when a window shows the result: the refresh reads the event
            // journal and blocks on an XPC round-trip, which starved the 60 fps
            // HUD redraw and menu tracking on every tick.
            self.healthModel?.refreshIfObserved()
        }
        // .common keeps the watchdog ticking while a menu or modal is open.
        RunLoop.main.add(timer, forMode: .common)
        watchdogTimer = timer
    }

    private func updateLastRunSummary() {
        guard let metric = StatusStore.readMetrics(limit: 1).first else { return }
        func seconds(_ ms: Int) -> String { String(format: "%.1f s", Double(ms) / 1000) }
        var summary = L("Letzter Lauf: ", "Last run: ") + seconds(metric.whisperMs ?? 0) + " " + L("Transkription", "transcription")
        // Absent when the run had no LLM pass (raw mode, LLM off).
        if let llm = metric.postprocessMs { summary += ", " + seconds(llm) + " LLM" }
        menu.setLastRunSummary(summary)
    }
}

/// Resolves the directory holding the app's config (.env, prompts, profiles,
/// replacements). Under the App Sandbox this is the container's Application
/// Support; `STT_INSTALL_DIR` overrides it for tests/dev.
enum InstallPaths {
    static func resolve() -> URL {
        resolve(override: ProcessInfo.processInfo.environment["STT_INSTALL_DIR"],
                container: containerDirectory())
    }

    /// The sandbox container's Application Support — the only location a
    /// sandboxed build can rely on.
    static func containerDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("STTBar", isDirectory: true)
    }

    /// An override pointing outside the container is unreadable under the App
    /// Sandbox, and `EnvStore` turns an unreadable `.env` into an empty one —
    /// so the app would come up on default settings (a localhost whisper URL)
    /// without a word of complaint. Only honor an override we can actually
    /// read; that keeps `STT_INSTALL_DIR` working for unsandboxed dev runs.
    static func resolve(override raw: String?,
                        container: URL,
                        isUsable: (URL) -> Bool = Self.isUsable) -> URL {
        guard let raw, !raw.isEmpty else { return container }
        let override = URL(fileURLWithPath: raw)
        guard isUsable(override) else {
            AppLogger.log("install_dir_override_unreadable path=\(override.path) falling_back_to_container")
            return container
        }
        return override
    }

    static func isUsable(_ url: URL) -> Bool {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return FileManager.default.isReadableFile(atPath: url.path)
    }
}
