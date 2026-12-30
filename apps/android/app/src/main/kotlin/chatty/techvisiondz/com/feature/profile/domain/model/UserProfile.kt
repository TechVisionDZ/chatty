package chatty.techvisiondz.com.feature.profile.domain.model

/** Domain model representing a Chatty user profile. */
data class UserProfile(
    val id: String,
    val username: String,
    val displayName: String,
    val bio: String?,
    val avatarUrl: String?,
    val coverUrl: String?,
    val isPrivate: Boolean,
    val followersCount: Int,
    val followingCount: Int,
)
