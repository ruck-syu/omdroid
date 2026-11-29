# Keyboard resize flicker on the Galaxy Tab S10 Lite

When "keyboard follows focus" showed or hid the Android keyboard, Termux:X11 resized the X root
(2112×1320 to 2112×702 and back). During each resize the screen showed one or two fully black
frames. Opening one terminal could also move the keyboard three times in a row: show, hide,
show. Two fixes:

1. **Hold the last frame through a root resize** (`termux-x11` commit `0150fc5`).
   - `lorieRRScreenSetSize` installs the new screen pixmap before the root window is resized
     and exposed, and registers damage only after the resize, so the renderer keeps the
     previous buffer.
   - For up to 500 ms after a resize, the renderer keeps showing the last presented frame when
     the new root samples as blank. It samples 9 points and ignores the cursor.
   - A pending window callback of the same size reuses the EGL surface instead of requeueing a
     stale back buffer.
   - `surfaceChanged` no longer leaks the `ANativeWindow` reference that
     `ANativeWindow_fromSurface` already holds.
2. **Wait for focus to settle** (`ImeFocusDebounce`, 200 ms). The keyboard moves only once the
   combined text-focus bit has stayed the same for 200 ms. A hide followed by a show inside
   that window produces no change. Unit-tested in `ImeFocusDebounceTest`.

## Measured on the device

Mali mode, native 2112×1320 at scale 2, 8 s `screenrecord`, opening and closing one Foot window:

| | before | after |
|---|---:|---:|
| Near-black full-screen frames | several (frames 137, 144 and 156 of 418) | 0 of 444 |
| Keyboard transitions | SHOW, HIDE, SHOW | SHOW, HIDE |
| Renderer "Holding the last frame" | n/a | 4 |

Gates: lint passes. `:app:test` and `:termux-x11-app:testDebugUnitTest` ran 731 tests,
with 0 failures and 2 skipped. `:app:assembleDebug` passes. This build also carries PR #4's
image-picker patch, which logs `mem: qml in place`.

Not verified: rotation with the keyboard open, an external display, and a hardware keyboard.
