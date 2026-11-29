package com.phoshdroid.app.launch

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class SoftwareResolutionTest {
    private fun tabletSession(
        storedScale: String? = "auto",
        gpu: GpuMode = GpuMode.SOFTWARE,
        docked: Boolean = false,
    ): SessionDisplay =
        SoftwareResolution.forSession(gpu, storedScale, densityDpi = 240, shorterWindowEdgePx = 1320, docked = docked)

    @Test
    fun `Galaxy Tab S10 Lite in auto uses a 1200 by 754 root at guest scale 1`() {
        val session = tabletSession()

        assertEquals("scaled", session.resolutionMode)
        assertEquals(175, session.displayScale)
        assertEquals(1, session.guestScale)
        assertEquals(XGeometry(1200, 754, 0), session.xRoot(XGeometry(2112, 1320, 0)))
        assertEquals(XGeometry(752, 1206, 0), session.xRoot(XGeometry(1320, 2112, 0)))
    }

    @Test
    fun `stored 1 uses native resolution on a software tablet`() {
        val session = tabletSession(storedScale = "1")
        val geometry = XGeometry(2112, 1320, 0)

        assertEquals("native", session.resolutionMode)
        assertEquals(100, session.displayScale)
        assertEquals(1, session.guestScale)
        assertEquals(geometry, session.xRoot(geometry))
    }

    @Test
    fun `Mali keeps the same render scale as its software fallback`() {
        assertEquals(tabletSession(), tabletSession(gpu = GpuMode.MALI))
    }

    @Test
    fun `stored 2 keeps the half resolution software path`() {
        val session = tabletSession(storedScale = "2")

        assertEquals("scaled", session.resolutionMode)
        assertEquals(200, session.displayScale)
        assertEquals(1, session.guestScale)
        assertEquals(XGeometry(1056, 660, 0), session.xRoot(XGeometry(2112, 1320, 0)))
    }

    @Test
    fun `a high density phone in auto still uses half resolution in software`() {
        assertEquals(
            SessionDisplay(displayScale = 200, guestScale = 1),
            SoftwareResolution.forSession(GpuMode.SOFTWARE, "auto", 420, 1080, docked = false),
        )
    }

    @Test
    fun `a software phone at 1 stays native`() {
        assertEquals(
            SessionDisplay(displayScale = 100, guestScale = 1),
            SoftwareResolution.forSession(GpuMode.SOFTWARE, "auto", 160, 720, docked = false),
        )
    }

    @Test
    fun `KGSL and docked sessions keep native resolution and the resolved guest scale`() {
        assertEquals(SessionDisplay(100, 1), tabletSession(gpu = GpuMode.KGSL))
        assertEquals(SessionDisplay(100, 1), tabletSession(docked = true))
        assertEquals(SessionDisplay(100, 2), tabletSession(storedScale = "2", gpu = GpuMode.KGSL))
        assertEquals(SessionDisplay(100, 2), tabletSession(storedScale = "2", docked = true))
    }

    @Test
    fun `a scaled root truncates odd dimensions, rounds the width down to 8 and keeps the bottom gap`() {
        val geometry = XGeometry(2113, 1325, 7)

        assertEquals(XGeometry(1200, 757, 7), tabletSession().xRoot(geometry))
        assertEquals(XGeometry(1056, 662, 7), tabletSession(storedScale = "2").xRoot(geometry))
    }
}
