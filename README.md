# WhisperType

Local dictation for macOS. Use a keyboard shortcut or say **“Okay, so move the meeting to Friday, thanks.”** WhisperType pastes **“Move the meeting to Friday.”** into the focused text field.

WhisperType runs Cohere Transcribe 2 Nano on Apple silicon. The first launch needs an internet connection to download the 365 MB model. After that, dictation works offline. No API key is required.

### [Download WhisperType for Apple silicon (DMG)](https://github.com/whispermemos/whispertype/releases/latest/download/WhisperType.dmg)

Already installed? Choose **Check for Updates** in WhisperType. On Intel Macs, use [WhisperType 1.0.13 (DMG)](https://github.com/whispermemos/whispertype/releases/download/v1.0.13/WhisperType.dmg).

## Setup

Requires an Apple silicon Mac running macOS 14.6 or later. Open the disk image, drag WhisperType into Applications, open it and choose a global shortcut. Allow microphone access and, for automatic paste, Accessibility access. Wait for the model download to finish.

Press the shortcut to start recording and press it again to finish. Escape cancels. Return starts a new paragraph when manual paragraphs are enabled. Settings also lets you choose a microphone priority order, language, volume reduction and clipboard behavior.

## Hands-free dictation

Listening is off by default. In **Settings → Hands-Free**, try **Preview** first. After a successful voice dictation, the text appears for 30 seconds. Only the Copy button changes your clipboard. Preview never adds text to History.

Choose **Paste** to paste with ⌘V wherever the cursor is when transcription finishes, just like shortcut dictation. If automatic paste is disabled in General, choose **Copy** to put the result on your clipboard.

**Press Return after pasting** applies to both shortcut and hands-free dictation. You can change it on the main screen or in **Settings → Hands-Free**. It's off by default. Enabling it can send a message or run a command after an automatic paste.

| What to do | What to say |
| --- | --- |
| Start | After half a second of quiet, say “Okay, so” and keep talking. The usual waveform appears. |
| Finish | Say “over” or “thanks” and leave half a second of quiet. This works even if you started with the shortcut. The final word is removed. |
| Cancel | Press Escape. If you started by voice, you can also say “cancel dictation” on its own between pauses. |

Voice commands are in English. Any speaker, including voices from media or calls, can activate them. The wake phrase requires both words. Saying “Okay” alone leaves the listener idle. Pausing after a phrase like “talk it over” ends dictation and removes “over”. To dictate ending words literally, pause or turn off Hands-Free and use the shortcut.

While listening, the microphone stays on. Pause or turn off listening from the menu bar to release the microphone and discard an active voice dictation. Locking the screen or sleeping also stops capture. An empty wake closes after about five seconds. Thirty seconds of quiet during voice dictation produces a temporary preview without pasting.

## Privacy and upgrades

New audio is processed in memory on your Mac. WhisperType keeps only a few seconds of idle audio and never sends it to a transcription service. Completed shortcut and Paste/Copy dictations appear in local History. The most recent failed recording can be retried from History before you quit.

If you previously used Groq, WhisperType switches to the local model automatically. Existing Keychain entries are untouched. Older saved recordings can still be retried locally. Nano supports fewer languages than Whisper and doesn't use spelling hints. Previously saved spellings can be copied from Settings → Model.

## Building from source

Open `WhisperType.xcodeproj` in Xcode. Swift packages resolve automatically. Build the Debug scheme for development. Quit the installed app before launching a development build. For a local installation use `scripts/install-local.sh` to preserve the app’s Accessibility identity.

### Releases

Releases use [Sparkle 2](https://sparkle-project.org/) for updates. The app reads a signed feed from [GitHub Pages](https://whispermemos.github.io/whispertype/appcast.xml) (the `gh-pages` branch) and downloads DMGs from GitHub Releases. Debug builds never start the updater. Quitting or restarting for an update waits until recording and transcription finish.

The release Mac needs `create-dmg` (`brew install create-dmg`), a Developer ID certificate, the notarization credentials described in `scripts/build-dmg.sh`, an authenticated `gh` CLI, and the Sparkle private key in the login Keychain under the `whispertype` account. Its public key is `SUPublicEDKey` in `WhisperType/Info.plist`. To move the key to another Mac, use Sparkle's `generate_keys --account whispertype -x <file>` to export and `-f <file>` to import, and keep the exported file out of the repository. Sparkle's tools are in `build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/` after the first build.

```sh
bundle exec fastlane mac bump_patch       # bump the version, commit and push
bundle exec fastlane mac prepare_release  # optional: build the DMG and feed locally
bundle exec fastlane mac release          # build, create the GitHub release, push the feed
```

`release` must run from a clean `main` that matches `origin/main`, and refuses a version that's already released. Sparkle keeps up to three versions for each set of system and hardware requirements.

### Version bumps

Fastlane lanes for bumping versions are available after `mise install && bundle install`:

```sh
bundle exec fastlane mac bump         # build number
bundle exec fastlane mac bump_patch   # patch version and build number
```

## How it works

The app resamples microphone audio to 16 kHz mono. The bundled [Silero VAD v6.2.1 Core ML model](https://huggingface.co/aufklarer/Silero-VAD-v6.2.1-CoreML) runs on the CPU every 32 ms. A single [Cohere Transcribe 2 Nano checkpoint](https://huggingface.co/nativ-community/cohere-transcribe-2.0-nano-4bit) runs on the GPU with [mlx-audio-swift](https://github.com/Blaizzy/mlx-audio-swift).

A short verbatim check reads the first two words after a pause. If the second word might be cut off, the listener checks once more with a longer clip. The listener buffers the opening while recognition runs. During dictation, a pause of 192 ms starts an ending check. A match starts clean transcription while the listener waits for 512 ms of total quiet. Resuming speech cancels the pending finish. Long recordings are transcribed in blocks at natural pauses, with overlap only for forced splits. The app waits for all results and removes the confirmed commands at the edges.

## License

[MIT](LICENSE)
