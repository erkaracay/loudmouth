# Loudmouth

- Stability and low cost come before features. No KeepAlive, helper, watchdog or relaunch. The one exception is Sparkle, after the user pressed Update. No repeating timers in the engine.
- `LoudmouthDSP` is C because it runs on the real-time thread. No allocation, locks, logging or Swift there.
- Core Audio calls run on `AudioEngine`'s queue, never on the main thread.
- A muting tap silences its app if nothing reads it or if permission is missing. The first tap after launch only listens.
- Every path that creates a tap goes through `RebuildGuard`. Compare state before rebuilding: notifications arrive without a change.
- Do not copy code from FineTune (GPL). This project is MIT.
- Interface text is English, sentence case, no em dashes.
- `swift test` runs without audio permission. Check real sound with `Scripts/measure.sh`.
- `Scripts/build.sh` builds the app. The Preview workflow draws the panel and the settings; look at them after changing a view.
- The panel's code never calls Core Audio. It goes through `AudioEngine` and `SoundBoard`, which listens only while the panel is open.
- Every release is signed with the same certificate and update key (`Scripts/make-keys.sh`). Never replace them: installed copies would lose their audio permission or refuse the update.
- `Scripts/ci-update.sh` updates a real copy on a build machine. Run it through CI after touching `Updates.swift`, signing or the disk image.
