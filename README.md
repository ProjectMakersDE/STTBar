<p align="center"><img src="docs/icon/sttbar-icon-256.png" width="128" alt="STTBar app icon"></p>

# STTBar

**Talk instead of type. Anywhere on your Mac.**

STTBar is a native macOS menu-bar app that turns your voice into clean,
ready-to-paste text. Press a global hotkey, speak, press again: your words are
transcribed with Whisper, optionally polished by an LLM, and pasted straight
into whatever app has focus. No browser tab, no account, no subscription.

## Why STTBar

Typing is the bottleneck. Whether you are prompting an AI assistant, answering
a customer, or drafting documentation, speaking is several times faster than
typing. STTBar removes every step between your thought and the text field: one
hotkey to start, one to stop, and the finished text appears at your cursor.

It was born from a very practical need: dictating long, structured prompts to
coding agents without touching the keyboard. That is why STTBar ships with two
kinds of cleanup prompts: a general one that turns speech into clean written
text for mails, chats and notes, and an agent one that turns rambling speech
into precise, direct instructions, in German or with English output.

Your audio stays under your control. Run everything on-device with Parakeet or WhisperKit,
point STTBar at your own self-hosted Whisper server, or use any
Whisper-compatible API. Fully offline operation is a first-class setup, not an
afterthought.

## How it works

1. **Press your hotkey.** A compact HUD with a live waveform appears and
   STTBar starts recording.
2. **Speak.** Say what you want to write: a prompt, an email, a commit
   message, a support reply.
3. **Press again.** Whisper transcribes, the optional LLM pass strips filler
   words and tightens the structure, and the result lands in the focused app.

## Screenshots

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/hud-recording-dark.png"><img src="docs/screenshots/hud-recording-light.png" width="342" alt="HUD while recording, with a live waveform and the recording time"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/hud-cleanup-dark.png"><img src="docs/screenshots/hud-cleanup-light.png" width="342" alt="HUD during the LLM cleanup, with the time spent in each phase"></picture>
</p>

<table>
  <tr>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/settings-transcription-dark.png"><img src="docs/screenshots/settings-transcription-light.png" width="400" alt="Settings: on-device transcription with WhisperKit and the recommended model for this Mac"></picture></td>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/settings-llm-cleanup-dark.png"><img src="docs/screenshots/settings-llm-cleanup-light.png" width="400" alt="Settings: optional LLM cleanup with LM Studio and raw fallback"></picture></td>
  </tr>
  <tr>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/settings-hotkeys-dark.png"><img src="docs/screenshots/settings-hotkeys-light.png" width="400" alt="Settings: three hotkeys for cleaned, raw and English output"></picture></td>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/settings-vocabulary-dark.png"><img src="docs/screenshots/settings-vocabulary-light.png" width="400" alt="Settings: vocabulary replacements for names and jargon"></picture></td>
  </tr>
</table>

## Features

- Three dictation modes on separate global hotkeys: cleanup with your active
  prompt, raw transcript, and a second prompt of your choice. The second prompt
  starts as `Agent (EN output)`: speak German, paste English. Write any target
  language or style into it. A dictation is never lost to the LLM: without one
  every mode inserts the transcript as is, and when the LLM does not answer
  STTBar inserts the transcript and reports the reason in its menu.
- Transcription your way: fully on-device with NVIDIA Parakeet (default, about
  one second for three minutes of speech on an M1 Max, 25 European languages)
  or a WhisperKit model, loaded and warmed at app launch so the first dictation
  does not wait. The very first load takes 1 to 5 minutes once (download and
  preparation for the Neural Engine); after that the model is ready in about a
  second on every app start. Or transcribe on your own server via the
  included Docker Compose file, or any Whisper-compatible endpoint, in your
  network or on the internet, with an optional API key.
- Optional LLM cleanup with a local model (LM Studio, Ollama) or a hosted one
  through any OpenAI-compatible API such as OpenRouter, with an optional API
  key. STTBar works without it. If the LLM is unreachable, the transcript is
  inserted as is; you can turn that off to require a successful cleanup.
- Four built-in prompts: `Diktat (DE)` and `Dictation (EN)` for everyday
  writing, `Agent (DE)` and `Agent (EN output)` for work requests to coding
  agents. A prompt editor with version history holds your own.
- Live HUD with waveform and phase timeline, so you always see whether STTBar
  is recording, transcribing, or cleaning up.
- Vocabulary replacements that get names, jargon, and product terms right
  every time.
- Transcript history with privacy controls, and a sensitive mode that keeps
  dictations out of history. The native pipeline keeps the last result in memory
  instead of a temporary transcript file.
  Temporary native audio is removed after success, errors and cancellation.
  Expired history is removed while the app runs and when it next starts.
- German/English interface switch that also aligns the Whisper language and
  the active prompt.
- Native Swift menu-bar app: fast, small, and quiet. No Electron.

## System Requirements

- macOS 14 Sonoma or later.
- A Mac with Apple silicon for the prebuilt release (it is built for arm64).
- To build from source: Xcode 16 or later (WhisperKit needs the macOS 15 SDK).
- Optional: a Whisper-compatible server instead of on-device transcription,
  and a local or hosted OpenAI-compatible endpoint for the LLM cleanup.

## Install

### Download the release (recommended)

