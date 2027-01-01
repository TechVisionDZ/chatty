package chatty.techvisiondz.com.core.util

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import java.time.Duration
import java.time.Instant
import java.time.OffsetDateTime

val ChattyJson: Json = Json { ignoreUnknownKeys = true; isLenient = true }

fun JsonObject.str(key: String): String = strOrNull(key).orEmpty()

fun JsonObject.strOrNull(key: String): String? {
    val element = this[key]
    if (element == null || element is JsonNull) return null
    return (element as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }
}

fun JsonObject.int(key: String): Int {
    val element = this[key] as? JsonPrimitive ?: return 0
    return element.intOrNull ?: element.contentOrNull?.toDoubleOrNull()?.toInt() ?: 0
}

fun JsonObject.long(key: String): Long {
    val element = this[key] as? JsonPrimitive ?: return 0L
    return element.contentOrNull?.toDoubleOrNull()?.toLong() ?: 0L
}

fun JsonObject.longOrNull(key: String): Long? {
    val element = this[key] as? JsonPrimitive ?: return null
    return element.contentOrNull?.toDoubleOrNull()?.toLong()
}

fun JsonObject.double(key: String): Double {
    val element = this[key] as? JsonPrimitive ?: return 0.0
    return element.contentOrNull?.toDoubleOrNull() ?: 0.0
}

fun JsonObject.bool(key: String): Boolean =
    (this[key] as? JsonPrimitive)?.let { it.booleanOrNull ?: it.contentOrNull?.toBooleanStrictOrNull() } ?: false

fun JsonObject.obj(key: String): JsonObject? = this[key] as? JsonObject

fun JsonObject.array(key: String): List<JsonObject> =
    (this[key] as? JsonArray)?.mapNotNull { it as? JsonObject }.orEmpty()

fun parseJsonArray(payload: String): List<JsonObject> {
    val element = runCatching { ChattyJson.parseToJsonElement(payload) }.getOrNull() ?: return emptyList()
    return when (element) {
        is JsonArray -> element.mapNotNull { it as? JsonObject }
        is JsonObject -> listOf(element)
        else -> emptyList()
    }
}

fun parseJsonObject(payload: String): JsonObject {
    val element = runCatching { ChattyJson.parseToJsonElement(payload) }.getOrNull() ?: return JsonObject(emptyMap())
    return (element as? JsonObject) ?: JsonObject(emptyMap())
}

fun parseScalarString(payload: String): String? {
    val element = runCatching { ChattyJson.parseToJsonElement(payload) }.getOrNull() ?: return null
    if (element is JsonNull) return null
    return (element as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() && it != "null" }
}

fun Throwable.userMessage(): String {
    val raw = message?.trim().orEmpty()
    if (raw.isBlank()) return "Something went wrong. Please try again."
    val lower = raw.lowercase()
    if (lower.contains("permission denied") || lower.contains("not authorized") ||
        lower.contains("jwt") || lower.contains("bearer") || lower.contains("token")
    ) {
        return "You do not have access to this information."
    }
    // PostgREST errors often embed a JSON body; extract the message field when present.
    val start = raw.indexOf('{')
    if (start >= 0) {
        val parsed = runCatching { ChattyJson.parseToJsonElement(raw.substring(start)).jsonObject }.getOrNull()
        val extracted = parsed?.strOrNull("message")
        if (!extracted.isNullOrBlank()) {
            val extractedLower = extracted.lowercase()
            if (extractedLower.contains("permission denied") || extractedLower.contains("not authorized") ||
                extractedLower.contains("jwt") || extractedLower.contains("bearer") || extractedLower.contains("token")
            ) {
                return "You do not have access to this information."
            }
            return extracted
        }
    }
    return "Something went wrong. Please try again."
}

fun formatCount(count: Int): String =
    when {
        count >= 1_000_000 -> String.format("%.1fM", count / 1_000_000.0)
        count >= 10_000 -> String.format("%.0fK", count / 1_000.0)
        count >= 1_000 -> String.format("%.1fK", count / 1_000.0)
        else -> count.toString()
    }

fun formatRelative(iso: String?): String {
    if (iso.isNullOrBlank()) return ""
    return runCatching {
        val instant = runCatching { OffsetDateTime.parse(iso).toInstant() }
            .getOrElse { Instant.parse(iso) }
        val diff = Duration.between(instant, Instant.now())
        val seconds = diff.seconds.coerceAtLeast(0)
        when {
            seconds < 60 -> "now"
            seconds < 3600 -> "${seconds / 60}m"
            seconds < 86400 -> "${seconds / 3600}h"
            seconds < 86400 * 7 -> "${seconds / 86400}d"
            else -> "${seconds / (86400 * 30)}mo".let { if (it == "0mo") "${seconds / 86400}d" else it }
        }
    }.getOrDefault("")
}

fun initials(name: String): String =
    name.trim().split(Regex("\\s+")).filter { it.isNotBlank() }.take(2)
        .joinToString("") { it.first().uppercase() }.ifBlank { "?" }

fun String.normalizeTag(): String = trim().removePrefix("#").lowercase().filter { it.isLetterOrDigit() || it == '_' }

/** Reads the Supabase Auth `session_id` claim from an access token (JWT). */
fun authSessionIdFromToken(accessToken: String?): String? {
    if (accessToken.isNullOrBlank()) return null
    return runCatching {
        val payload = accessToken.split(".").getOrNull(1) ?: return@runCatching null
        val decoded = String(java.util.Base64.getUrlDecoder().decode(payload))
        val obj = ChattyJson.parseToJsonElement(decoded) as? JsonObject ?: return@runCatching null
        obj.strOrNull("session_id")
    }.getOrNull()

}
