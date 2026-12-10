# STTBar Developer Notes

STTBar is a native macOS menu-bar app for speech-to-text dictation. It records
audio locally, transcribes on-device with Parakeet (FluidAudio) or WhisperKit or through a Whisper-compatible endpoint, can run
an optional LLM cleanup pass, and pastes the final text into the focused app.

## Main Paths

- `macos-app/`: SwiftPM app target `STTBar`.
- `install.sh`: builds and installs `STTBar.app` from the checkout and
  registers the LaunchAgent. It never touches the app's container. The shell
  tools of the first releases (`stt-*.sh`, `stt.zsh`, the Linux installer) were
  removed in December 2026; `~/.local/share/stt` on a user's Mac is a leftover
  of them that only `install.sh --uninstall` deletes.
- `docker-compose.yml` and `.env.example`: the optional Whisper server for a
  host with an NVIDIA GPU.
- `macos-app/Tests/STTBarTests/`: native tests. Inject isolated settings,
  Keychain collaborators and runtime paths; never mutate user defaults, access
  actual microphone data, or paste into the focused app from tests.
- `tests/`: tests of the build scripts.

## Local Development

```bash
swift test --package-path macos-app
for t in tests/*.sh; do bash "$t"; done
bash macos-app/build-app.sh /tmp/sttbar-build-check
```

For a review on a real user account, build tests first and run the produced
XCTest bundle directly with `STT_RUNTIME_DIR` / `STT_INSTALL_DIR` pointing to
temporary directories. Add a `sandbox-exec` profile that denies network,
Keychain access and writes to the user's Library. `swift test` inside this
additional sandbox attempts a nested SwiftPM compiler sandbox and can fail
before tests run. Do not install the app as part of an automated test run.

Install the current checkout locally:

```bash
bash install.sh
```

## Local models

`LocalModels` maps a model name to its engine: `parakeet-ultra` (default) and
`parakeet-v3` run through FluidAudio, every other name is a WhisperKit model.
`LocalTranscriber.shared` keeps one model in memory. It loads, downloads and
warms the model at launch and after a settings save when `STT_LOCAL_PRELOAD`
is on (default). The first CoreML inference compiles for the Neural Engine,
which took 90 to 110 s for Parakeet on an M1 Max; afterwards three minutes of
speech transcribe in about one second. `LocalModelStatus` drives the menu-bar
hourglass and the status line in settings and onboarding.

## Prompts

Prompt presets are seeded by `DefaultPrompt.swift`. The active prompt is stored
in `prompts.json` and mirrored to `active-prompt.txt`; `.env` points
`STT_POSTPROCESS_PROMPT_FILE` at that mirror so the next dictation run uses the
selected prompt without restarting the app.

## Privacy and recordings

Each native run owns `runtime/recording-<UUID>.wav`. The backend deletes it on
every terminal path; startup removes orphaned native recording files. The HUD
reads the active backend URL. The sensitive flag is captured at recording start
and remains effective for that result even if disabled during the run.
`TranscriptHistoryStore` purges on load, privacy changes and the app watchdog;
it writes only when entries actually change.

## App Store

The German and English product-page copy lives in `AppStore/metadata/`. Update `CFBundleLocalizations` in the bundle plist if the set of supported interface languages changes.

`macos-app/build-appstore.sh` compiles with `APPSTORE`, embeds the supplied
provisioning profile and signs the app and installer. `STT_BUILD_NUMBER` changes
only the generated artifact's build number. Use `STT_APPSTORE_MARKETING_VERSION`
when the Mac App Store needs its own update version. It changes the generated
bundle and the embedded build record. Semantic-release owns source versions and
the changelog. Distribution availability
and review notes must be checked in App Store Connect independently of the build.

Current built-ins, as two pairs (`DefaultPrompt.counterpartTitle`):

- `Diktat (DE)` / `Dictation (EN)`: general cleanup for mails, chats and
  notes. `Diktat (DE)` is the active prompt of a fresh install.
- `Agent (DE)` / `Agent (EN output)`: direct work requests for coding agents.

The app-language switch moves an active built-in to its counterpart and
leaves a prompt of the user's own active. A changed built-in replaces its
predecessor only in stores where the predecessor is unedited
(`PromptSeed.unmodifiedLegacy`, title plus SHA-256 of the shipped body); an
edited copy stays and the new prompt is added next to it. When you change a
built-in body, add the fingerprint of the body it replaces.

## LLM pass never costs a dictation

`NativeBackend` delivers the transcript whenever the LLM pass is missing.
Without an enabled LLM both LLM modes insert the transcript silently. A
failing LLM call is replaced by the transcript and reported as the warning
event `llm_failed`, which the menu shows as the last problem. Only
`STT_AUTO_RAW_FALLBACK=0` turns a failing LLM call into an error.

## Two LLM hotkeys, two prompts

`SttMode.full` sends the active prompt, `SttMode.second` the second prompt
(`PromptStore.secondId`, default `Agent (EN output)`). The app appends
nothing to a prompt: a translation is whatever the prompt asks for.
`SttMode.second` keeps the raw value `english` from the time it only
translated, because hotkey preferences and history entries store it.

## Releases

Use Conventional Commits. Semantic Release runs on pushes to `master`, computes
the next semantic version, updates `Info.plist`, builds `STTBar.app.zip`, and
publishes the archive as a GitHub Release asset.

Examples:

```bash
git commit -m "feat(prompts): add english agent prompt"
git commit -m "fix(hud): soften waveform release"
git commit -m "docs: refresh public readme"
```

Native CI is manual on develop. Release tests/builds and explicitly requested
native CI run only on the registered `daniel-macbook-native` ARM64 macOS runner
on Daniel's current MacBook. Public pull requests never execute automatically
on that Mac. Start its runner locally for an approved build and stop it after
the job. There is no GitHub-hosted or Proxmox fallback.
