package com.phoshdroid.app.launch

/**
 * Resolves Omarchy's integer UI scale (contract section 4).
 *
 * The user may store `auto`, `1` or `2`; a stored `1`/`2` keeps meaning itself.
 * `auto` picks 2 when the display is at least 240 dpi and its shorter side is
 * at least 720 px (a logical width of 360 at scale 2). Displays at 240–319 dpi
 * with a shorter side of at least 600 dp use 2 for native GPU rendering and 1
 * when the host scales up a smaller software-rendered root.
 *
 * Both numbers are the TARGET display's (a3): when the desktop is drawn on a
 * monitor the density is the monitor's density and the shorter side its own,
 * so a 1920x1080 monitor at 160 dpi resolves scale 1 even though the phone that
 * launched it is a 420 dpi device.
 */
object UiScale {
    const val AUTO = "auto"

    fun resolve(
        stored: String?,
        densityDpi: Int,
        shorterWindowEdgePx: Int,
        gpu: GpuMode = GpuMode.SOFTWARE,
    ): Int =
        parse(stored) ?: auto(densityDpi, shorterWindowEdgePx, gpu)

    fun auto(
        densityDpi: Int,
        shorterWindowEdgePx: Int,
        gpu: GpuMode = GpuMode.SOFTWARE,
    ): Int =
        when {
            isMediumDensityTablet(densityDpi, shorterWindowEdgePx) -> if (gpu == GpuMode.SOFTWARE) 1 else 2
            densityDpi >= 240 && shorterWindowEdgePx >= 720 -> 2
            else -> 1
        }

    internal fun isMediumDensityTablet(densityDpi: Int, shorterWindowEdgePx: Int): Boolean =
        densityDpi in 240 until 320 && DisplayGeometry.hasTabletWidth(densityDpi, shorterWindowEdgePx)

    /** `1` or `2` from a stored or file value, else null (fractional and junk values never pass). */
    fun parse(raw: String?): Int? =
        when (raw?.trim()) {
            "1" -> 1
            "2" -> 2
            else -> null
        }

    /**
     * The scale for the display the desktop is on (F6): the user's stored choice
     * wins, else [auto] from that display's own density and shorter edge. Null when
     * the display is unknown or reports no size, so the caller leaves the file alone.
     */
    fun forDisplay(
        stored: String?,
        display: DisplayInfo?,
        gpu: GpuMode = GpuMode.SOFTWARE,
    ): Int? {
        if (display == null || display.width <= 0 || display.height <= 0 || display.densityDpi <= 0) return null
        return resolve(
            stored,
            display.densityDpi,
            minOf(display.width, display.height),
            gpu = if (display.isDefault) gpu else GpuMode.SOFTWARE,
        )
    }
}
