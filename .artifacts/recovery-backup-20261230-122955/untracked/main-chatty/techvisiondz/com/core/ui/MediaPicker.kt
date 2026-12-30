package chatty.techvisiondz.com.core.ui

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import java.io.ByteArrayOutputStream

data class PickedFile(
    val bytes: ByteArray,
    val mime: String,
    val name: String,
)

fun extensionForMime(mime: String): String =
    when {
        mime == "image/jpeg" -> "jpg"
        mime == "image/png" -> "png"
        mime == "image/webp" -> "webp"
        mime == "image/gif" -> "gif"
        mime == "video/mp4" -> "mp4"
        mime == "video/webm" -> "webm"
        mime == "video/quicktime" -> "mov"
        mime == "application/pdf" -> "pdf"
        mime == "text/plain" -> "txt"
        mime == "application/zip" -> "zip"
        else -> "bin"
    }

fun Context.readPickedFile(uri: Uri): PickedFile? {
    return runCatching {
        val mime = contentResolver.getType(uri) ?: "application/octet-stream"
        val bytes = contentResolver.openInputStream(uri)?.use { input ->
            val out = ByteArrayOutputStream()
            input.copyTo(out)
            out.toByteArray()
        } ?: return null
        val name = queryDisplayName(uri) ?: (uri.lastPathSegment?.substringAfterLast('/') ?: "upload")
        PickedFile(bytes = bytes, mime = mime, name = name)
    }.getOrNull()
}

private fun Context.queryDisplayName(uri: Uri): String? {
    return runCatching {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        }
    }.getOrNull()
}
