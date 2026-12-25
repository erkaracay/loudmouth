# Loudmouth

A Mac menu bar app that gives every app its own volume, boost, EQ and output device.

Not usable yet. This repository holds the audio engine and a small windowless app that measures it. The interface comes next.

## Build

Needs macOS 14.4 or later and Xcode's command line tools.

```sh
swift test
Scripts/build-probe.sh
"build/Loudmouth Probe.app/Contents/MacOS/LoudmouthProbe" --list
```

## Measure

Play something, then compare the Mac before, during and after:

```sh
Scripts/measure.sh 120 --app com.spotify.client --volume 200
```

macOS asks for permission to record system audio the first time. The sound is changed on the way to your speakers. It is not saved or sent.

## What it must never do

- Reopen itself after a crash, or run a helper in the background
- Touch an app you did not adjust
- Rebuild its audio path in a loop. After three times in 30 seconds it steps aside and the app plays as usual

## Licence

MIT
