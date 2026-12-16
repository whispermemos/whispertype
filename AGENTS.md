# WhisperType Development Guidelines

## UserDefaults Keys

Always use `UserDefaultsKeys` instead of magic strings. All keys are defined in `WhisperType/Extensions/UserDefaults.swift`.

```swift
// ✅ Good
UserDefaults.standard.bool(forKey: UserDefaultsKeys.autoPasteText)

// ❌ Bad
UserDefaults.standard.bool(forKey: "autoPasteText")
```

When adding a new key, add it to the `UserDefaultsKeys` struct first.

## Transcription

All transcription runs locally on Apple silicon. `WhisperType/Helpers/LocalCohere.swift` shares one Cohere Transcribe 2 Nano model between verbatim command checks and clean dictation. `RecordingEngine` feeds the CPU Core ML Silero VAD and `VoiceCommands` handles opt-in hands-free activation and ending. Keep idle audio in bounded memory, separate from history and paste. With Hands-Free enabled and unpaused, shortcut recordings also accept “over” and “thanks” as endings. Preserve their opening words. Both recording methods share the same Return preference for automatic pastes.

## Build & Deploy

The app is distributed through GitHub only, not the App Store.

- **Ruby version**: managed by mise (see `.mise.toml`)
- **Install dependencies**: `mise install && bundle install`
- **Bump build number**: `bundle exec fastlane mac bump`
- **Bump patch version**: `bundle exec fastlane mac bump_patch`

## Installing a test build locally

When asked to "install locally", "deploy locally" or put a build in Applications to try it, run `scripts/install-local.sh`. It builds a Developer ID-signed app and replaces `/Applications/WhisperType.app`. Never install a plain `xcodebuild build` or Debug build there: those are signed with "Apple Development", macOS then drops the Accessibility permission, and auto-paste silently stops working. Don't run a Debug build next to the installed app either.
