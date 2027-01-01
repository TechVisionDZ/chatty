package chatty.techvisiondz.com.feature.auth.domain.model

/** Redirect URLs used by Supabase Auth emails that open the Android app. */
object AuthDeepLinks {
    const val SCHEME = "chatty"
    const val HOST = "auth-callback"

    /** Redirect URL for sign-up / email confirmation links. */
    const val EMAIL_CONFIRM = "$SCHEME://$HOST/confirm"

    /** Redirect URL for password recovery links. */
    const val PASSWORD_RECOVERY = "$SCHEME://$HOST/recovery"
}

sealed interface AuthLinkKind {
    data object EmailConfirmation : AuthLinkKind
    data object PasswordRecovery : AuthLinkKind
    data object Unknown : AuthLinkKind
}

/**
 * Parsed Auth callback link. Supports PKCE (`?code=`) and implicit
 * (`#access_token=...&refresh_token=...`) callbacks.
 */
data class AuthDeepLink(
    val kind: AuthLinkKind,
    val code: String? = null,
    val accessToken: String? = null,
    val refreshToken: String? = null,
    val error: String? = null,
    val errorDescription: String? = null,
) {
    val hasCredentials: Boolean
        get() = !code.isNullOrBlank() || (!accessToken.isNullOrBlank() && !refreshToken.isNullOrBlank())

    companion object {
        /**
         * Returns null when [uri] is not a Chatty auth callback.
         * A link with the right scheme and host but no usable credentials is
         * returned with [hasCredentials] = false so the UI can explain the error.
         */
        fun parse(uri: String): AuthDeepLink? {
            val withoutScheme = uri.trim().substringBefore("#")
            val scheme = withoutScheme.substringBefore("://", "")
            if (!scheme.equals(AuthDeepLinks.SCHEME, ignoreCase = true)) return null
            val rest = withoutScheme.substringAfter("://", "")
            val hostAndPath = rest.substringBefore("?")
            val host = hostAndPath.substringBefore("/")
            if (!host.equals(AuthDeepLinks.HOST, ignoreCase = true)) return null
            val path = hostAndPath.substringAfter("/", "").lowercase()

            val query = parseParams(rest.substringAfter("?", ""))
            val fragment = parseParams(uri.substringAfter("#", ""))
            val all = fragment + query

            val typeParam = all["type"].orEmpty().lowercase()
            val kind = when {
                path.contains("recovery") || typeParam == "recovery" -> AuthLinkKind.PasswordRecovery
                path.contains("confirm") ||
                    typeParam == "signup" ||
                    typeParam == "email" ||
                    typeParam == "email_change" -> AuthLinkKind.EmailConfirmation
                query["code"] != null || fragment["access_token"] != null -> AuthLinkKind.EmailConfirmation
                else -> AuthLinkKind.Unknown
            }

            return AuthDeepLink(
                kind = kind,
                code = query["code"] ?: fragment["code"],
                accessToken = fragment["access_token"] ?: query["access_token"],
                refreshToken = fragment["refresh_token"] ?: query["refresh_token"],
                error = query["error"] ?: fragment["error"],
                errorDescription = query["error_description"] ?: fragment["error_description"],
            )
        }

        private fun parseParams(raw: String): Map<String, String> {
            if (raw.isBlank()) return emptyMap()
            return raw
                .split("&")
                .mapNotNull { part ->
                    if (part.isBlank()) return@mapNotNull null
                    val key = decode(part.substringBefore("=", ""))
                    val value = decode(part.substringAfter("=", ""))
                    if (key.isBlank()) null else key to value
                }
                .toMap()
        }

        private fun decode(value: String): String =
            runCatching {
                java.net.URLDecoder.decode(value, Charsets.UTF_8.name())
            }.getOrDefault(value)
    }
}
