package com.phoshdroid.app.launch

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.io.File

class UiModeTest {

    @TempDir
    lateinit var rootfs: File

    private val phoneDisplay = DisplayInfo(0, true, false, false, 1080, 2400, 420)
    private val tabletDisplay = DisplayInfo(0, true, false, false, 1320, 2112, 240)
    private val monitor = DisplayInfo(1, false, false, true, 800, 600, 240)
    private val phone = DockState.decide(listOf(phoneDisplay))
    private val tablet = DockState.decide(listOf(tabletDisplay))
    private val external = DockState.decide(listOf(phoneDisplay, monitor))

    private val modeFile: File
        get() = File(rootfs, UiMode.MODE_PATH)

    private val pinFile: File
        get() = File(rootfs, UiMode.PIN_PATH)

    @Test
    fun `auto uses mobile on a phone and desktop on an external display`() {
        assertEquals(UiMode.DESKTOP, UiMode.write(pin = null, current = null, status = external))
        assertEquals(UiMode.MOBILE, UiMode.write(pin = null, current = null, status = phone))
    }

    @Test
    fun `auto uses desktop on a built in tablet display`() {
        val ui = UiModeFile(rootfs)
        modeFile.parentFile.mkdirs()
        modeFile.writeText("mobile\n")

        val outcome = ui.apply(tablet)

        assertEquals(UiMode.DESKTOP, outcome.effective)
        assertEquals("tablet", outcome.reason)
        assertEquals("desktop\n", modeFile.readText())
    }

    @Test
    fun `undocking a tablet keeps desktop mode`() {
        val ui = UiModeFile(rootfs)
        ui.apply(DockState.decide(listOf(tabletDisplay, monitor)))

        val outcome = ui.apply(tablet)

        assertNull(outcome.written)
        assertEquals(UiMode.DESKTOP, outcome.effective)
    }

    @Test
    fun `the tablet layout starts at 600 dp in either orientation`() {
        val atThreshold = tabletDisplay.copy(width = 1320, height = 900)
        val belowThreshold = atThreshold.copy(height = 899)

        assertEquals(UiMode.DESKTOP, UiMode.write(null, null, DockState.decide(listOf(atThreshold))))
        assertEquals(UiMode.MOBILE, UiMode.write(null, null, DockState.decide(listOf(belowThreshold))))
    }

    @Test
    fun `the default pin is auto even when the file is missing or garbage`() {
        assertEquals(UiMode.AUTO, UiMode.normalisePin(null))
        assertEquals(UiMode.AUTO, UiMode.normalisePin(""))
        assertEquals(UiMode.AUTO, UiMode.normalisePin("Desktop please"))
        assertEquals(UiMode.DESKTOP, UiMode.normalisePin(" desktop\n"))
    }

    @Test
    fun `a pin stops the host writing anything`() {
        assertNull(UiMode.write(pin = "mobile", current = "desktop", status = external))
        assertNull(UiMode.write(pin = "desktop", current = "mobile", status = phone))
    }

    @Test
    fun `an unchanged mode is not rewritten`() {
        assertNull(UiMode.write(pin = "auto", current = "desktop", status = external))
        assertNull(UiMode.write(pin = null, current = "mobile", status = phone))
    }

    @Test
    fun `an unknown mode file is replaced by the dock state`() {
        assertEquals(UiMode.DESKTOP, UiMode.write(pin = null, current = "fancy", status = external))
    }

    @Test
    fun `apply creates the config dir and writes the docked mode`() {
        val outcome = UiModeFile(rootfs).apply(status = external)

        assertEquals(UiMode.DESKTOP, outcome.written)
        assertEquals(UiMode.DESKTOP, outcome.effective)
        assertEquals("docked", outcome.reason)
        assertEquals("desktop", modeFile.readText().trim())
    }

    @Test
    fun `apply undocks back to mobile`() {
        UiModeFile(rootfs).apply(status = external)

        val outcome = UiModeFile(rootfs).apply(status = phone)

        assertEquals(UiMode.MOBILE, outcome.written)
        assertEquals("undocked", outcome.reason)
        assertEquals("mobile", modeFile.readText().trim())
    }

