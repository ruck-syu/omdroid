# Mali GLES bridge

`libomdroid-mali.so` is the MIT-licensed Omdroid shim built from `rootfs/mali/`.
It resolves the EGL and GLES symbols used by the pinned Hyprland and Aquamarine
binaries. It loads the tablet's own `/vendor/lib64/egl/libGLES_mali.so`.

`egl-probe/libEGL.so` (from `rootfs/mali/egl-probe.c`) and `bin/fastfetch` let
fastfetch name the GPU Hyprland renders with. Under PRoot fastfetch cannot read
`/sys/class/drm`, so it asks its own OpenGL, which is Mesa llvmpipe. In Mali mode
`start.sh` puts `bin/` first on `PATH`; the wrapper runs fastfetch under `run.sh`
with this `libEGL.so` first on its library path, so the OpenGL probe opens a
surfaceless GLES context on the vendor driver. Apps still render with llvmpipe.

`libhybris-common.so.1` and `libhybris/linker/q.so` are built by the
[uDroid vendor graphics recipe at 4a03b179](https://github.com/RandomCoderOrg/mesa-gfxstream/tree/4a03b179a986578d2c6685299ea9e7ae8fa387ec/vendor-graphics).
The recipe pins [libhybris at 7079712a](https://github.com/libhybris/libhybris/tree/7079712a42ea2754adf747e70c6cc75764c8596e)
and applies [the three vendor graphics patches](https://github.com/RandomCoderOrg/mesa-gfxstream/tree/4a03b179a986578d2c6685299ea9e7ae8fa387ec/vendor-graphics/patches/libhybris),
including Android static TLS isolation. Libhybris license texts are in `licenses/`.
To reproduce the shipped files from source, run `./rootfs/build-mali-bridge.sh`
with Docker and its ARM64 platform enabled.
