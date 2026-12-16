# Contributing

Issues and pull requests are welcome. For anything larger than a small fix, open an issue
first so we can agree on the approach.

## Setup

Requirements: macOS with Xcode 26 or later (iOS 26 SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate
open Soundkeep.xcodeproj
```

`Soundkeep.xcodeproj` is generated from `project.yml` and is not committed: change targets,
settings and packages in `project.yml`, then run `xcodegen generate` again.

To run on a device, set your own team in Xcode (Signing & Capabilities) or change
`DEVELOPMENT_TEAM` in `project.yml` locally. The app and the share extension share the app group
`group.app.soundkeep`; with your own team, rename it for both targets in `project.yml` and in
`Shared/AppSettings.swift`.

## Tests

Conversion, tagging, library queries and the play queue live in the `SoundCore` package and run
on the Mac without a simulator:

```bash
swift test --package-path Packages/SoundCore
```

The same tests run from the app scheme on any recent iPhone simulator:

```bash
xcodebuild test -project Soundkeep.xcodeproj -scheme Soundkeep \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

## Launch arguments

Settings are `@AppStorage` keys, so any of them can be set for a run from the scheme's
Run › Arguments or `xcrun simctl launch`. Skip onboarding and force English:

```bash
xcrun simctl launch --terminate-running-process booted app.soundkeep \
  -hasOnboarded YES -AppleLanguages "(en)"
```

A value passed this way overrides the stored setting for that run, so the setting's own control
looks stuck until you launch without it.

## Code

Read [ARCHITECTURE.md](ARCHITECTURE.md) first. In short:

- No external packages. LAME is vendored as source in `Packages/SoundCore/Sources/CLAME`.
- Logic that can be tested without UI goes into `SoundCore`, which has no UIKit or SwiftUI.
- Every user-facing string goes into `Shared/Localizable.xcstrings` with all 14 translations.
  Machine translation is fine as a start; say so in the PR so a native speaker can check it.

## Principles

Keep the app's promises in every change:

- **On device.** No server, no account, no analytics. Nothing leaves the phone.
- **Free, no catch.** No ads, no paywall, no length limits.
- **No downloading from links.** Soundkeep converts files the user already has.
- **Minimal copy.** Screens carry labels and actions, not marketing text.

## Pull requests

- One change per PR, with a short description of what and why.
- Run the tests, and attach before/after screenshots for UI changes (light and dark).
- Comments in code explain what the code cannot say (an invariant, a workaround and its cause),
  not what changed.
