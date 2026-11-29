# R16 wallpaper and theme picker previews

In the proot session, `omarchy-launch-shell` sets `QT_QUICK_BACKEND=software`
and `QSG_RENDER_LOOP=basic` in both GPU branches. The running tablet shell
confirmed those settings. The image picker used a `MultiEffect` mask to skew
every thumbnail. Qt Quick's software scene graph cannot render that effect, so
only the separate outline drew.

The wallpaper command `omarchy-theme-bg-switcher` and the theme command
`omarchy-theme-switcher` both call `omarchy-menu-images`, which opens the
same `ImagePicker.qml` over shell IPC. The theme switcher supplies images from
`~/.cache/omarchy/theme-selector/previews`. The patched picker reads the scene
graph API from the carousel inside its window. With the software backend it
disables the effect layers, clips each image to its card, and sets the skew to
zero so the outline matches. The hardware path retains the original mask and
skew.

The patch and the original file's SHA-256 live under
`rootfs/overlay/etc/phoshdroid/mem/qml/plugins/image-picker/`. The APK asset
sync includes `mem/**`, and the rootfs packager copies the whole `mem/` tree.

## Other effects in the guest

- `bar/widgets/Tray.qml` hides raw symbolic icons and uses `MultiEffect` to
  recolor them, so those icons can disappear in software mode. Regular tray
  icons use the original image. A raw symbolic icon fallback needs contrast
  checks across themes.
- `background/Background.qml` still uses a mask during the wallpaper reveal
  animation. The existing Omdroid patch limits decoded image size. The settled
  wallpaper draws directly once the reveal layer is disabled, as observed on
  the tablet. The animation was evaluated from source.
- `lock/LockView.qml` uses `MultiEffect` as a separate overlay for wallpaper
  blur. The underlying image remains visible in software mode, with the blur
  unavailable. This was evaluated from source without locking the tablet.

## Verification

- The guest's `qml-apply.sh` reported
  `mem: qml patched plugins/image-picker/ImagePicker.qml`, then
  `mem: qml in place plugins/image-picker/ImagePicker.qml` on repeat. The
  backup matched the base digest, and the installed file matched the overlay.
- On the Galaxy Tab S10 Lite, both stock menu commands showed populated
  rectangular cards. Two Right presses in each picker changed the preview,
  and Escape closed each picker without applying a selection. Quickshell
  answered its IPC ping afterward. The patch and its backup remain in the guest.
- The host has no existing test for the QML patch script. A dry run with the
  tablet's original file verified apply, repeat apply, restore, and checksum
  mismatch handling. The guest's Qt 6.11.2 `qmlformat` parsed the patched file.
- Screenshots in the local `/tmp/omdroid-image-picker.MkXinw/` directory are
  `wallpaper-picker.png`, `wallpaper-picker-navigated.png`, `theme-picker.png`,
  and `theme-picker-navigated.png`.
- The APK install path, a freshly repacked rootfs, and the hardware scene graph
  remain unverified for this change.
