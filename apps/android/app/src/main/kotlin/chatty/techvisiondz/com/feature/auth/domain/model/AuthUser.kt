package chatty.techvisiondz.com.feature.auth.domain.model

/** Domain model representing an authenticated user session in Android. */
data class AuthUser(
    val id: String,
    val email: String,
    val username: String,
    val displayName: String,
)
