![Loudmouth](.github/cover.svg)

A Mac menu bar app that gives every app its own volume. Turn the browser down, push quiet music past 100%, and send the game to the speakers while the call stays in your headphones.

**Not ready to use yet.** The audio engine works. The panel you will click on is being built, and there is no download until it is done.

## What version 1 will do

- Set the volume of each app, or mute it
- Boost an app up to 4x, with a limiter that stops loud parts from clipping
- Shape each app's sound with a 10-band EQ, and save your own presets
- Play an app on a different output than the rest of the Mac, and bring it back there when the device reconnects

It needs macOS 14.4 or later. It uses the audio taps built into macOS, so there is no driver to install.

## What it will never do

- Reopen itself after a crash, or run a helper in the background
- Touch an app you did not adjust
- Rebuild its audio path in a loop. After three times in 30 seconds it steps aside and the app plays as usual
- Save your sound or send it anywhere. macOS asks for permission to record system audio because that is how an app's sound reaches Loudmouth on its way to your speakers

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
