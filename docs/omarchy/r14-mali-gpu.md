# Mali GPU feasibility on the Galaxy Tab S10 Lite

The first experiment used the tablet profile at `e83c816` with Graphics set to Auto.
The Arch guest submitted Vulkan work to the Mali-G68 and verified its pixel readback.
Both original Zink builds failed at EGL initialization. The follow-up established
native GLES support for Hyprland.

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

## Follow-up A. Native Mali GLES

Libhybris loaded the vendor `libGLES_mali.so` directly from the tablet. Pbuffer and
surfaceless FBO contexts reported Mali-G68 and OpenGL ES 3.2 r38p1. The following
medians are from three runs. Each run warmed up for 12 frames and measured 240 frames
at 1206×754. The textured case drew three bilinearly filtered quads with alpha
blending and validated the readback. Its BGRA FBO path matches Hyprland's SHM pixel
format. CPU time sums work across all process threads.

| Workload | llvmpipe wall / CPU | Native Mali wall / CPU |
|---|---:|---:|
| Pbuffer clear and RGBA readback | 0.516 s / 1.178 s | 3.664 s / 3.471 s |
| FBO clear and BGRA readback | 0.381 s / 0.893 s | 1.412 s / 1.202 s |
| Three textured quads and BGRA FBO readback | 3.546 s / 21.230 s | 1.906 s / 1.480 s |

Native GLES missed the clear-only speed target. The representative textured workload
was 46% faster in wall time and used 93% less process CPU. That justified testing
composition with the actual desktop workload.

The driver exposes surfaceless contexts, no-config contexts, DMA-BUF import and
BGRA texture support. It exposes the Android EGL platform as its default display.
A process-scoped shim mapped Hyprland's Mesa surfaceless display request onto that
display and supplied failure returns for three EGL entry points Hyprland resolves
eagerly (debug registration and two optional DMA-BUF exports). Hyprland and
Aquamarine ran with their existing SHM allocator and damage-limited readback.

A second cage instance on the same Xlorie root ran the existing Omarchy config,
bar, wallpaper and Foot benchmark. Hyprland logged `Renderer: Mali-G68`. The screenshot
showed the bar, wallpaper, cursor and scrolling terminal. At the same 1200×754 mode
and 60 Hz, median Hyprland CPU was 15% idle and 51% while scrolling. The baseline
session above measured 9.5% idle and 346% while scrolling. The Mali sample ran with
the original session idle behind it.

## Follow-up B. Mali-compatible Zink

Built the [Droidspaces-Mali Mesa fork at 1648448c](https://github.com/ravindu644/mesa-mali/tree/1648448c6f319165fe728f13b93cecdc70ea0dcd)
as a Zink-only ARM64 Mesa 25.0.7. This older Mesa supports operation without
maintenance5 and robustness2. Its
[instance-divisor patch](https://github.com/ravindu644/Droidspaces-Mali/blob/main/patches/mesa/0005-zink-advertise-instance-divisors-without-VK_EXT_vert.patch)
uses Vulkan's core instance input rate when the extension is absent. The GLES
probe initialized and identified `zink Vulkan 1.3(Mali-G68 (ARM_PROPRIETARY))` and
OpenGL ES 3.1 through the guest Vulkan bridge. It took 2.785 s wall and 2.337 s CPU
for 240 BGRA FBO clears and readbacks. The textured test returned
`[0, 0, 0, 0]` where it expected `[0, 0, 64, 255]` with both RGBA and BGRA readback.
Mesa also warned about missing `VK_EXT_depth_clip_enable`, `logicOp`,
`fillModeNonSolid` and `shaderClipDistance`. The wrong pixels block this route at
the rendering gate.

## Shipped Mali mode on the device

The `mali` GPU mode was installed as an APK and cold-started on the SM-X400 with Graphics set
to Auto. The host logged `mali-available=true -> mali source=auto`, and the guest logged
`gpu: Mali GLES preflight renderer=Mali-G68`.

**Hyprland crashed until two fixes were made.** The first integrated build aborted with SIGSEGV
in `CPopup::at`, reached from `CLayerSurface::onUnmap` and `simulateMouseMovement`. Both times,
the shell had just rebuilt its layers for a new X root size. Two fixes:

1. **Bionic TLS slots.** On AArch64, bionic keeps TLS slots 2 to 5 at `tpidr_el0 + 16..47`.
   These are the application, OpenGL context, OpenGL dispatch table and stack-guard slots, and
   the driver reads and writes them through inline `mrs tpidr_el0` accesses. glibc places the
   executable's static TLS block at the same address. Hyprland's block is 32 bytes (`PT_TLS`
   memsz `0x20`, align 8), and `CPopup::at` keeps a `thread_local` vector in it. The driver's
   context writes corrupted that vector, and the next hit test freed garbage. The bridge now
   enters every driver call through a wrapper in `rootfs/mali/dispatch.S`. The wrapper:
   - swaps those four words with a per-thread copy that holds the driver's values;
   - preserves `x0-x7`, `v0-v7` and four stack argument slots;
   - swaps the words back on return.

   The bridge's own direct driver calls, and the entry points that `eglGetProcAddress` returns
   (`rootfs/mali/proc-symbols.h`), go through the same swap. An unwrapped entry point is logged
   as `gpu: Mali GLES bridge returns unwrapped <name>`.
2. **Width prediction.** Xlorie's CVT mode rounds the root width down to a multiple of 8.
   At 175% the host predicted 1206×754, Xlorie settled at 1200×754, and the shell relayout
   right after start triggered the crash above. `SessionDisplay.xRoot` now mirrors the
   rounding, so the session starts at its final size.

With both fixes, the session survived the soft keyboard shrinking the root to 1200×401 and
growing it back. Its log showed no fallback marker and no crash report. Median CPU over ten
one-second `top` samples, same Foot benchmark, 1200×754 at 60 Hz:

| Mode | Hyprland idle | Hyprland while scrolling |
|---|---:|---:|
| software (llvmpipe) | 9.5% | 346% |
| mali | 19% | 45.5% |

Idle CPU is higher on Mali because each frame still reads back into SHM. Scrolling costs
87% less CPU. Not yet checked on the device: rotation and folding, external displays, and
long sessions.
