# Native 2× on the Galaxy Tab S10 Lite

On the Galaxy Tab S10 Lite (SM-X400, Mali-G68, 240 dpi), Auto interface scale with
Mali uses the panel's full 2112×1320 pixels at a Hyprland scale of 2. The logical
workspace is 1056×660. With the previous 175% Xlorie upscale, Hyprland drew into
1200×754 at scale 1 and Xlorie stretched it to fill the panel. The native image
has cleaner glyph edges and a larger bar, with fewer logical pixels available
for windows.

The same Auto policy applies to KGSL on built-in displays at 240–319 dpi with a
short edge of at least 600 dp. The software path in that range keeps the 175%
upscale. Explicit Android interface-scale values keep their existing behavior,
and an explicit Omarchy Display panel scale still takes precedence in the guest.
See the [launch contract](launch-contract.md#4-scale).

## Performance

Each new value is the median of ten one-second Hyprland CPU samples from
`adb shell top -b -n 11 -d 1 -s 2 -o PID,%CPU,NAME` after discarding the first
reading. The scrolling workload ran the same Foot script as round 14: 540 lines
at 30 lines per second. All measurements used the 60 Hz guest setting in
landscape.

| Mode | X root | Guest scale | Idle CPU | Scroll CPU |
|---|---:|---:|---:|---:|
| Software, round 14 | 1200×754 | 1 | 9.5% | 346% |
| Mali 175%, round 14 | 1200×754 | 1 | 19% | 45.5% |
| Mali 175%, repeat | 1200×754 | 1 | 19.5% | 50.5% |
| Mali native 2×, PR #2 experiment | 2112×1320 | 2 | 19% | 37% |
| Mali native 2×, installed build | 2112×1320 | 2 | 18.5% | 40.5% |

The native root has 3.08× as many pixels. The measured workload damages a
terminal window and results describe this workload at 60 Hz.

## Evidence

The before and after Foot screenshots are `baseline-scroll.png` and
`product-scroll.png`. `sharpness-comparison.png` places their unscaled text
crops side by side. Raw screenshots, monitor snapshots and CPU samples are in
`/tmp/omdroid-tab-s10-lite/r15/` on the build machine.

The debug APK built with `:app:lintDebug :app:test :app:assembleDebug` on the
case-sensitive checkout. Lint reported 0 errors and 38 warnings. Debug and
release each reported 355 tests, with 1 skipped and 0 failures. The existing
scale, watcher relayout and watcher IPC harnesses passed in a Linux container.

## Device checks on the final build

The final APK was installed and cold-started on the SM-X400 with Interface Scale and
Graphics both on Auto. The host logged `display-mode native scale=100 gpu=mali
guest-scale=2 root=2112x1320`. The guest's Mali preflight reported `Mali-G68`, with no
fallback marker.

- **Soft keyboard.** The Foot benchmark opened the Android keyboard, which shrank the
  root, and closing it restored the root. Text stayed sharp and nothing crashed.
- **Rotation.** Landscape to portrait gave 1320×2112, logical 660×1056. Back to landscape
  gave 2112×1320, logical 1056×660. On each change the watcher refit the monitor and
  rebuilt the layers once, with no shell or Hyprland restart.
- **Crashes.** The session log recorded no crash and no new Hyprland crash report appeared.

Not verified: external displays, and sessions longer than a few minutes.
