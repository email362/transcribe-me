# AGENTS.md

This file gives coding agents the repo-specific workflow and style guidance for `transcribe-me`.

## Project Overview

- Platform: macOS app written in Swift using SwiftUI/AppKit.
- Packaging: Swift Package plus Xcode project at `TranscribeMe.xcodeproj`.
- Minimum OS: macOS 14 (`Package.swift`).
- App type: menu bar utility with `LSUIElement` enabled.
- Main entry point: `TranscribeMe/Sources/TranscribeMeApp.swift`.
- Primary modules live under `TranscribeMe/Sources/Models`, `TranscribeMe/Sources/Services`, and `TranscribeMe/Sources/Views`.
- Tests live under `Tests/TranscribeMeTests`.

## Instruction Sources

- No repo-local Cursor rules were found in `.cursor/rules/`.
- No `.cursorrules` file was found.
- No Copilot instructions file was found at `.github/copilot-instructions.md`.
- Follow this file plus the existing codebase conventions.

## Common Commands

Run commands from the repository root: `/Users/chyer/Projects/transcribe-me`.

### Build

- Swift package debug build:
  - `swift build`
- Swift package release build:
  - `swift build -c release`
- Xcode Release app build:
  - `xcodebuild -project "TranscribeMe.xcodeproj" -scheme "TranscribeMe" -configuration Release build`
- Xcode Debug app build:
  - `xcodebuild -project "TranscribeMe.xcodeproj" -scheme "TranscribeMe" -configuration Debug build`

### Test

- Run all package tests:
  - `swift test`
- List tests:
  - `swift test list`
- Run one test target member with SwiftPM:
  - `swift test --filter WhisperCppProviderTests/testInferenceFailure`
- Run one fully qualified test with SwiftPM if needed:
  - `swift test --filter TranscribeMeTests.WhisperCppProviderTests/testInferenceFailure`
- Run all tests through Xcode:
  - `xcodebuild test -project "TranscribeMe.xcodeproj" -scheme "TranscribeMe" -destination 'platform=macOS'`
- Run a single Xcode test:
  - `xcodebuild test -project "TranscribeMe.xcodeproj" -scheme "TranscribeMe" -destination 'platform=macOS' -only-testing:TranscribeMeTests/WhisperCppProviderTests/testInferenceFailure`

### Packaging / Release

- Build an unsigned DMG:
  - `./scripts/release-dmg.sh`
- Show release script options:
  - `./scripts/release-dmg.sh --help`

### Lint / Format

- There is no configured linter in this repo.
- There is no configured formatter in this repo.
- Do not assume `swiftlint` or `swiftformat` is installed.
- If you reformat code, keep changes minimal and consistent with nearby files.
- Prefer compiling/tests as the main validation step.

## Files and Directories to Know

- `Package.swift`: SwiftPM targets and resources.
- `TranscribeMe.xcodeproj`: Xcode project for app builds and release packaging.
- `TranscribeMe/Resources/Info.plist`: bundle id and version info.
- `TranscribeMe/Resources/whisper-cli`: bundled helper executable.
- `TranscribeMe/Resources/ggml-tiny.bin`: bundled model.
- `TranscribeMe/Resources/refresh_assets.sh`: helper script for bundled whisper assets.
- `scripts/release-dmg.sh`: DMG packaging script.

## Architecture Notes

- Shared app state uses singleton-style managers such as `AppState.shared`, `SettingsManager.shared`, and `TranscriptionCoordinator.shared`.
- Services are still dependency-injectable through initializers for tests; preserve that pattern when extending behavior.
- Async work is common in audio capture, transcription, downloads, and process execution.
- Settings are stored in `UserDefaults`; secrets live in the keychain.
- Logging is done with `Logger` from `OSLog` / `os.log`.

## Code Style

### Imports

- Keep imports explicit and minimal.
- Follow the local file style: standard library frameworks first, Apple UI/system frameworks after.
- Do not add unused imports.
- `XCTest` comes first in test files, followed by `@testable import TranscribeMe`.

### Formatting

- Use 4-space indentation.
- Match the surrounding brace style and line wrapping.
- Keep blank lines between logical sections, not between every statement.
- Prefer trailing commas only where the file already uses them.
- Keep comments sparse; preserve useful existing comments and avoid narration.

### Types and Declarations

- Prefer concrete types unless abstraction improves testability or API clarity.
- Use protocols for injectable dependencies, as seen with `TranscriptionProvider`, `ProcessRunner`, `URLSessionProtocol`, and `KeychainProtocol`.
- Use `final` for new classes that are not intended for inheritance.
- Existing production classes are often non-`final`; do not churn files just to add `final` everywhere.
- Prefer `struct` for simple value types and decoded payloads.
- Use `enum` for finite state and error modeling.

### Naming

- Types: UpperCamelCase.
- Functions, properties, variables, enum cases: lowerCamelCase.
- Test methods: start with `test` and describe the behavior under test.
- Favor descriptive names over abbreviations unless the domain term is standard.
- Match established names like `offlineSelectedModelID`, `helperURLOverride`, and `performAuthoritativeOfflineFallback`.

### State Management

- Keep UI-facing mutable state in `@Published` properties on observable objects.
- Maintain main-thread correctness for UI state transitions.
- Existing code sometimes uses `DispatchQueue.main.async` and sometimes `@MainActor`; follow the local pattern in the file you edit.
- Be careful when changing singleton-backed state because tests may share globals.

### Error Handling

- Prefer typed errors for domain failures, following `TranscriptionError`.
- Throw errors up to the coordinator/service boundary instead of swallowing them.
- Convert low-level failures into user-meaningful messages when updating `AppState`.
- Log operational failures with `Logger`, but do not log secrets such as API keys.
- Use `guard` for early exits on invalid prerequisites.
- Use `defer` for cleanup of temp files and security-scoped resources.

### Async / Concurrency

- Preserve async APIs where they already exist.
- Prefer `async throws` over callback-based code for new service boundaries.
- When bridging callback APIs, use checked continuations as in `DefaultProcessRunner` and `AudioRecorder`.
- Watch for Swift concurrency warnings in tests and subclasses; this repo already has some `Sendable` warnings.
- Avoid introducing detached tasks unless there is a clear need.

### Testing Conventions

- Prefer lightweight mocks/fakes over hitting the network, keychain, or real helper binaries.
- Use initializer injection for test doubles instead of mutating global singletons when practical.
- Clean up temporary files with `defer`.
- Assert both behavior and important wiring, such as request headers or selected providers.
- Add focused tests near the affected module rather than broad integration tests by default.

### Resource and Packaging Rules

- Do not rename or relocate bundled resources without updating both SwiftPM resources and the Xcode project if required.
- Be careful with `Info.plist` keys because they affect runtime permissions and packaging.
- The release DMG and other build outputs belong in ignored output folders like `build/` and `dist/`.

## Agent Working Agreement

- Make the smallest change that solves the task.
- Respect uncommitted user changes; do not revert unrelated work.
- Validate with the smallest relevant command first, then broader validation if needed.
- If adding tests, prefer a single targeted test run before running the full suite.
- If no lint tool exists, do not invent one; rely on build and tests.
- Mention any warnings you notice during validation, especially concurrency warnings and signing/notarization caveats.
