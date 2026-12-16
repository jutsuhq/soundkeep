# Security

## Reporting a vulnerability

Please report security problems privately through GitHub's
[private vulnerability reporting](../../security/advisories/new), not in a public issue.
Include the iOS version, the app version and steps to reproduce. You should hear back within a week.

## What the app touches

- **Network.** None. Soundkeep makes no network requests: there is no backend, account,
  analytics or ad SDK, and everything works in airplane mode.
- **Your videos.** Videos are picked through the system Photos picker or the Files app, so the
  app never gets access to the whole library. Imported copies sit in `tmp` and are deleted when
  the conversion ends.
- **Storage.** Converted audio lives in the app's Documents folder, which the Files app shows
  under On My iPhone › Soundkeep. The library index and artwork live in Application Support.
- **Share extension.** It converts the shared video on the spot and leaves the sound in the app
  group container, where the app picks it up into its library. It makes no network requests either.
