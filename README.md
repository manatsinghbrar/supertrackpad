# SuperTrackpad

Hold Right ⌘ (or Right ⌥, chosen in the menu bar menu) to turn the MacBook trackpad into a control pad. Release it to close; releasing before you lift your finger cancels a swipe.

- Right edge: slide for volume
- Left edge: slide for brightness (built-in display)
- Top: tap previous, play/pause, next, or the microphone to mute it; slide left/right from a media button to seek back or forward in the current music or video, then lift
- Middle: swipe left/right for half screen, up to maximize, down to minimize. Repeat the same half-screen or maximize swipe to put the window back
- Middle, two fingers: spread them to mark opposite corners of where the window should go, then lift. The middle stands for the whole screen, and edges line up to twelfths of its width and sixths of its height. Getting close to an edge of the screen counts as touching it. Pinch the fingers together before lifting to cancel
- Middle, two-finger tap: show six tiles, your shortcuts first and then Dock apps; slide to one and lift to open it. Lift outside the grid to cancel, or two-finger tap again to close

To add your own actions, make a folder named `SuperTrackpad` in the Shortcuts app. Its first six shortcuts become launcher tiles, and Dock apps fill the rest.

Muting covers the Mac's default microphone in every app. It does not cover a different microphone chosen inside a call app, and an iPhone used as a microphone shows N/A because it cannot be muted this way. The microphone stays muted after SuperTrackpad quits, so unmute it first.

The trackpad buzzes when a slider reaches its limit and when a swipe has gone far enough to move the window or seek.

Launch at Login is in the menu bar menu. Turn it off before deleting or moving the app.

Requires an Apple silicon MacBook, macOS 14 or later, and the Xcode Command Line Tools (`xcode-select --install`).

Build: `./build.sh`, then `open build/SuperTrackpad.app` and allow it in System Settings > Privacy & Security > Accessibility.

macOS forgets that permission after each rebuild unless you sign with a certificate: `SIGN_IDENTITY="Apple Development" ./build.sh`. The signature can contain your name and email address, so don't share that build.

Reporting a bug: choose Copy Diagnostics in the menu bar menu and paste the result into the issue.

Logs: `log stream --level info --predicate 'subsystem == "local.supertrackpad"'`

Remove: quit from the menu bar icon, delete this folder, and remove SuperTrackpad from the Accessibility list.

Finger tracking, haptics, brightness and seeking use private Apple frameworks, so a macOS update can break them.

Want to help? See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)
