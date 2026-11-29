package com.phoshdroid.app.ime

import android.os.FileObserver
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.io.File

/**
 * Watches the guest's three text-focus state files and reports one settled answer at a time.
 *
 * inotify, so an idle session costs nothing: a [FileObserver] on the runtime dir listens for
 * any state file's `CREATE`, `MODIFY`, `MOVED_TO`, `DELETE` and `MOVED_FROM` (the guest replaces
 * a file by rename, so the event that carries a real change is usually `MOVED_TO`, and a deleted
 * stale file reports `DELETE`), and [start] reads all three files once for the case where they
 * were written before the observer existed.
 *
 * The three files are independent producers — [FILE] comes from the Wayland text-input sensor,
 * [A11Y_FILE] from the AT-SPI watcher and [CURSOR_FILE] from the Hyprland cursor-shape plugin —
 * and [TextFocusState] combines them: any one holding a field means text focus. A read therefore
 * always reads all three, so a `0` in one can never mask a `1` in another.
 *
 * [ImeFocusDebounce] waits for the combined focus bit to settle. Updates to a source or content
 * hint can arrive during that wait without moving the deadline.
 *
 * [onFocus] runs on the main thread: it ends in `InputMethodManager` calls and view focus,
 * which belong there. [stop] is safe to call twice and is what the session's end does.
 */
class TextFocusWatcher(
    private val dir: File,
    private val onFocus: (TextFocusState) -> Unit,
) {
    private val handler = Handler(Looper.getMainLooper())
    private var observer: FileObserver? = null
    private var debounce = ImeFocusDebounce()

    private val read = Runnable { readFocus() }

    private fun readFocus() {
        val state = readState(dir)
        val previouslySettled = debounce.settled
        debounce = debounce.observe(state.field, SystemClock.uptimeMillis())
        handler.removeCallbacks(read)
        debounce.checkAtMs?.let { handler.postAtTime(read, it) }
        if (debounce.settled != previouslySettled) onFocus(state)
    }

    fun start() {
        stop()
        // The guest wipes nothing here (SessionPrep does, before the session); the directory
        // exists by now, but FileObserver refuses a path that does not.
        dir.mkdirs()
        handler.post(read)
        val watching =
            object : FileObserver(dir, CREATE or MODIFY or MOVED_TO or DELETE or MOVED_FROM) {
                override fun onEvent(
                    event: Int,
                    path: String?,
                ) {
                    if (path in FILES) {
                        val source = this
                        handler.post {
                            if (observer === source) readFocus()
                        }
                    }
                }
            }
        watching.startWatching()
        observer = watching
    }

    fun stop() {
        observer?.stopWatching()
        observer = null
        handler.removeCallbacks(read)
        debounce = ImeFocusDebounce()
    }

    companion object {
        /** The Wayland text-input sensor's state file inside the guest's runtime dir. */
        const val FILE = "omdroid-text-focus"

        /** The AT-SPI (accessibility bus) watcher's state file, same directory and format. */
        const val A11Y_FILE = "omdroid-text-focus-a11y"

        /** The Hyprland cursor-shape plugin's state file, same directory and format. */
        const val CURSOR_FILE = "omdroid-text-focus-cursor"

        private val FILES = setOf(FILE, A11Y_FILE, CURSOR_FILE)

        internal fun readState(dir: File): TextFocusState =
            TextFocusState(
                inputMethod = record(dir, FILE),
                accessibility = record(dir, A11Y_FILE),
                cursor = record(dir, CURSOR_FILE),
            )

        private fun record(
            dir: File,
            name: String,
        ): TextFocus =
            try {
                val file = File(dir, name)
                if (file.isFile) TextFocus.parse(file.readText()) else TextFocus.NONE
            } catch (e: Exception) {
                TextFocus.NONE
            }
    }
}
