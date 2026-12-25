![Loudmouth](.github/cover.svg)

A Mac menu bar app that gives every app its own volume. Turn the browser down, push quiet music past 100%, and send the game to the speakers while the call stays in your headphones.

<img src=".github/panel.png" width="680" alt="The Loudmouth panel: output, input and sound effects at the top, then each app with its volume and EQ">

## What it does

- Sets the volume of each app, or mutes it
- Turns an app up to 4x, with a limiter that stops loud parts from clipping
- Raises the quiet parts of an app with one Boost button
- Shows each app's level while the panel is open
- Shapes each app's sound with a 10-band EQ. Edit the presets or save your own
- Plays an app on a different output than the rest of the Mac, and brings it back there when the device reconnects
- Changes the output, input and alert volume and their devices from the same panel

It needs macOS 14.4 or later, and there is no driver to install. The first time, macOS asks for permission to record system audio, because that is how an app's sound reaches Loudmouth on its way to your speakers. Nothing is saved or sent.

## Install

There is no download yet. Build it with Xcode's command line tools and move it to your Applications folder:

```sh
Scripts/build.sh
cp -R build/Loudmouth.app /Applications/
open /Applications/Loudmouth.app
```

macOS asks for permission again after each new build. If something sounds wrong, `~/Library/Logs/Loudmouth.log` has the times and the app and device names.

## Work on it

`swift test` runs the tests. To see what the engine costs your Mac, play something in Spotify and compare before, during and after:

```sh
Scripts/build.sh probe
Scripts/measure.sh 120 --app com.spotify.client --volume 200
```

## Licence

[MIT](LICENSE)
