# R17 prototype: Quickshell on Mali

These are the trial files from [r17-shell-on-mali.md](../../r17-shell-on-mali.md), kept for reference. They are not built or shipped by the APK.

- `source/`: the bridge used in the trial. It is the R14 bridge plus generic `eglGetProcAddress` thunks, with `wayland.c` adding the `wl_egl_window` adapter.
- `wayland-full-damage.c` and `wayland-bounded-damage.c`: the two presentation adapters. They render into a pbuffer or FBO, read pixels back into `wl_shm`, and damage either the whole surface or a bounded region.
- `build.sh`, `launch-*.sh`, `bench.sh`, `sample.sh`, `measure-final.sh`, `summarize.py`: build, launch and measurement scripts.
- `trial.qml` and `lock.qml`: QML probes.