    @Test
    fun `a second apply with the same dock state writes nothing`() {
        UiModeFile(rootfs).apply(status = external)
        val stamp = modeFile.lastModified()

        val outcome = UiModeFile(rootfs).apply(status = external)

        assertNull(outcome.written)
        assertEquals("unchanged", outcome.reason)
        assertEquals(UiMode.DESKTOP, outcome.effective)
        assertEquals(stamp, modeFile.lastModified())
    }

    @Test
    fun `a pinned mode is never overwritten by a dock or an undock`() {
        pinFile.parentFile.mkdirs()
        pinFile.writeText("mobile\n")

        val docked = UiModeFile(rootfs).apply(status = external)
        val undocked = UiModeFile(rootfs).apply(status = phone)
        val onTablet = UiModeFile(rootfs).apply(status = tablet)

        assertNull(docked.written)
        assertNull(undocked.written)
        assertNull(onTablet.written)
        assertEquals("pinned", docked.reason)
        assertEquals(UiMode.MOBILE, docked.effective)
        assertEquals(UiMode.MOBILE, onTablet.effective)
        assertFalse(modeFile.exists())
    }

    @Test
    fun `a pinned desktop survives an undock`() {
        pinFile.parentFile.mkdirs()
        pinFile.writeText("desktop")
        modeFile.parentFile.mkdirs()
        modeFile.writeText("desktop")

        val outcome = UiModeFile(rootfs).apply(status = phone)

        assertNull(outcome.written)
        assertEquals(UiMode.DESKTOP, outcome.effective)
        assertEquals("desktop", modeFile.readText().trim())
    }

    @Test
    fun `a pin of auto is not a pin`() {
        pinFile.parentFile.mkdirs()
        pinFile.writeText("auto\n")

        val outcome = UiModeFile(rootfs).apply(status = external)

        assertEquals(UiMode.DESKTOP, outcome.written)
        assertEquals("desktop", modeFile.readText().trim())
    }

    @Test
    fun `a missing mode file is written explicitly on the first start`() {
        val desktop = UiModeFile(rootfs).apply(status = external)
        assertEquals(UiMode.DESKTOP, desktop.written)

        rootfs.deleteRecursively()
        rootfs.mkdirs()
        val mobile = UiModeFile(rootfs).apply(status = phone)

        assertEquals(UiMode.MOBILE, mobile.written)
        assertEquals(UiMode.MOBILE, mobile.effective)
        assertEquals("undocked", mobile.reason)
        assertEquals("mobile", modeFile.readText().trim())
    }

    @Test
    fun `the written file is one clean line with no temp left behind`() {
        UiModeFile(rootfs).apply(status = external)

        assertTrue(modeFile.isFile)
        assertEquals(1, modeFile.readLines().size)
        assertEquals(
            listOf("ui"),
            modeFile.parentFile.listFiles()?.map { it.name }?.sorted(),
        )
        assertTrue(modeFile.readText().endsWith("\n"))
    }

    @Test
    fun `the outcome names the mode just written, not the one it replaced`() {
        modeFile.parentFile.mkdirs()
        modeFile.writeText("mobile\n")
        val docked = UiModeFile(rootfs).apply(status = external)
        assertEquals(UiMode.DESKTOP, docked.written)
        assertEquals(UiMode.DESKTOP, docked.effective)
        val undocked = UiModeFile(rootfs).apply(status = phone)
        assertEquals(UiMode.MOBILE, undocked.written)
        assertEquals(UiMode.MOBILE, undocked.effective)
    }

    @Test
    fun `a pinned outcome names the pin the guest applies`() {
        pinFile.parentFile.mkdirs()
        pinFile.writeText("desktop\n")
        modeFile.writeText("mobile\n")
        val outcome = UiModeFile(rootfs).apply(status = phone)
        assertEquals(null, outcome.written)
        assertEquals(UiMode.DESKTOP, outcome.effective)
        assertEquals("pinned", outcome.reason)
        assertEquals("mobile", modeFile.readText().trim())
    }
}
