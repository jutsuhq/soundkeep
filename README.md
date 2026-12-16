<div align="center">

<img src="docs/assets/icon.png" alt="Soundkeep app icon" width="128">

# Soundkeep

**Soundkeep is a free, open-source video to audio converter for iPhone.** It pulls the sound out of any video and saves it as MP3, M4A, WAV, AIFF or a ringtone, right on the phone. No upload, no account, no ads, no length limit.

[Website](https://jutsustudio.com/soundkeep/) · [Quick start](#quick-start) · [Screenshots](#screenshots) · [Features](#what-it-does) · [FAQ](#faq) · [Build from source](#build-from-source)

[![License: MIT](https://img.shields.io/badge/License-MIT-4f46e5.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-iOS%2026%2B-000000?logo=apple&logoColor=white)](#at-a-glance)
[![Built with SwiftUI](https://img.shields.io/badge/built%20with-SwiftUI-F05138?logo=swift&logoColor=white)](https://developer.apple.com/xcode/swiftui/)
[![Encoder: LAME](https://img.shields.io/badge/MP3%20encoder-LAME%203.100-d4a017)](https://lame.sourceforge.io)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](#contributing)

</div>

---

## At a glance

| | |
|---|---|
| Platform | iPhone, iOS 26 or later |
| Website | [jutsustudio.com/soundkeep](https://jutsustudio.com/soundkeep/) |
| Price | Free. No subscription, no in-app purchases, no ads |
| Input | Videos from Photos or Files, or any video or audio shared from another app |
| Output | MP3 (LAME), M4A (AAC), WAV, AIFF and M4R ringtones, at 128, 192, 256 or 320 kbps |
| Where files go | Files › On My iPhone › Soundkeep |
| Network | None. The app never connects to the internet |
| Languages | English plus 14 translations |
| License | MIT (the bundled LAME encoder is LGPL) |

## Screenshots

Real screens from the app, running on an iPhone simulator.

<table>
  <tr>
    <td align="center"><img src="docs/assets/ui-01-onboarding.jpg" alt="Soundkeep onboarding: keep the sound of any video as MP3, M4A, WAV or a ringtone" width="200"><br><sub><b>Welcome.</b> Free, offline, any length.</sub></td>
    <td align="center"><img src="docs/assets/ui-02-library.jpg" alt="Library of converted sounds with format badges, sorting and playlists" width="200"><br><sub><b>Library.</b> Every sound with its format.</sub></td>
    <td align="center"><img src="docs/assets/ui-03-track.jpg" alt="Sound page with play, ringtone, convert, share and Show in Files actions" width="200"><br><sub><b>Sound.</b> Play, convert, share, find in Files.</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/assets/ui-04-player.jpg" alt="Full-screen player with speed, sleep timer, AirPlay and queue" width="200"><br><sub><b>Player.</b> Speed, sleep timer, queue.</sub></td>
    <td align="center"><img src="docs/assets/ui-05-convert.jpg" alt="Convert sheet with format, quality, cover, name and tags" width="200"><br><sub><b>Convert.</b> Format, quality, cover and tags.</sub></td>
    <td align="center"><img src="docs/assets/ui-06-trim.jpg" alt="Trim screen with waveform, 30-second ringtone window and fades" width="200"><br><sub><b>Trim.</b> Pick the part, add fades.</sub></td>
  </tr>
</table>

## Why Soundkeep

Most video-to-MP3 apps upload your clip to a server, cap the length and show an ad before every save. Soundkeep does the whole job on the phone.

- **Your videos stay on your phone.** Decoding and encoding run on device with AVFoundation and LAME. There is no Soundkeep server, so there is nothing to upload to.
- **Free, with no catch.** No ads, no subscription, no "Pro" formats, no length limit.
- **Real files.** Sounds land in the app's folder in Files, so any app that opens audio can use them, and they are in your device backups.
- **Ringtones that work.** The M4R option keeps the 30-second iOS limit and lets you pick which 30 seconds.
- **Converts from anywhere.** Share a video from Photos, Files, Telegram or any other app and the share extension converts it on the spot.

## What it does

- **Convert** videos and audio files to MP3, M4A, WAV, AIFF or M4R, one at a time or as a batch queue that keeps going in the background.
- **Trim** to the part you need on a waveform, with fade in and fade out.
- **Tag** each sound with title, artist, album and a cover taken from a video frame or from Photos. Tags are written into the file (ID3 for MP3, metadata for M4A and M4R).
- **Organize** the library: search, sort, filter by format, select many, and group sounds into playlists.
- **Play** with a mini player and a full-screen player: background playback, lock screen controls, speed from 0.5× to 2×, sleep timer, repeat and shuffle.
- **Share** or open any sound in Files.

## Quick start

**1. Install** Soundkeep by [building it from source](#build-from-source). An App Store link will be added after release.

**2. Add a video.** Tap **+** and choose one from Photos or Files, or share a video to Soundkeep from another app.

**3. Pick a format** and quality, adjust the name, cover or trim, and tap **Convert**. The sound appears in the library and in Files › On My iPhone › Soundkeep.

## Privacy

- No backend, no account, no analytics, no ads, no tracking. The app has no network code at all, and the [privacy manifest](Soundkeep/PrivacyInfo.xcprivacy) declares no collected data.
- Videos are picked through the system Photos picker, so Soundkeep never gets access to your photo library.
- Temporary copies of imported videos are deleted after conversion; **Clear Cache** in Settings removes any left over.
- The share extension converts in place and hands the result to the app through a shared app group folder.
- Found a vulnerability? Report it privately as described in [SECURITY.md](SECURITY.md).

## FAQ

### What is Soundkeep?

An iPhone app that extracts the audio track from a video and saves it as an audio file or ringtone, with a small library and player to keep and listen to the results.

### Is Soundkeep free?

Yes. It is open source under the MIT License, with no subscription, no in-app purchase and no ads.

### Does it work offline?

Yes. Everything runs on the iPhone, in airplane mode too. The app never makes a network request.

### Can it download audio from YouTube or other links?

No, and it won't. Soundkeep converts files you already have on your phone.

### Which formats can it make?

MP3 (encoded with LAME), M4A (AAC), WAV, AIFF and M4R ringtones. MP3, M4A and M4R are offered at 128, 192, 256 or 320 kbps; WAV and AIFF are lossless.

### How do I set a sound as my ringtone?

Convert to **M4R**, trim to 30 seconds, then share the file to GarageBand and export it as a ringtone, or sync it from a Mac. iOS does not let third-party apps install ringtones directly.

### Where are my files?

In the Files app under On My iPhone › Soundkeep. **Show in Files** on a sound's page opens that folder.

### Is there a length limit?

No. Long videos take longer to convert, and the queue keeps running if you leave the app.

### Which languages does the app support?

English, Chinese (Simplified and Traditional), Dutch, French, German, Italian, Japanese, Korean, Polish, Portuguese (Brazil), Russian, Spanish, Turkish and Ukrainian.

## Build from source

Requirements: macOS with Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate
open Soundkeep.xcodeproj
```

Run the `Soundkeep` scheme on an iPhone simulator, or on your iPhone after choosing your team in Signing & Capabilities and renaming the app group (see [CONTRIBUTING.md](CONTRIBUTING.md)).

The conversion engine is a Swift package with its own tests that run on the Mac:

```bash
swift test --package-path Packages/SoundCore
```

Launch arguments for screenshots and quick checks are in [CONTRIBUTING.md](CONTRIBUTING.md#launch-arguments).

## How it works

```
Packages/SoundCore            Swift package, no UI, tested with `swift test`
  Sources/CLAME               LAME 3.100 encoder sources (LGPL)
  Sources/SoundCore
    PCMReader.swift           AVAssetReader → interleaved Float32 blocks
    AudioSink.swift           WAV, AIFF and AAC through AVAudioFile
    MP3Sink.swift             LAME wrapper
    ID3.swift, Tagging.swift  tags and covers written into MP3, M4A and M4R
    Converter.swift           probe, convert, size estimate, waveform peaks, cover frames
    LibraryQuery.swift        search, sort, filter, file naming
    PlayQueue.swift           play order, repeat, shuffle
Soundkeep/                    the app: library, conversion queue, player, SwiftUI screens
Shared/                       code and strings shared by the app and the share extension
SoundkeepShare/               share extension
```

Every format goes through the same pipeline: `PCMReader` decodes the source into PCM blocks, and an `AudioSink` encodes them, so trimming and fades work the same for every output. See [ARCHITECTURE.md](ARCHITECTURE.md) for the details.

## Contributing

Issues and PRs are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) for setup, tests and code rules, and keep the app's promises: on device, free with no catch, no downloading from links, minimal copy.

## Credits

- [LAME](https://lame.sourceforge.io) 3.100 encodes MP3. Its library sources are bundled unchanged, with a build `config.h` of our own, in [`Packages/SoundCore/Sources/CLAME`](Packages/SoundCore/Sources/CLAME) under the [GNU LGPL v2](Packages/SoundCore/Sources/CLAME/COPYING).

## License

[MIT](LICENSE) © Soundkeep contributors. The bundled LAME encoder stays under the LGPL.
