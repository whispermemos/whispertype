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

The user picks a backend in `WhisperType/Helpers/TranscriptionBackend.swift`. Cloud backends (Groq, OpenRouter) get audio blocks directly from `WhisperType/Helpers/Uploading.swift`, using the user's own API key stored in the Keychain (`WhisperType/Helpers/Keychain.swift`). The local backend runs Cohere Transcribe 2 Nano on the Mac with mlx-audio-swift (`WhisperType/Helpers/LocalCohere.swift`). The app has no backend of its own.

## Build & Deploy

The app is distributed through GitHub only, not the App Store.

- **Ruby version**: managed by mise (see `.mise.toml`)
- **Install dependencies**: `mise install && bundle install`
- **Bump build number**: `bundle exec fastlane mac bump`
- **Bump patch version**: `bundle exec fastlane mac bump_patch`

## Installing a test build locally

When asked to "install locally", "deploy locally" or put a build in Applications to try it, run `scripts/install-local.sh`. It builds a Developer ID-signed app and replaces `/Applications/WhisperType.app`. Never install a plain `xcodebuild build` or Debug build there: those are signed with "Apple Development", macOS then drops the Accessibility permission, and auto-paste silently stops working. Don't run a Debug build next to the installed app either.
