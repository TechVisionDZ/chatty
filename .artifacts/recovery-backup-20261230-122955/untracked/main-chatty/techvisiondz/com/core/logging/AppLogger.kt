package chatty.techvisiondz.com.core.logging

import android.util.Log
import chatty.techvisiondz.com.BuildConfig

/**
 * Thin logging facade so log tags and levels stay consistent across features.
 *
 * Callers pass a stable feature tag (for example `"Home"`); the `GSN.` prefix is
 * applied here. Never log tokens, message bodies, or other user content.
 */
object AppLogger {
    private const val PREFIX = "GSN"

    fun debug(tag: String, message: String) {
        if (BuildConfig.DEBUG) {
            Log.d(logTag(tag), message)
        }
    }

    fun info(tag: String, message: String) {
        Log.i(logTag(tag), message)
    }

    fun warn(tag: String, message: String) {
        Log.w(logTag(tag), message)
    }

    fun error(tag: String, message: String, throwable: Throwable? = null) {
        Log.e(logTag(tag), message, throwable)
    }

    private fun logTag(tag: String): String = "$PREFIX.$tag"
}
