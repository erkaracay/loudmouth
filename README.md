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

1. [Download Loudmouth](https://github.com/erkaracay/loudmouth/releases/latest/download/Loudmouth.dmg), open the file and drag Loudmouth to Applications.
2. Open it from there. macOS blocks it the first time, because it is not registered with Apple. Choose Done.
3. In System Settings, go to Privacy & Security, scroll down and choose Open Anyway. You do this once.

Loudmouth asks GitHub once a day whether there is a new version, and shows an Update button in the panel when there is. It installs nothing until you press it. You can turn the check off in the settings.

If something sounds wrong, `~/Library/Logs/Loudmouth.log` has the times and the app and device names.

## Work on it

Build it with Xcode's command line tools. macOS asks for audio permission again after each build that is not signed with the project's certificate.

```sh
Scripts/build.sh
cp -R build/Loudmouth.app /Applications/
```

`swift test` runs the tests. To see what the engine costs your Mac, play something in Spotify and compare before, during and after:

```sh
Scripts/build.sh probe
Scripts/measure.sh 120 --app com.spotify.client --volume 200
```

To release a version, raise both version numbers in `Support/Info.plist`, run the Release workflow on `main`, try the draft it makes and publish it. Before the first one, run `Scripts/make-keys.sh` once.

## Licence

[MIT](LICENSE)
