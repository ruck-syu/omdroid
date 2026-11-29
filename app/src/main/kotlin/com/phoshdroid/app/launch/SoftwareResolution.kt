package com.phoshdroid.app.launch

/** The Termux:X11 preferences and the matching integer Hyprland scale for one session. */
data class SessionDisplay(
    val displayScale: Int,
    val guestScale: Int,
) {
    val resolutionMode: String
        get() = if (displayScale == 100) "native" else "scaled"

    /**
     * Mirrors LorieView's scaled-mode integer division and Xlorie's CVT mode, which rounds the
     * root width down to a multiple of 8 (the height is kept). Predicting the final width avoids a
     * root change right after start, which made the shell relayout while Hyprland was starting.
     */
    fun xRoot(geometry: XGeometry): XGeometry =
        geometry.copy(
            width = ((geometry.width.toLong() * 100 / displayScale).toInt() / 8) * 8,
            height = (geometry.height.toLong() * 100 / displayScale).toInt(),
        )
}

object SoftwareResolution {
    /**
     * Xlorie stretches a smaller X root to fill the Android surface and maps touch to it.
     * Software sessions at 2× keep the same logical size by halving the root and using
     * a guest scale of 1. Medium-density tablets in Auto use a native root with guest
     * scale 2 on the GPU, or a 175% upscale with guest scale 1 on the CPU.
     */
    fun forSession(
        gpu: GpuMode,
        storedScale: String?,
        densityDpi: Int,
        shorterWindowEdgePx: Int,
        docked: Boolean,
    ): SessionDisplay {
        val explicitScale = UiScale.parse(storedScale)
        val scale = explicitScale ?: UiScale.auto(
            densityDpi,
            shorterWindowEdgePx,
            gpu = if (docked) GpuMode.SOFTWARE else gpu,
        )
        if (gpu == GpuMode.KGSL || docked) return SessionDisplay(displayScale = 100, guestScale = scale)
        if (explicitScale == null && UiScale.isMediumDensityTablet(densityDpi, shorterWindowEdgePx)) {
            return SessionDisplay(displayScale = if (gpu == GpuMode.MALI) 100 else 175, guestScale = scale)
        }
        if (scale == 2) return SessionDisplay(displayScale = 200, guestScale = 1)
        return SessionDisplay(displayScale = 100, guestScale = scale)
    }
}
