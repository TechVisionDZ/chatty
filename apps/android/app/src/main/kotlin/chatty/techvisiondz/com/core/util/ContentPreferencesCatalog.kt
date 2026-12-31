package chatty.techvisiondz.com.core.util

data class PreferenceOption(val key: String, val label: String)
data class FilterStrengthOption(val key: String, val label: String, val description: String)

/** Shared option catalog. Keys match the server validation in migration 22. */
object ContentPreferencesCatalog {
    val interestOptions: List<PreferenceOption> = listOf(
        PreferenceOption("technology", "Technology"),
        PreferenceOption("ai", "Artificial Intelligence"),
        PreferenceOption("programming", "Programming"),
        PreferenceOption("science", "Science"),
        PreferenceOption("education", "Education"),
        PreferenceOption("business", "Business"),
        PreferenceOption("entrepreneurship", "Entrepreneurship"),
        PreferenceOption("gaming", "Gaming"),
        PreferenceOption("sports", "Sports"),
        PreferenceOption("health", "Health and Wellness"),
        PreferenceOption("culture", "Culture"),
        PreferenceOption("news", "News"),
        PreferenceOption("photography", "Photography"),
        PreferenceOption("design", "Design"),
        PreferenceOption("entertainment", "Entertainment"),
        PreferenceOption("travel", "Travel"),
        PreferenceOption("personal_development", "Personal Development"),
        PreferenceOption("lifestyle", "Lifestyle"),
    )

    val hiddenCategoryOptions: List<PreferenceOption> = listOf(
        PreferenceOption("immoral", "Immoral or unethical"),
        PreferenceOption("inappropriate", "Inappropriate"),
        PreferenceOption("offensive", "Offensive"),
        PreferenceOption("explicit", "Explicit or sexually suggestive"),
        PreferenceOption("violent", "Violent or disturbing"),
        PreferenceOption("abusive", "Abusive or harassing"),
        PreferenceOption("spam", "Spam or misleading"),
        PreferenceOption("low_quality", "Low-quality or repetitive"),
        PreferenceOption("unrelated", "Unrelated to my interests"),
    )

    val filterStrengthOptions: List<FilterStrengthOption> = listOf(
        FilterStrengthOption("off", "Off", "No personal filtering. Safety rules still apply."),
        FilterStrengthOption("low", "Light", "Only clear moderation signals are filtered."),
        FilterStrengthOption("medium", "Balanced", "Combine moderation, reports and content signals."),
        FilterStrengthOption("high", "Strong", "Also reduce borderline and reported content."),
    )

    val feedbackLabels: Map<String, String> = mapOf(
        "not_interested" to "Not interested",
        "show_less" to "Show less like this",
        "hide_post" to "Hidden post",
        "hide_author" to "Hidden account",
        "hide_topic" to "Hidden topic",
    )

    const val MAX_CUSTOM_INTERESTS = 20
    const val MAX_CUSTOM_INTEREST_LENGTH = 40

    /** Mirrors the database validation in update_content_preferences. */
    fun validateCustomInterest(raw: String): Pair<String, String?> {
        val value = raw.trim()
        if (value.isEmpty()) return value to "Enter an interest name."
        if (value.length > MAX_CUSTOM_INTEREST_LENGTH) {
            return value to "Use at most $MAX_CUSTOM_INTEREST_LENGTH characters."
        }
        if (value.any { it in "<>{}\"\\" } || value.any { it.code < 32 || it.code == 127 }) {
            return value to "Remove unsupported characters."
        }
        return value to null
    }

    fun normalizeTopic(raw: String): String =
        raw.trim().lowercase().replace(Regex("[^a-z0-9_\\u0600-\\u06ff]+"), "_")
            .trim('_').take(40)
}
