package com.phoshdroid.app.ime

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test

class ImeFocusDebounceTest {
    @Test
    fun `a transient focus loss cannot hide the keyboard`() {
        val shown = ImeFocusDebounce(true)
        val hiding = shown.observe(false, 100)
        assertEquals(300L, hiding.checkAtMs)
        assertEquals(shown, hiding.observe(true, 299))
    }

    @Test
    fun `a transient focus gain cannot show the keyboard`() {
        val hidden = ImeFocusDebounce(false)
        assertEquals(hidden, hidden.observe(true, 100).observe(false, 299))
    }

    @Test
    fun `repeated focus reports preserve the deadline and settle only once`() {
        val hidden = ImeFocusDebounce(false)
        val pending = hidden.observe(true, 100)
        assertEquals(pending, pending.observe(true, 299))
        val shown = pending.observe(true, 300)
        assertEquals(true, shown.settled)
        assertNull(shown.checkAtMs)
        assertEquals(shown, shown.observe(true, 301))
        assertEquals(hidden, shown.observe(false, 400).observe(false, 600))
    }

    @Test
    fun `the first report must settle before it can move the keyboard`() {
        val pending = ImeFocusDebounce().observe(false, 0)
        assertNull(pending.settled)
        assertEquals(200L, pending.checkAtMs)
        val focused = pending.observe(true, 150)
        assertEquals(350L, focused.checkAtMs)
        assertEquals(true, focused.observe(true, 350).settled)
    }
}
