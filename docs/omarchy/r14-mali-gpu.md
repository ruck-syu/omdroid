# Mali GPU feasibility on the Galaxy Tab S10 Lite

The Arch guest submitted Vulkan work to the Mali-G68 and verified the pixel readback. Zink
failed at EGL initialization, so the experiment stopped before switching the desktop renderer.
The installed APK was the tablet profile at `e83c816`, with Graphics set to Auto.

| Gate | Result | Evidence |
|---|---|---|
| 1a. Guest Vulkan discovery and rendering | Pass | `vulkaninfo --summary` reported Mali-G68, Vulkan 1.3.219, ARM driver r38p1. The same offscreen test passed with native Android Vulkan and with both guest Vulkan loaders. |
| 1b. Zink EGL rendering and performance | Blocked | Bundled Mesa 26.3.0-devel and Arch Mesa 26.2.1 both failed to create a surfaceless Zink EGL screen. The llvmpipe control rendered and read back correctly. |
| 1c. Hyprland on the GPU | Gated on 1b | The Zink configuration produced no EGL context for Hyprland. Desktop rendering, screenshots, and a GPU-versus-software desktop comparison require that gate. |
| 1d. VirGL | Outside this run | The experiment called for VirGL if the Vulkan bridge failed. Gate 1a passed. |

## Vulkan in the guest

The SM-X400 runs Android 16 on Exynos 1380. Android exposes the Mali Vulkan HAL at
`/vendor/lib64/hw/vulkan.mali.so`. Both `/dev/dri/card0` and `renderD128` returned
`exynos-drmdpu` from `DRM_IOCTL_VERSION`, identifying the display controller. The Mali node
`/dev/mali0` exposes Android Kbase. Stock Mesa Panfrost expects the upstream Panfrost DRM
interface, so it cannot use either node for GPU rendering on this device.

The probe used the [uDroid vendor bridge build at 4a03b179](https://github.com/RandomCoderOrg/mesa-gfxstream/tree/4a03b179a986578d2c6685299ea9e7ae8fa387ec/vendor-graphics).
Its pinned libhybris build reserves separate Android TLS storage, and sysvk exposes the
Android HAL as a Linux Vulkan ICD. The bridge was built in the reference project's ARM64
Jammy container and copied into an isolated guest directory. A separate PRoot invocation
bound the tablet's Android partitions and selected the explicit Mali HAL, the libhybris
preload, and the sysvk ICD. The guest still used its normal glibc 2.43. No Android system
libraries were copied into the package.

An offscreen Vulkan command cleared a 128×64 RGBA8 image to magenta, copied it into a mapped
buffer, and verified all 8,192 pixels. It passed with the bridge's Vulkan loader 1.3.204 and
the guest loader 1.4.357. The reference thread probe passed 20 instance lifecycles with
physical-device enumeration across four threads, with Android TLS isolation and host canaries
intact. Libhybris printed library lookup warnings in the passing runs. The trial used the
app's `run-as` context and exercised offscreen Vulkan only. The bridge trial did not load
its desktop window-system layer, and the full `vulkaninfo` surface probe reported missing
`VK_KHR_swapchain`.

## Zink stopped at EGL initialization

The Zink probe set `EGL_PLATFORM=surfaceless`, `MESA_LOADER_DRIVER_OVERRIDE=zink` and
`GALLIUM_DRIVER=zink` with the experimental ICD. The bundled Mesa failed with
`DRI2: failed to create screen` using each loader. Binding an empty directory over
`/dev/dri` in the probe PRoot also failed. Stock Arch Mesa additionally logged
`ZINK: failed to choose pdev` with the device nodes visible. With `swrast` and `llvmpipe`,
the same EGL test created a GLES 3.2 context and completed 240 clears and readbacks at
1206×754 in 0.596 seconds wall time and 1.288 seconds process CPU.

Vulkan extension enumeration in Android and in the guest found neither robustness2 variant,
no `VK_KHR_maintenance5`, and neither vertex-attribute-divisor variant. The bundled Mesa
binary includes the fatal Zink check for robustness2's `nullDescriptor` feature, which the
driver cannot supply. This is a capability blocker independent of the generic EGL error.
The current Zink source also declares maintenance5 mandatory.
[Zink screen initialization](https://github.com/chaotic-cx/mesa-mirror/blob/main/src/gallium/drivers/zink/zink_screen.c) ·
[Zink device requirements](https://github.com/chaotic-cx/mesa-mirror/blob/main/src/gallium/drivers/zink/zink_device_info.py)

A downgrade to Mesa 25.1.2 leaves a separate blocker. That release derives instanced-array
support from the Vulkan vertex-divisor extension and requires instanced arrays to expose
GLES 3.0. Hyprland v0.56.1 tries GLES 3.2 and then 3.0. That makes a Mesa 25.1.2 downgrade
alone insufficient for this compositor on r38p1. This was a source check.
[Mesa 25.1.2 Zink caps](https://github.com/chaotic-cx/mesa-mirror/blob/mesa-25.1.2/src/gallium/drivers/zink/zink_screen.c) ·
[Mesa 25.1.2 GL version checks](https://github.com/chaotic-cx/mesa-mirror/blob/mesa-25.1.2/src/mesa/main/version.c) ·
[Hyprland v0.56.1 EGL context setup](https://github.com/hyprwm/Hyprland/blob/v0.56.1/src/render/OpenGL.cpp)

For a renderer that clears the EGL gate, the first compositor test can reuse the existing
surfaceless EGL and `HYPRLAND_SHM_DAMAGE` route. Aquamarine already uses `CSHMAllocator`
when the nested Wayland backend has no usable DRM allocator and the optional DMA-BUF
allocators are disabled. The GPU would render into an offscreen target and Hyprland would
read the damaged region into SHM for cage, which continues to present through its X11
backend and pixman. That path still needs a device measurement to establish a win.

## Software baseline

At the new 175% setting, the fit helper reported 1206×754 and Hyprland reported a
1200×754 monitor at 60 Hz. The launch log showed `gpu: mode=software source=auto from=host`.
The existing Foot workload writes 540 lines at up to 30 lines per second. Samples use the
median of the ten one-second `top` intervals after dropping the first sample. A value of
100% equals one CPU core.

| Process | Idle CPU | Scroll CPU |
|---|---:|---:|
| Hyprland | 9.5% | 346% |
| cage | 8% | 1% |

The phase 2 and 3 deliverables depend on passing the desktop feasibility gate. The draft
carries the report and the contract clarification. Graphics selection, the image, and the
installed APK still use the existing software path on this device.
