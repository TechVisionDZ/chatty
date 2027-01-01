package chatty.techvisiondz.com.core.util

/** Validation helpers shared by the Android multi-step registration flow. */

data class RegistrationForm(
    val firstName: String = "",
    val lastName: String = "",
    val username: String = "",
    val age: String = "",
    val gender: String = "",
    val phoneNumber: String = "",
    val country: String = "",
    val email: String = "",
    val password: String = "",
    val confirmPassword: String = "",
)

val GenderOptions: List<Pair<String, String>> = listOf(
    "male" to "Male",
    "female" to "Female",
    "other" to "Other",
    "prefer_not_to_say" to "Prefer not to say",
)

val RegistrationStepTitles: List<String> = listOf(
    "Personal information",
    "Demographics",
    "Contact information",
    "Account credentials",
    "Review",
)

/** Normalizes an international phone number to E.164, or null when invalid. */
fun normalizePhoneNumber(raw: String): String? {
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) return null
    var digits = trimmed.replace(Regex("[\\s().-]"), "")
    if (digits.startsWith("00")) digits = "+" + digits.drop(2)
    if (!digits.startsWith("+")) digits = "+$digits"
    return if (Regex("^\\+[1-9][0-9]{6,14}$").matches(digits)) digits else null
}

fun validateRegistrationStep(step: Int, form: RegistrationForm): String? {
    return when (step) {
        0 -> {
            val first = form.firstName.trim()
            val last = form.lastName.trim()
            when {
                first.isEmpty() -> "First name is required."
                first.length > 60 -> "First name is too long."
                last.isEmpty() -> "Last name is required."
                last.length > 60 -> "Last name is too long."
                !Regex("^[a-zA-Z0-9_]{3,30}$").matches(form.username.trim()) ->
                    "Username must be 3–30 characters: letters, numbers and underscore only."
                else -> null
            }
        }
        1 -> {
            val ageDigits = form.age.trim()
            if (!Regex("^[0-9]{1,3}$").matches(ageDigits)) {
                "Enter your age as a number."
            } else {
                val age = ageDigits.toInt()
                when {
                    age < 13 || age > 120 -> "You must be at least 13 years old to use Chatty."
                    GenderOptions.none { it.first == form.gender } -> "Select a gender option."
                    else -> null
                }
            }
        }
        2 -> {
            when {
                normalizePhoneNumber(form.phoneNumber) == null ->
                    "Enter a valid international phone number, for example +213555123456."
                form.country.trim().isEmpty() -> "Country is required."
                form.country.trim().length > 80 -> "Country name is too long."
                else -> null
            }
        }
        3 -> {
            val email = form.email.trim()
            when {
                !Regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$").matches(email) ->
                    "Enter a valid email address."
                form.password.length < 8 -> "Password must be at least 8 characters."
                form.password != form.confirmPassword -> "Passwords do not match."
                else -> null
            }
        }
        else -> null
    }
}
