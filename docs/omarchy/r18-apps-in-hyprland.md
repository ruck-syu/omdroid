# R18: apps open as Hyprland windows

Apps opened fullscreen outside Hyprland. Chromium, the Omarchy web apps (such as Basecamp) and
Brave were started with `--ozone-platform=x11`, and the session's `DISPLAY` was `:0`, which is
Termux:X11 (Xlorie) itself, underneath cage and Hyprland. Those windows drew straight onto the
Android X server. Hyprland never saw them (`j/clients` was empty), so they had no frame, no
tiling, and no close or switch keybinds. Hyprland's own Xwayland was not reachable.

## Changes

- **Chromium-family browsers run as Wayland apps.** They get `--ozone-platform=wayland`,
  `--enable-wayland-ime` and `--wayland-text-input-version=3`.
  - `complete/bin/chromium-proot` sets these flags.
  - The Chromium and Brave flags hooks park the image's X11 pins and its Vulkan feature list,
    which the bundled Chromium rejects on Wayland.
  - `OMDROID_CHROMIUM_WAYLAND=0` restores the old behaviour.
- **A GL backend that works.** This brings in upstream zweck/omdroid#24 (ANGLE on GLES plus
  software compositing when the flags request Vulkan) and extends it to `mali` mode.
  - Guest apps use stock Mesa llvmpipe in every mode except KGSL on X11.
  - The image's Android-patched Mesa crashes Ozone's GLES GPU process, so the launcher avoids it.
- **X11 apps go to Hyprland's Xwayland.**
  - `session-child.sh` clears the inherited `DISPLAY=:0` before starting Hyprland. Hyprland then
    sets `DISPLAY` to the Xwayland display it allocates (`:2` on the tablet).
  - `omdroid-ui.sh` removes the image's legacy `hl.env("DISPLAY", ":0")` line from `looknfeel.lua`.
  - `bin/xwayland/Xwayland` is a wrapper first on Hyprland's `PATH`. It runs `/usr/bin/Xwayland` on
    stock Mesa (`-nolisten tcp`) and passes through the descriptors Hyprland gives it.
  - Cage, the resize helpers and the clipboard bridge keep using `:0`.
- **Electron apps** get `ELECTRON_OZONE_PLATFORM_HINT=wayland`.
- **The text-focus cursor sensor is off by default** (`OMDROID_TEXT_FOCUS_CURSOR=1` turns it
  back on). With Xwayland working, the plugin hashes X11 cursor buffers on surface commit. During
  this round's testing that crashed Hyprland once (SIGSEGV in `hash_argb8888_buffer`, from the
  plugin's `on_surface_buffer`). Browsers now reach the keyboard through Wayland text-input, which
  doesn't need the sensor.

## Verified on the device

Galaxy Tab S10 Lite, Mali mode, native 2112×1320 at scale 2. The APK was installed and
cold-started.

- Mali stayed active (`gpu: mode=mali`, preflight `Mali-G68`, no fallback).
- Xwayland ran as `/usr/bin/Xwayland :2 -rootless -core -listenfd ... -nolisten tcp`.
- `omarchy-launch-webapp https://basecamp.com` opened as a Hyprland client
  `chrome-basecamp.com__-Default` (`xwayland=false`), tiled, and the page rendered.
- `omarchy-launch-browser` opened Chromium as a Hyprland client (`xwayland=false`), tiled next to
  it. The Android keyboard came up for the address bar.
- A raw libX11 test window opened with `DISPLAY=:2` as a Hyprland client with `xwayland=true`,
  tiled as a third column.
- All three closed through Hyprland's close dispatch. There was no crash in this session.
- `complete-hook-test.sh` passes except the known macOS-only clipboard check, which fails the same
  way on `main`. `:app:lintDebug` and `:app:assembleDebug` pass.

## Not verified

- Brave, which isn't installed in the image.
- Electron apps, none of which are installed.
- Long sessions.
- The KGSL (Adreno) path. Its Chromium now also uses llvmpipe when on Wayland.
- WebGL in Chromium, and the "unsupported command-line flag" infobar that the existing
  `--no-sandbox` launch shows.
