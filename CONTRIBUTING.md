# Contributing

Bug reports, ideas and pull requests are welcome. For anything bigger than a small fix, open an issue first so we can agree on the approach.

## Reporting a bug

Choose Copy Diagnostics in the menu bar menu and paste the result into the issue. Say what you did, what you expected and what happened. For window problems, name the app whose window it was.

If the log helps, run this while you repeat the problem:

`log stream --level info --predicate 'subsystem == "local.supertrackpad"'`

## Building

You need an Apple silicon MacBook and the Xcode Command Line Tools. Quit SuperTrackpad if it is running, then:

```
./build.sh
open build/SuperTrackpad.app
```

`build.sh` runs the tests first. GitHub runs the same script on every pull request. See the README for keeping the Accessibility permission between builds.

## Where things are

- `Sources/Gesture.swift`: turns finger positions into actions. No macOS calls, so it can be tested
- `Sources/InputTap.swift`: the trigger key, and holding back the pointer while the overlay is open
- `Sources/Trackpad.swift`, `Sources/Haptics.swift`: raw finger positions and the buzz
- `Sources/SystemControls.swift`: volume, microphone, brightness, media and window snapping
- `Sources/Launcher.swift`, `Sources/Shortcuts.swift`: the launcher tiles
- `Sources/Overlay.swift`: drawing
- `Sources/main.swift`: the menu, and connecting everything
- `Tests/main.swift`: the tests
- `Icon/draw.swift`: draws the app icon

## What to keep in mind

- The app does nothing until the trigger key is held. Features that are always listening don't fit.
- No network access, no analytics and no dependencies.
- Load private Apple functions with `privateSymbol`, and keep the rest of the app working when one is missing.
- Add a test for every gesture change. Tests can't cover real trackpads or windows, so also try the change by hand and say in the pull request what you tried.
