package com.phoshdroid.app.ime

/** Advances only when the combined text-focus bit has been stable for [SETTLE_MS]. */
internal data class ImeFocusDebounce(
    val settled: Boolean? = null,
    private val pending: Boolean? = null,
    private val sinceMs: Long = 0,
) {
    val checkAtMs: Long?
        get() = pending?.let { sinceMs + SETTLE_MS }

    fun observe(
        focused: Boolean,
        nowMs: Long,
    ): ImeFocusDebounce =
        when {
            focused == settled -> ImeFocusDebounce(settled)
            focused != pending -> ImeFocusDebounce(settled, focused, nowMs)
            nowMs - sinceMs >= SETTLE_MS -> ImeFocusDebounce(focused)
            else -> this
        }

    companion object {
        const val SETTLE_MS = 200L
    }
}
