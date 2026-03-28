# TranscribeMe

TranscribeMe is a macOS menu bar app for recording short audio snippets and turning them into text you can paste directly into the active app.

It supports two transcription modes:

- Offline transcription with a bundled `whisper.cpp` helper and local Whisper models
- Remote transcription against an OpenAI-compatible `/transcribe` endpoint

The app is built with SwiftUI/AppKit, packaged as both a Swift package and an Xcode project, and targets macOS 14+.

## Features

- Menu bar-first UX with no normal Dock app window (`LSUIElement`)
- Global hotkey support using `Option + Space`
- Local offline transcription with a bundled `tiny` model
- Downloadable larger offline Whisper models
- Custom local model file selection
- Remote OpenAI-compatible transcription provider support
- Automatic insertion into the focused text field through Accessibility APIs
- Clipboard fallback when direct insertion is not possible
- Keychain-backed API key storage for remote providers

## How It Works

1. Press `Option + Space` to start recording
2. Press `Option + Space` again to stop
3. The app transcribes the recording using the selected provider
4. It tries to insert the transcript into the currently focused field
5. If direct insertion fails, it copies the transcript to the clipboard

The app auto-stops recordings after 120 seconds.

## Requirements

- macOS 14 or newer
- Xcode 15+ or a compatible Swift 5.9 toolchain
- Microphone permission
- Accessibility permission for direct text insertion
- Apple Developer account only if you want signed/notarized customer builds

## Project Layout

- `TranscribeMe/Sources/TranscribeMeApp.swift` - app entry point
- `TranscribeMe/Sources/Models` - observable app state and settings
- `TranscribeMe/Sources/Services` - audio, hotkeys, transcription, keychain, models
- `TranscribeMe/Sources/Views` - settings UI and menu bar integration
- `TranscribeMe/Resources` - bundled helper, model, plist, Metal assets
- `Tests/TranscribeMeTests` - unit tests
- `TranscribeMe.xcodeproj` - Xcode project for app builds
- `scripts/release-dmg.sh` - DMG packaging script
- `AGENTS.md` - repo instructions for coding agents

## Getting Started

### Build with SwiftPM

```bash
swift build
```

### Build with Xcode CLI

```bash
xcodebuild -project "TranscribeMe.xcodeproj" -scheme "TranscribeMe" -configuration Debug build
```

### Open in Xcode

```bash
open "TranscribeMe.xcodeproj"
```

## Running Tests

Run the full test suite:

```bash
swift test
```

List available tests:

```bash
swift test list
```

Run a single SwiftPM test:

```bash
swift test --filter WhisperCppProviderTests/testInferenceFailure
```

Run a fully qualified single test if needed:

```bash
swift test --filter TranscribeMeTests.WhisperCppProviderTests/testInferenceFailure
```

Run tests through Xcode:

```bash
xcodebuild test -project "TranscribeMe.xcodeproj" -scheme "TranscribeMe" -destination 'platform=macOS'
```

Run a single Xcode test:

```bash
xcodebuild test -project "TranscribeMe.xcodeproj" -scheme "TranscribeMe" -destination 'platform=macOS' -only-testing:TranscribeMeTests/WhisperCppProviderTests/testInferenceFailure
```

## Configuration

When the app first launches, open the settings window from the menu bar icon.

### Permissions

The app may request:

- Microphone access for recording audio
- Accessibility access for inserting text into other apps

If Accessibility is not granted, TranscribeMe falls back to copying the transcript to the clipboard.

### Provider Modes

#### Offline (`whisper.cpp`)

- The app ships with the `tiny` model bundled
- Additional models can be downloaded from the settings screen
- You can also point the app at a custom local model file
- If a selected model is missing or invalid, the app falls back to `tiny`

#### Remote (OpenAI-compatible)

Configure the following in settings:

- Base URL for your API server
- API key, which is stored in the macOS keychain
- Preset or custom model name
- Language

The remote provider expects a `POST` endpoint at:

```text
<base-url>/transcribe
```

with multipart form data including:

- `model`
- `language`
- `audio`

and the API key sent in the `x-api-key` header.

## Offline Assets

Bundled resources include:

- `TranscribeMe/Resources/whisper-cli`
- `TranscribeMe/Resources/ggml-tiny.bin`
- `TranscribeMe/Resources/ggml-metal.metal`

There is also a helper script for refreshing bundled assets:

```bash
./TranscribeMe/Resources/refresh_assets.sh
```

Use that script carefully; it downloads the model and rebuilds the helper executable.

## Release Builds

Build a Release app:

```bash
xcodebuild -project "TranscribeMe.xcodeproj" -scheme "TranscribeMe" -configuration Release build
```

Create a DMG:

```bash
./scripts/release-dmg.sh
```

Show release script options:

```bash
./scripts/release-dmg.sh --help
```

Important:

- Unsigned DMGs are fine for local testing
- Customer-facing macOS distribution usually requires Developer ID signing and notarization
- Without an Apple Developer account, Gatekeeper will likely warn users when opening the app

## Development Notes

- There is no configured linter in this repo
- There is no configured formatter in this repo
- Prefer minimal formatting changes that match surrounding code
- Logging uses `Logger` from `OSLog` / `os.log`
- Shared app state is mostly singleton-based, but many services are initializer-injectable for tests

## Known Caveats

- Current bundled binaries are arm64-oriented, so Intel Mac support may require additional work
- Some tests currently emit Swift concurrency warnings around `Sendable`
- The app depends on macOS permissions and focused UI behavior, so insertion can vary across apps

## Git Hygiene

- Build outputs belong in ignored folders like `build/` and `dist/`
- Generated DMGs should be attached to releases, not committed to git

## Contributing

If you are making code changes:

- Prefer small, targeted changes
- Add focused tests near the touched code when practical
- Validate with the smallest relevant build or test command first
- Check `AGENTS.md` for the repo-specific engineering workflow used by coding agents

## License

No license file is currently included in this repository. Add one before public distribution if needed.
