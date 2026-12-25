![Loudmouth](.github/cover.svg)

A Mac menu bar app that gives every app its own volume. Turn the browser down, push quiet music past 100%, and send the game to the speakers while the call stays in your headphones.

The audio engine works today. The menu bar panel is still being built, so there is no download yet.

## What it does

- Sets the volume of each app, or mutes it
- Boosts an app up to 4x, with a limiter that stops loud parts from clipping
- Shapes each app's sound with a 10-band EQ
- Plays an app on a different output than the rest of the Mac, and brings it back there when the device reconnects

It needs macOS 14.4 or later, and there is no driver to install. The first time, macOS asks for permission to record system audio, because that is how an app's sound reaches Loudmouth on its way to your speakers. Nothing is saved or sent.

## Build it

The repository holds the engine and a small app without a window that measures it. You need Xcode's command line tools.

```sh
swift test
Scripts/build-probe.sh
"build/Loudmouth Probe.app/Contents/MacOS/LoudmouthProbe" --list
```

To see what it costs your Mac, play something in Spotify and compare before, during and after:

```sh
Scripts/measure.sh 120 --app com.spotify.client --volume 200
```

## Licence

[MIT](LICENSE)
