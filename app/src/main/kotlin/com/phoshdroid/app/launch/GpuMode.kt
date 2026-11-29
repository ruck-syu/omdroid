package com.phoshdroid.app.launch

import java.io.File

/**
 * Which GPU path the guest session uses (contract section 9).
 *
 * `KGSL` uses patched Mesa on Adreno. `MALI` uses Android GLES for the compositor.
 * `SOFTWARE` uses Mesa's llvmpipe rasteriser on the CPU.
 */
enum class GpuMode(
    /** The value of `OMDROID_GPU` in the guest environment. */
    val value: String,
    private val defaultRefreshMhz: Int,
) {
    KGSL("kgsl", defaultRefreshMhz = 120_000),
    MALI("mali", defaultRefreshMhz = 60_000),
    SOFTWARE("software", defaultRefreshMhz = 60_000);

    /** Continuous guest frame pacing is cheaper at 60 Hz when Mesa renders on the CPU. */
    fun refreshMhz(userRefreshMhz: Int?): Int = userRefreshMhz ?: defaultRefreshMhz
}

/**
 * Auto prefers a usable Adreno node, then a Mali vendor driver, then software.
 * The guest checks that the selected Mali renderer can initialize (contract section 9).
 */
object GpuModeRule {
    const val AUTO = "auto"
    const val KGSL = "kgsl"
    const val MALI = "mali"
    const val SOFTWARE = "software"

    /** The Adreno node the patched Mesa opens. */
    const val KGSL_DEVICE = "/dev/kgsl-3d0"
    private const val MALI_EGL = "/vendor/lib64/egl/libGLES_mali.so"
    private const val MALI_VULKAN = "/vendor/lib64/hw/vulkan.mali.so"

    /** `OMDROID_GPU_SOURCE` when the mode came from `auto`: the guest may fall back (contract section 9). */
    const val SOURCE_AUTO = "auto"

    /** `OMDROID_GPU_SOURCE` when the user chose the mode. */
    const val SOURCE_SETTING = "setting"

    /** An unknown or missing stored value means `auto`. */
    fun normalise(preference: String?): String =
        when (preference?.trim()) {
            KGSL -> KGSL
            MALI -> MALI
            SOFTWARE -> SOFTWARE
            else -> AUTO
        }

    fun resolve(
        preference: String?,
        kgslUsable: Boolean,
        maliAvailable: Boolean = false,
    ): GpuMode =
        when (normalise(preference)) {
            KGSL -> GpuMode.KGSL
            MALI -> GpuMode.MALI
            SOFTWARE -> GpuMode.SOFTWARE
            else ->
                when {
                    kgslUsable -> GpuMode.KGSL
                    maliAvailable -> GpuMode.MALI
                    else -> GpuMode.SOFTWARE
                }
        }

    /** `auto` or `setting`: who made the choice, so the guest knows whether it may change it. */
    fun source(preference: String?): String =
        if (normalise(preference) == AUTO) SOURCE_AUTO else SOURCE_SETTING

    /**
     * Whether the app can use the Adreno node: it exists and this process may read and write it.
     * `canRead`/`canWrite` go through `access(2)`, which the kernel also checks against SELinux,
     * so a device that hides the node from apps reads as unusable here.
     */
    fun isKgslUsable(device: File = File(KGSL_DEVICE)): Boolean =
        try {
            device.exists() && device.canRead() && device.canWrite()
        } catch (_: SecurityException) {
            false
        }

    fun isMaliAvailable(
        egl: File = File(MALI_EGL),
        vulkan: File = File(MALI_VULKAN),
    ): Boolean =
        try {
            egl.isFile && egl.canRead() && vulkan.isFile && vulkan.canRead()
        } catch (_: SecurityException) {
            false
        }
}
