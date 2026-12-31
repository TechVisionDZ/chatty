package chatty.techvisiondz.com.core.util

import chatty.techvisiondz.com.core.model.SocialLink
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import java.net.URI

/** Shared parsing, validation and normalization rules for profile social links. */
object SocialLinks {
    const val MAX_LINKS = 10
    const val MAX_PLATFORM_LENGTH = 40
    const val MAX_URL_LENGTH = 500

    val SUGGESTIONS = listOf(
        "Facebook", "X", "Instagram", "LinkedIn", "YouTube", "TikTok", "Telegram", "GitHub", "Website",
    )

    private val LEGACY_LABELS = mapOf(
        "facebook" to "Facebook",
        "x" to "X",
        "twitter" to "Twitter",
        "instagram" to "Instagram",
        "linkedin" to "LinkedIn",
        "youtube" to "YouTube",
        "tiktok" to "TikTok",
        "telegram" to "Telegram",
        "github" to "GitHub",
        "website" to "Website",
    )

    private val SCHEME_PATTERN = Regex("^[a-zA-Z][a-zA-Z0-9+.-]*:")

    data class UrlResult(val url: String? = null, val error: String? = null) {
        val ok: Boolean get() = url != null
    }

    /** Normalizes one URL. Only http and https links are allowed. */
    fun normalizeUrl(raw: String): UrlResult {
        val value = raw.trim()
        if (value.isEmpty()) return UrlResult(error = "Social link URL is required.")
        if (value.length > MAX_URL_LENGTH) return UrlResult(error = "Social link URL is too long.")
        if (value.any { it.isWhitespace() }) return UrlResult(error = "Social link URL must not contain spaces.")

        val candidate = if (SCHEME_PATTERN.containsMatchIn(value)) value else "https://$value"
        val uri = runCatching { URI(candidate) }.getOrNull() ?: return UrlResult(error = "Social link URL is invalid.")
        val scheme = uri.scheme?.lowercase()
        if (scheme != "http" && scheme != "https") {
            return UrlResult(error = "Social links must use http or https URLs.")
        }
        val host = uri.host?.lowercase()
        if (host.isNullOrBlank()) return UrlResult(error = "Social link URL is invalid.")

        val path = uri.rawPath?.takeIf { it.isNotEmpty() } ?: "/"
        val normalized = buildString {
            append(scheme).append("://")
            if (!uri.rawUserInfo.isNullOrBlank()) append(uri.rawUserInfo).append('@')
            append(host)
            if (uri.port != -1) append(':').append(uri.port)
            append(path)
            uri.rawQuery?.let { append('?').append(it) }
            uri.rawFragment?.let { append('#').append(it) }
        }
        return UrlResult(url = normalized)
    }

    /** Reads both the canonical array format and the legacy platform-to-URL object. */
    fun parse(raw: JsonElement?): List<SocialLink> {
        val links = mutableListOf<SocialLink>()
        fun add(platform: String, url: String) {
            if (links.size >= MAX_LINKS) return
            val name = platform.trim().replace(Regex("\\s+"), " ")
            if (name.isEmpty() || name.length > MAX_PLATFORM_LENGTH) return
            val normalized = normalizeUrl(url)
            if (normalized.url == null) return
            links += SocialLink(platform = name, url = normalized.url)
        }

        when (raw) {
            is JsonArray -> raw.forEach { element ->
                val obj = element as? JsonObject ?: return@forEach
                val platform = (obj["platform"] as? JsonPrimitive)?.contentOrNull
                val url = (obj["url"] as? JsonPrimitive)?.contentOrNull
                if (platform != null && url != null) add(platform, url)
            }
            is JsonObject -> raw.forEach { (key, value) ->
                val url = (value as? JsonPrimitive)?.contentOrNull ?: return@forEach
                add(legacyPlatformLabel(key), url)
            }
            else -> Unit
        }
        return links
    }

    /** Validates editor rows. Fully empty rows are ignored. */
    fun validate(input: List<SocialLink>): Pair<List<SocialLink>, String?> {
        val links = mutableListOf<SocialLink>()
        for (link in input) {
            val platform = link.platform.trim().replace(Regex("\\s+"), " ")
            val url = link.url.trim()
            if (platform.isEmpty() && url.isEmpty()) continue
            if (platform.isEmpty()) {
                return emptyList<SocialLink>() to "Each social link needs a platform name."
            }
            if (platform.length > MAX_PLATFORM_LENGTH) {
                return emptyList<SocialLink>() to "Platform name must be 40 characters or fewer."
            }
            val normalized = normalizeUrl(url)
            if (normalized.url == null) {
                return emptyList<SocialLink>() to "$platform: ${normalized.error}"
            }
            links += SocialLink(platform = platform, url = normalized.url)
        }
        if (links.size > MAX_LINKS) {
            return emptyList<SocialLink>() to "You can add up to $MAX_LINKS social links."
        }
        return links to null
    }

    private fun legacyPlatformLabel(key: String): String {
        val lower = key.trim().lowercase()
        LEGACY_LABELS[lower]?.let { return it }
        return lower
            .replace(Regex("[_-]+"), " ")
            .split(Regex("\\s+"))
            .filter { it.isNotBlank() }
            .joinToString(" ") { word -> word.replaceFirstChar { it.uppercase() } }
    }
}
