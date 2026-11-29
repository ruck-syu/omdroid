package com.phoshdroid.app.launch

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.io.File

class GpuModeTest {
    @TempDir
    lateinit var dir: File

    @Test
    fun `auto picks KGSL when the Adreno node is usable`() {
        assertEquals(GpuMode.KGSL, GpuModeRule.resolve("auto", kgslUsable = true, maliAvailable = true))
    }

    @Test
    fun `auto picks software when neither hardware path is available`() {
        assertEquals(GpuMode.SOFTWARE, GpuModeRule.resolve("auto", kgslUsable = false))
    }

    @Test
    fun `auto picks Mali when its vendor libraries are present and KGSL is unavailable`() {
        assertEquals(GpuMode.MALI, GpuModeRule.resolve("auto", kgslUsable = false, maliAvailable = true))
    }

    @Test
    fun `an explicit Mali choice reaches the guest preflight even if the host probe fails`() {
        assertEquals(GpuMode.MALI, GpuModeRule.resolve(" mali ", kgslUsable = false, maliAvailable = false))
    }

    @Test
    fun `a missing or unknown preference means auto`() {
        assertEquals(GpuMode.KGSL, GpuModeRule.resolve(null, kgslUsable = true))
        assertEquals(GpuMode.SOFTWARE, GpuModeRule.resolve(null, kgslUsable = false))
        assertEquals(GpuMode.SOFTWARE, GpuModeRule.resolve("virgl", kgslUsable = false))
        assertEquals(GpuModeRule.AUTO, GpuModeRule.normalise("garbage"))
        assertEquals(GpuModeRule.AUTO, GpuModeRule.normalise(""))
    }

    @Test
    fun `an explicit KGSL choice is honoured even when the probe says no`() {
        assertEquals(GpuMode.KGSL, GpuModeRule.resolve("kgsl", kgslUsable = false))
        assertEquals(GpuMode.KGSL, GpuModeRule.resolve("kgsl", kgslUsable = true))
    }

    @Test
    fun `an explicit software choice is honoured even on an Adreno phone`() {
        assertEquals(GpuMode.SOFTWARE, GpuModeRule.resolve("software", kgslUsable = true))
        assertEquals(GpuMode.SOFTWARE, GpuModeRule.resolve("software", kgslUsable = false))
    }

    @Test
    fun `whitespace around a stored value is ignored`() {
        assertEquals(GpuMode.SOFTWARE, GpuModeRule.resolve(" software\n", kgslUsable = true))
    }

    @Test
    fun `source records whether the user chose a specific mode`() {
        assertEquals(GpuModeRule.SOURCE_AUTO, GpuModeRule.source("auto"))
        assertEquals(GpuModeRule.SOURCE_AUTO, GpuModeRule.source(null))
        assertEquals(GpuModeRule.SOURCE_SETTING, GpuModeRule.source("kgsl"))
        assertEquals(GpuModeRule.SOURCE_SETTING, GpuModeRule.source("mali"))
        assertEquals(GpuModeRule.SOURCE_SETTING, GpuModeRule.source("software"))
    }

    @Test
    fun `the guest values are the lowercase names`() {
        assertEquals("kgsl", GpuMode.KGSL.value)
        assertEquals("software", GpuMode.SOFTWARE.value)
    }

    @Test
    fun `automatic refresh uses 60 Hz for Mali and software and 120 Hz for KGSL`() {
        assertEquals(60_000, GpuMode.SOFTWARE.refreshMhz(null))
        assertEquals(60_000, GpuMode.MALI.refreshMhz(null))
        assertEquals(120_000, GpuMode.KGSL.refreshMhz(null))
    }

    @Test
    fun `explicit refresh settings override the renderer defaults`() {
        for (mode in GpuMode.entries) {
            for (rate in listOf(60_000, 90_000, 120_000)) {
                assertEquals(rate, mode.refreshMhz(rate))
            }
        }
    }

    @Test
    fun `a readable and writable node is usable`() {
        val node = File(dir, "kgsl-3d0").apply { writeText("") }

        assertTrue(GpuModeRule.isKgslUsable(node))
    }

    @Test
    fun `a missing node is not usable`() {
        assertFalse(GpuModeRule.isKgslUsable(File(dir, "kgsl-3d0")))
    }

    @Test
    fun `the Mali probe requires both vendor files`() {
        val egl = File(dir, "libGLES_mali.so").apply { writeText("") }
        val vulkan = File(dir, "vulkan.mali.so")

        assertFalse(GpuModeRule.isMaliAvailable(egl, vulkan))
        assertTrue(vulkan.mkdir())
        assertFalse(GpuModeRule.isMaliAvailable(egl, vulkan))
        assertTrue(vulkan.delete())
        vulkan.writeText("")
        assertTrue(GpuModeRule.isMaliAvailable(egl, vulkan))
    }
}
