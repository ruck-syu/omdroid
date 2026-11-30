# R17 Quickshell on Mali

The experiment ran Qt Quick’s OpenGL renderer on the Galaxy Tab S10 Lite’s Mali-G68. It drew the Omarchy bar and wallpaper, restored the wallpaper picker’s slanted cards, and blurred the lock wallpaper. Quickshell idle CPU stayed at 1% across both renderers, so the trial stopped at the CPU gate. The tablet is running the original `255db5b` build with the stock software shell launcher restored.

## Rendering path

Qt 6.11.2’s Wayland EGL integration expects a native window surface and presents it with `eglSwapBuffers`. Android’s Mali EGL accepts Android native windows and has no Wayland presentation implementation. The trial preloaded a Wayland adapter alongside the existing Mali/libhybris bridge in Quickshell. The adapter translated Qt’s desktop-GL window config request to an OpenGL ES 3 pbuffer config, resized the pbuffer at `eglMakeCurrent`, and attached released and reused `wl_shm` buffers at swap. Hyprland kept its own original Mali bridge and SHM presentation path.

Qt Quick ran with `QSG_RHI_BACKEND=opengl` and `QSG_RENDER_LOOP=basic`. The tablet’s Quickshell executable had no `PT_TLS` segment. Qt Core and Qt Quick had TLS segments, so the bridge retained the per-thread swap of bionic slots 2–5 (`tpidr_el0 + 16..47`). The prototype assigned a precompiled AArch64 thunk to each distinct vendor function pointer returned by `eglGetProcAddress`. The thunk saved the argument registers, forwarded stack arguments, and restored glibc’s TLS on return. The small QML probe alone registered 292 dynamically resolved vendor addresses and reported OpenGL ES 3.2 on Mali-G68.

The first adapter read RGBA from the pbuffer, flipped rows on the CPU, and damaged the whole Wayland surface. A second adapter blitted into a vertically flipped RGBA8 FBO, read into the compositor’s supported `WL_SHM_FORMAT_ABGR8888`, and computed the damage bounds by comparing the current and previous buffers. Each presentation still required a synchronous GPU readback.

## Device evidence

- Quickshell rendered the bar and wallpaper at a 2112×1320 root, scale 2 and 60 Hz. The graphics log reported Mali-G68, and Hyprland reported both layers with the same Quickshell PID. `mali-desktop.png` shows the result.
- `omarchy-theme-bg-switcher` showed populated, slanted cards. The trial closed the picker through IPC without selecting a wallpaper. `mali-picker.png` shows the cards.
- A temporary Quickshell window loaded Omarchy’s unchanged `LockView.qml` with the current wallpaper and input disabled. `mali-lockview.png` shows the blur. The test exercised rendering without taking a Wayland session lock.
- Hyprland and Quickshell kept their PIDs through a keyboard resize, a portrait and landscape rotation, and opening and closing a temporary Foot window. The watcher’s IPC relayout fit the bar and wallpaper to 2112×702 with the keyboard and to 1320×2112 in portrait.
- The first Mali adapter stayed up for 10 minutes 45 seconds after the interactive tests. The layer PIDs and Hyprland crash report inventory matched the pre-soak checks. The optimized adapter ran the interactive CPU workloads and picker capture. Its ten-minute soak remains unverified.

## CPU gate

Both runs used the same Mali Hyprland process with the desktop profile at 60 Hz and a 2112×1320 root before interaction. Each result is the median of the ten one-second samples after discarding the first reading from `adb shell top -b -n 11 -d 1 -s 2 -o PID,%CPU,NAME`. The samples follow the shell PID that owned the bar and wallpaper. A value of 100% is one CPU core.

The same script sent menu or wallpaper picker open and close calls over Omarchy IPC, held each open for 550 ms after the open call returned, then paused 300 ms before repeating. The picker reused precomputed image rows. IPC latency varied and Android’s keyboard changed the root height during parts of the menu workload. The renderers drew different card shapes, so the comparison measures the visible feature in each configuration.

| Workload | Quickshell software | Quickshell Mali FBO | Hyprland with software shell | Hyprland with Mali FBO shell |
| --- | ---: | ---: | ---: | ---: |
| Idle | 1% | 1% | 19% | 21% |
| Open and close menu | 75% | 61.5% | 19% | 19.5% |
| Open and close wallpaper picker | 80.5% | 78.5% | 18.5% | 15.5% |

The earlier full-surface adapter also measured 1% Quickshell idle CPU. Its picker run used 27.5% Hyprland CPU. The FBO and bounded-damage version brought Hyprland’s picker cost down in the later comparison, while idle Quickshell remained at the same sampled level. The two-point Quickshell picker difference is small relative to the variation between runs. The experiment did not establish the required idle saving.

## Fallback and restoration

The temporary launcher attempted Mali only with `OMDROID_GPU=mali`. A missing bridge command forced exit 127 and made the supervisor start the software shell. The existing watcher requested a restart while this first software shell was still loading, and Quickshell recorded a SIGSEGV in QML object finalization during that stop. The watcher’s replacement answered IPC ping and the picker drew populated rectangular cards, as shown in `fallback-picker.png`. The failure test therefore recovered the desktop, with an extra shell restart. A hung startup and a vendor EGL preflight failure were outside this test.

The original launcher was restored byte for byte and experimental libraries were removed from the device. The APK SHA-256 matched before and after. The restored desktop ran with `QT_QUICK_BACKEND=software`, both layers fitted, Hyprland kept its original PID, and the original rotation settings and workspace were restored.

## Checks and scope

On the case-sensitive build checkout, `:app:lintDebug` reported 0 errors and 38 warnings. The debug and release unit-test results each recorded 359 tests, 1 skipped and 0 failures. The watcher IPC and scale harnesses passed 6 of 6 and 24 of 24 checks in the Linux container.

The trial used guest-only files. APK assembly, install and fresh-image packaging were outside the trial. Session lock and unlock, symbolic tray icons, and the wallpaper reveal animation were also unverified.

The adapter sources and scripts are in [experiments/r17-shell-on-mali](experiments/r17-shell-on-mali/README.md). Screenshots and raw captures were left under `/tmp/omdroid-r17/` on the build machine.
