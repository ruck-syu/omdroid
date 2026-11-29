package com.phoshdroid.app.launch

/** The Termux:X11 preferences and the matching integer Hyprland scale for one session. */
data class SessionDisplay(
    val displayScale: Int,
    val guestScale: Int,
) {
    val resolutionMode: String
        get() = if (displayScale == 100) "native" else "scaled"

    /** Mirrors LorieView's scaled-mode integer division. Cage rounds the actual X root to even. */
    fun xRoot(geometry: XGeometry): XGeometry =
        geometry.copy(
            width = (geometry.width.toLong() * 100 / displayScale).toInt(),
            height = (geometry.height.toLong() * 100 / displayScale).toInt(),
        )
}

object SoftwareResolution {
    /**
     * Xlorie stretches a smaller X root to fill the Android surface and maps touch to it.
     * Software sessions at 2× keep the same logical size by halving the root and using
     * a guest scale of 1. On medium-density tablets in Auto, 175% keeps the UI at about
     * 1.75× physical size while llvmpipe draws about 33% of the native pixel count.
     */
    fun forSession(
        gpu: GpuMode,
        storedScale: String?,
        densityDpi: Int,
        shorterWindowEdgePx: Int,
        docked: Boolean,
    ): SessionDisplay {
        val explicitScale = UiScale.parse(storedScale)
        val scale = explicitScale ?: UiScale.auto(densityDpi, shorterWindowEdgePx)
        if (gpu != GpuMode.SOFTWARE || docked) return SessionDisplay(displayScale = 100, guestScale = scale)
        if (scale == 2) return SessionDisplay(displayScale = 200, guestScale = 1)
        if (explicitScale == null && UiScale.isMediumDensityTablet(densityDpi, shorterWindowEdgePx)) {
            return SessionDisplay(displayScale = 175, guestScale = 1)
        }
        return SessionDisplay(displayScale = 100, guestScale = scale)
    }
}