1. Download `STTBar.app.zip` from the
   [latest release](https://github.com/ProjectMakersDE/STTBar/releases/latest).
   The app is signed with a Developer ID and notarized by Apple.
2. Optional: compare the checksum with `STTBar.app.zip.sha256` from the same
   release:

   ```bash
   shasum -a 256 STTBar.app.zip
   ```

3. Unzip the file and move `STTBar.app` to `/Applications`.
4. Open STTBar. Allow microphone access when asked, and enable STTBar under
   System Settings > Privacy & Security > Accessibility so it can paste the
   text into the focused app. Without Accessibility permission, copy the result
   from STTBar and paste it manually.

### Build from source

```bash
git clone https://github.com/ProjectMakersDE/STTBar.git
cd STTBar
bash install.sh
```

The installer builds `STTBar.app`, installs it to `/Applications` when
possible and registers a LaunchAgent that starts it at login. It needs Xcode 16
or later. `bash install.sh --uninstall` removes the app again and keeps your
settings.

## First start

A setup assistant opens on the first launch and takes a few minutes:

1. **Source.** On this Mac (default, offline) or a Whisper server of your own.
2. **Permissions.** Microphone is required, Accessibility is recommended.
3. **Model or server.** The one-time download of the local model, or the URL
   of your Whisper endpoint.
4. **LLM cleanup, optional.** Leave it off and STTBar inserts the transcript
   as is. Turn it on later whenever you like.
5. **Hotkeys and a test dictation.**

You can reopen it from the menu-bar icon with `Run setup again`.

## Configure

Open the menu-bar microphone icon and choose `Settings…` (`Einstellungen…`).
Use the `Language` / `Sprache` switch (menu bar or General tab) to run the whole
app in German or English.

What ships as the default:

| Setting | Default |
| --- | --- |
| Transcription | On this Mac with Parakeet Ultra, loaded at app start |
| Whisper server (if chosen) | `http://localhost:8082/v1/audio/transcriptions`, model `Systran/faster-whisper-large-v3-turbo` |
| Language | German (`de`); `auto` detects it |
| LLM cleanup | Off. When on: LM Studio at `http://localhost:1234/api/v1/chat` |
| LLM failure | The transcript is inserted as is |
| Active prompt | `Diktat (DE)`, or `Dictation (EN)` with the English interface |
| Second prompt | `Agent (EN output)` |
| Hotkeys | Cmd+Shift+Space active prompt, Ctrl+Shift+Space raw, Shift+Option+Space second prompt |
| History | Off |

Everything else in Settings: API keys for the Whisper server and the LLM
endpoint, your own prompts, vocabulary replacements, profiles and the HUD.

The app stores these values in its sandbox container:
`~/Library/Containers/de.projectmakers.sttbar/Data/Library/Application Support/STTBar/.env`.

API keys are the exception. STTBar keeps them in the macOS keychain, filed under
the server's host name, and sends a key only to that host. They never go into
`.env`, its backups, profiles or exports.

### Hosted cleanup with OpenRouter

1. Create an API key at [openrouter.ai](https://openrouter.ai/keys).
2. In Settings > Server, click `Use OpenRouter`. This sets the LLM URL to
   `https://openrouter.ai/api/v1/chat/completions` and the provider to
   OpenAI-compatible.
3. Paste the key into `API key`, enter an OpenRouter model ID and click
   `Apply`.

Any other OpenAI-compatible service works the same way: its
`/v1/chat/completions` URL, its model ID and, if it needs one, its key.

## Local Whisper Server (NVIDIA GPU only)

The included `docker-compose.yml` starts a Speaches/faster-whisper server from
the CUDA image and reserves one NVIDIA GPU. It needs a host with an NVIDIA GPU
and the NVIDIA Container Toolkit, so it does not run on a Mac. On a Mac, use the
on-device transcription instead.

```bash
docker compose up -d
```

To change the port or the model, copy `.env.example` to `.env` and edit
`STT_DOCKER_PORT` and `STT_MODEL`. Then set the Whisper
URL in STTBar to `http://your-whisper-host:8082/v1/audio/transcriptions`.

## Updates

Every `feat`, `fix` or `perf` commit on `master` publishes a GitHub Release with `STTBar.app.zip`
and its SHA256 file. To update, either download the
latest release and replace `STTBar.app`, or pull the repository and rerun the
installer:

```bash
git pull
bash install.sh
```

Your configuration in the app container is not touched by updates.

## Development

```bash
swift test --package-path macos-app
for t in tests/*.sh; do bash "$t"; done
bash macos-app/build-app.sh /tmp/sttbar-build-check
```

Releases use Conventional Commits and Semantic Release on `master`.

## Privacy

STTBar has no account, no analytics and no tracking. Audio and text stay on your Mac unless you
enter your own Whisper server or LLM endpoint. Details: [Privacy Policy](PRIVACY.md).

## Support

Questions and bug reports: [GitHub Issues](https://github.com/ProjectMakersDE/STTBar/issues).

## License

STTBar is free to use and its source code is public, under the
[PolyForm Shield License 1.0.0](LICENSE). You may use it at home and at work,
build it yourself, change it and share copies together with the license.
You may not sell STTBar or offer it, or a version built from it, as a product
that competes with STTBar, even for free.

This makes STTBar source-available rather than open source in the OSI sense.
