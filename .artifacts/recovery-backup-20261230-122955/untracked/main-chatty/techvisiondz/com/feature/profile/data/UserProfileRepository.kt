package chatty.techvisiondz.com.feature.profile.data

import chatty.techvisiondz.com.core.network.SupabaseClientInstance
import chatty.techvisiondz.com.feature.profile.domain.model.UserProfile
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.query.Columns
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** Reads the signed-in user's profile from the `chatty.profiles` table. */
class UserProfileRepository {
    suspend fun fetchProfile(userId: String): UserProfile {
        val result =
            SupabaseClientInstance.client.postgrest
                .from("chatty", "profiles")
                .select(
                    columns =
                        Columns.raw(
                            "id, username, display_name, bio, avatar_url, cover_url, is_private, " +
                                "followers_count, following_count",
                        ),
                ) {
                    filter { eq("id", userId) }
                }
        return parseProfile(result.data, userId)
    }
}

internal fun parseProfile(payload: String, expectedUserId: String): UserProfile {
    val rows =
        runCatching { Json.parseToJsonElement(payload).jsonArray }
            .getOrElse { throw IllegalStateException("Unexpected profile response") }
    val row: JsonObject =
        rows.firstOrNull()?.jsonObject
            ?: throw IllegalStateException("Profile not found for $expectedUserId")
    return row.toUserProfile(expectedUserId)
}

private fun JsonObject.toUserProfile(fallbackId: String): UserProfile =
    UserProfile(
        id = this["id"]?.jsonPrimitive?.contentOrNull ?: fallbackId,
        username = this["username"]?.jsonPrimitive?.contentOrNull.orEmpty(),
        displayName =
            this["display_name"]?.jsonPrimitive?.contentOrNull
                ?: this["username"]?.jsonPrimitive?.contentOrNull.orEmpty(),
        bio = this["bio"]?.jsonPrimitive?.contentOrNull,
        avatarUrl = this["avatar_url"]?.jsonPrimitive?.contentOrNull,
        coverUrl = this["cover_url"]?.jsonPrimitive?.contentOrNull,
        isPrivate = this["is_private"]?.jsonPrimitive?.booleanOrNull ?: false,
        followersCount = this["followers_count"]?.jsonPrimitive?.intOrNull ?: 0,
        followingCount = this["following_count"]?.jsonPrimitive?.intOrNull ?: 0,
    )
