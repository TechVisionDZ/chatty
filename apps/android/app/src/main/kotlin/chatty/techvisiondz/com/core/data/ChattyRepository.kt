package chatty.techvisiondz.com.core.data

import chatty.techvisiondz.com.core.model.ActiveSession
import chatty.techvisiondz.com.core.model.Author
import chatty.techvisiondz.com.core.model.BlockedOrMutedUser
import chatty.techvisiondz.com.core.model.Comment
import chatty.techvisiondz.com.core.model.Community
import chatty.techvisiondz.com.core.model.CommunityInvitation
import chatty.techvisiondz.com.core.model.CommunityMember
import chatty.techvisiondz.com.core.model.FriendRequestRow
import chatty.techvisiondz.com.core.model.JobApplication
import chatty.techvisiondz.com.core.model.JobListing
import chatty.techvisiondz.com.core.model.MarketplaceListing
import chatty.techvisiondz.com.core.model.MarketplaceMedia
import chatty.techvisiondz.com.core.model.ShortComment
import chatty.techvisiondz.com.core.model.ShortItem
import chatty.techvisiondz.com.core.model.SocialUser
import chatty.techvisiondz.com.core.model.ContentFeedbackRecord
import chatty.techvisiondz.com.core.model.ContentPreferences
import chatty.techvisiondz.com.core.model.ConversationItem
import chatty.techvisiondz.com.core.model.FollowListUser
import chatty.techvisiondz.com.core.model.FollowRequest
import chatty.techvisiondz.com.core.model.Member
import chatty.techvisiondz.com.core.model.Message
import chatty.techvisiondz.com.core.model.MessageReaction
import chatty.techvisiondz.com.core.model.ModerationReport
import chatty.techvisiondz.com.core.model.NotificationItem
import chatty.techvisiondz.com.core.model.PollOption
import chatty.techvisiondz.com.core.model.PageMember
import chatty.techvisiondz.com.core.model.PageSummary
import chatty.techvisiondz.com.core.model.Post
import chatty.techvisiondz.com.core.model.PostMedia
import chatty.techvisiondz.com.core.model.PostReactionSummary
import chatty.techvisiondz.com.core.model.RevealedAuthor
import chatty.techvisiondz.com.core.model.ProfileDetail
import chatty.techvisiondz.com.core.model.RecommendedAccount
import chatty.techvisiondz.com.core.model.RecommendedGroup
import chatty.techvisiondz.com.core.model.RecommendedPage
import chatty.techvisiondz.com.core.model.SearchUserRow
import chatty.techvisiondz.com.core.model.SocialLink
import chatty.techvisiondz.com.core.model.Story
import chatty.techvisiondz.com.core.model.SuggestedUser
import chatty.techvisiondz.com.core.model.TrendingTag
import chatty.techvisiondz.com.core.model.UploadedMedia
import chatty.techvisiondz.com.core.model.HashtagOverview
import chatty.techvisiondz.com.core.model.UserPresenceStatus
import chatty.techvisiondz.com.core.model.VerificationEvent
import chatty.techvisiondz.com.core.util.parseJsonObject
import chatty.techvisiondz.com.core.model.UserPreferences
import chatty.techvisiondz.com.core.network.SupabaseClientInstance
import chatty.techvisiondz.com.core.util.ChattyJson
import chatty.techvisiondz.com.core.util.*
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import io.github.jan.supabase.postgrest.query.PostgrestRequestBuilder
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.contentType
import io.ktor.http.isSuccess
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.time.Instant
import java.util.UUID

/**
 * Single data-access layer for the Android client.
 *
 * Every operation maps directly to the existing `chatty` schema tables, RPCs and Storage buckets.
 * Responses are parsed from raw PostgREST JSON so no duplicate schema mirror is required.
 */
private const val PROFILE_PUBLIC_COLUMNS =
    "id, username, display_name, bio, avatar_url, cover_url, is_private, followers_count, " +
        "following_count, website, verified, created_at, updated_at, is_vip, vip_title"

class ChattyRepository {
    private val postgrest get() = SupabaseClientInstance.client.postgrest

    private suspend fun select(
        table: String,
        block: PostgrestRequestBuilder.() -> Unit = {},
    ): List<JsonObject> {
        val result = postgrest.from("chatty", table).select(Columns.raw("*")) { block() }
        return parseJsonArray(result.data)
    }

    private suspend fun rpc(name: String, params: JsonObject = buildJsonObject { }): String {
        val result = postgrest.rpc(name, params)
        return result.data
    }

    private suspend fun rpcArray(name: String, params: JsonObject = buildJsonObject { }): List<JsonObject> =
        parseJsonArray(rpc(name, params))

    private suspend fun rpcScalar(name: String, params: JsonObject = buildJsonObject { }): String? =
        parseScalarString(rpc(name, params))

    /**
     * Only public profile columns are granted to signed-in clients by RLS column
     * privileges. Never use `select *` on chatty.profiles: PostgREST returns
     * "permission denied", which hides every author/seller/employer name.
     */
    private suspend fun selectProfiles(ids: Collection<String>): List<JsonObject> {
        if (ids.isEmpty()) return emptyList()
        val result = postgrest.from("chatty", "profiles")
            .select(Columns.raw(PROFILE_PUBLIC_COLUMNS)) {
                filter { isIn("id", ids.toList()) }
            }
        return parseJsonArray(result.data)
    }

    private suspend fun fetchProfileRow(userId: String): JsonObject? {
        val result = postgrest.from("chatty", "profiles")
            .select(Columns.raw(PROFILE_PUBLIC_COLUMNS)) {
                filter { eq("id", userId) }
                limit(1)
            }
        return parseJsonArray(result.data).firstOrNull()
    }

    // ---------------------------------------------------------------------
    // Profiles and storage
    // ---------------------------------------------------------------------

    suspend fun fetchProfile(userId: String): ProfileDetail? {
        val result = postgrest.from("chatty", "profiles").select(Columns.raw("id, username, display_name, bio, avatar_url, cover_url, is_private, followers_count, following_count, website, verified, created_at, updated_at, is_vip, vip_title")) {
            filter { eq("id", userId) }
            limit(1)
        }
        val row = parseJsonArray(result.data).firstOrNull() ?: return null
        val linkRows = runCatching {
            rpcArray("get_profile_social_links", buildJsonObject { put("p_user_id", userId) })
        }.getOrDefault(emptyList())
        val links = SocialLinks.parse(linkRows.firstOrNull()?.get("social_links"))
        return row.toProfileDetail(links)
    }

    suspend fun fetchMyProfile(): ProfileDetail? {
        val rows = rpcArray("get_my_profile")
        return rows.firstOrNull()?.toProfileDetail()
    }

    suspend fun updateProfile(
        userId: String,
        displayName: String? = null,
        bio: String? = null,
        website: String? = null,
        location: String? = null,
        locationVisible: Boolean? = null,
        isPrivate: Boolean? = null,
        avatarUrl: String? = null,
        coverUrl: String? = null,
        socialLinks: List<SocialLink>? = null,
    ) {
        postgrest.from("chatty", "profiles").update(
            buildJsonObject {
                if (displayName != null) put("display_name", displayName)
                if (bio != null) put("bio", bio)
                if (website != null) put("website", website)
                if (location != null) put("location", location)
                if (locationVisible != null) put("location_visible", locationVisible)
                if (isPrivate != null) put("is_private", isPrivate)
                if (avatarUrl != null) put("avatar_url", avatarUrl)
                if (coverUrl != null) put("cover_url", coverUrl)
                if (socialLinks != null) {
                    put("social_links", buildJsonArray {
                        socialLinks.forEach { link ->
                            add(buildJsonObject {
                                put("platform", link.platform)
                                put("url", link.url)
                            })
                        }
                    })
                }
            },
        ) {
            filter { eq("id", userId) }
        }
    }

    suspend fun fetchMyRoles(userId: String): Set<String> =
        select("user_roles") { filter { eq("user_id", userId) } }.map { it.str("role") }.toSet()

    suspend fun uploadPublicMedia(
        bucket: String,
        userId: String,
        bytes: ByteArray,
        mime: String,
        extension: String,
    ): UploadedMedia {
        val path = "$userId/${bucket}-${UUID.randomUUID()}.${extension.ifBlank { "bin" }}"
        val response = SupabaseClientInstance.httpClient.post(
            "${SupabaseClientInstance.supabaseUrl}/storage/v1/object/$bucket/$path",
        ) {
            header("apikey", SupabaseClientInstance.supabaseKey)
            header("Authorization", "Bearer ${SupabaseClientInstance.accessToken()}")
            contentType(ContentType.parse(mime.ifBlank { "application/octet-stream" }))
            setBody(bytes)
        }
        if (!response.status.isSuccess()) {
            throw IllegalStateException("Upload failed (${response.status.value}): ${response.bodyAsText().take(200)}")
        }
        return UploadedMedia(
            storagePath = path,
            url = "${SupabaseClientInstance.supabaseUrl}/storage/v1/object/public/$bucket/$path",
        )
    }

    private suspend fun uploadPrivateAttachment(
        userId: String,
        conversationId: String,
        name: String,
        bytes: ByteArray,
        mime: String,
    ): String {
        val safeName = name.replace(Regex("[^A-Za-z0-9._-]"), "_").takeLast(80).ifBlank { "attachment" }
        val path = "$userId/$conversationId/${UUID.randomUUID()}-$safeName"
        val response = SupabaseClientInstance.httpClient.post(
            "${SupabaseClientInstance.supabaseUrl}/storage/v1/object/message-media/$path",
        ) {
            header("apikey", SupabaseClientInstance.supabaseKey)
            header("Authorization", "Bearer ${SupabaseClientInstance.accessToken()}")
            contentType(ContentType.parse(mime.ifBlank { "application/octet-stream" }))
            setBody(bytes)
        }
        if (!response.status.isSuccess()) {
            throw IllegalStateException("Upload failed (${response.status.value}): ${response.bodyAsText().take(200)}")
        }
        return path
    }

    suspend fun resolveAttachmentUrl(path: String): String? {
        if (path.startsWith("http://") || path.startsWith("https://")) return path
        val response = SupabaseClientInstance.httpClient.post(
            "${SupabaseClientInstance.supabaseUrl}/storage/v1/object/sign/message-media/$path",
        ) {
            header("apikey", SupabaseClientInstance.supabaseKey)
            header("Authorization", "Bearer ${SupabaseClientInstance.accessToken()}")
            contentType(ContentType.Application.Json)
            setBody("{\"expiresIn\":3600}")
        }
        if (!response.status.isSuccess()) return null
        val signed = parseJsonArray(response.bodyAsText()).firstOrNull()?.strOrNull("signedURL") ?: return null
        return "${SupabaseClientInstance.supabaseUrl}/storage/v1$signed"
    }

    // ---------------------------------------------------------------------
    // Feed, posts and interactions
    // ---------------------------------------------------------------------

    private suspend fun fetchAuthorMap(ids: Set<String>): Map<String, Author> {
        if (ids.isEmpty()) return emptyMap()
        val rows = selectProfiles(ids)
        return rows.associate { row ->
            row.str("id") to Author(
                id = row.str("id"),
                username = row.str("username"),
                displayName = row.strOrNull("display_name") ?: row.str("username"),
                avatarUrl = row.strOrNull("avatar_url"),
                verified = row.bool("verified"),
                isPrivate = row.bool("is_private"),
                isVip = row.bool("is_vip"),
                vipTitle = row.strOrNull("vip_title"),
            )
        }
    }

    suspend fun fetchFeed(
        viewerId: String?,
        communityId: String? = null,
        authorId: String? = null,
        limit: Int = 40,
        offset: Int = 0,
    ): List<Post> {
        val params = buildJsonObject {
            put("p_limit", limit)
            put("p_offset", offset)
            if (communityId != null) put("p_community_id", communityId)
            if (authorId != null) put("p_author_id", authorId)
            put("p_archived", false)
            put("p_include_hidden", false)
        }
        val rows = rpcArray("get_posts", params)
        return hydratePosts(rows, viewerId, includeNested = true)
    }

    // ---------------------------------------------------------------------
    // Personalized recommendations and content preferences (shared with Web)
    // ---------------------------------------------------------------------

    private fun stringList(row: JsonObject, key: String): List<String> =
        (row[key] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content } ?: emptyList()

    private fun parseContentPreferences(row: JsonObject, fallbackUserId: String): ContentPreferences =
        ContentPreferences(
            userId = row.strOrNull("user_id") ?: fallbackUserId,
            interests = stringList(row, "interests"),
            customInterests = stringList(row, "custom_interests"),
            preferEducational = row["prefer_educational"]?.jsonPrimitive?.booleanOrNull ?: true,
            preferInformative = row["prefer_informative"]?.jsonPrimitive?.booleanOrNull ?: true,
            preferTechScience = row["prefer_tech_science"]?.jsonPrimitive?.booleanOrNull ?: false,
            preferFollowedSources = row["prefer_followed_sources"]?.jsonPrimitive?.booleanOrNull ?: true,
            discoverNewCreators = row["discover_new_creators"]?.jsonPrimitive?.booleanOrNull ?: true,
            preferDiversity = row["prefer_diversity"]?.jsonPrimitive?.booleanOrNull ?: true,
            filterStrength = row.strOrNull("filter_strength") ?: "medium",
            hiddenCategories = stringList(row, "hidden_categories"),
            showExplanations = row["show_explanations"]?.jsonPrimitive?.booleanOrNull ?: true,
        )

    suspend fun fetchContentPreferences(userId: String): ContentPreferences {
        val row = rpcArray("get_my_content_preferences").firstOrNull()
            ?: return ContentPreferences(userId)
        return parseContentPreferences(row, userId)
    }

    suspend fun saveContentPreferences(userId: String, payload: JsonObject): ContentPreferences {
        val row = rpcArray("update_content_preferences", buildJsonObject { put("p_payload", payload) }).firstOrNull()
            ?: throw IllegalStateException("Content preferences were not saved.")
        return parseContentPreferences(row, userId)
    }

    suspend fun fetchRecommendedPosts(
        viewerId: String?,
        mode: String = "home",
        limit: Int = 20,
        offset: Int = 0,
    ): List<Post> {
        val rows = rpcArray(
            "get_recommended_posts",
            buildJsonObject {
                put("p_mode", mode)
                put("p_limit", limit)
                put("p_offset", offset)
            },
        )
        val hydrated = hydratePosts(rows, viewerId, includeNested = true)
        val meta = rows.associate { row ->
            row.str("id") to Pair(
                row.strOrNull("recommendation_reason"),
                stringList(row, "recommendation_topics"),
            )
        }
        return hydrated.map { post ->
            val entry = meta[post.id]
            post.copy(
                recommendationReason = entry?.first,
                recommendationTopics = entry?.second ?: emptyList(),
            )
        }
    }

    suspend fun fetchRecommendedPages(limit: Int = 6, offset: Int = 0): List<RecommendedPage> =
        rpcArray(
            "get_recommended_pages",
            buildJsonObject { put("p_limit", limit); put("p_offset", offset) },
        ).map {
            RecommendedPage(
                id = it.str("id"),
                name = it.str("name"),
                username = it.str("username"),
                description = it.strOrNull("description"),
                avatarUrl = it.strOrNull("avatar_url"),
                category = it.strOrNull("category"),
                followersCount = it.int("followers_count"),
                reason = it.strOrNull("recommendation_reason") ?: "Suggested Page to explore",
            )
        }

    suspend fun fetchRecommendedGroups(limit: Int = 6, offset: Int = 0): List<RecommendedGroup> =
        rpcArray(
            "get_recommended_groups",
            buildJsonObject { put("p_limit", limit); put("p_offset", offset) },
        ).map {
            RecommendedGroup(
                id = it.str("id"),
                name = it.str("name"),
                slug = it.str("slug"),
                description = it.strOrNull("description"),
                avatarUrl = it.strOrNull("avatar_url"),
                membersCount = it.int("members_count"),
                reason = it.strOrNull("recommendation_reason") ?: "Suggested Group to explore",
            )
        }

    suspend fun fetchRecommendedAccounts(limit: Int = 6, offset: Int = 0): List<RecommendedAccount> =
        rpcArray(
            "get_recommended_accounts",
            buildJsonObject { put("p_limit", limit); put("p_offset", offset) },
        ).map {
            RecommendedAccount(
                id = it.str("id"),
                username = it.str("username"),
                displayName = it.strOrNull("display_name") ?: it.str("username"),
                bio = it.strOrNull("bio"),
                avatarUrl = it.strOrNull("avatar_url"),
                verified = it.bool("verified"),
                followersCount = it.int("followers_count"),
                mutualCount = it.int("mutual_count"),
                reason = it.strOrNull("recommendation_reason") ?: "New account to discover",
            )
        }

    suspend fun recordContentFeedback(
        feedback: String,
        postId: String? = null,
        authorId: String? = null,
        topic: String? = null,
    ) {
        rpc(
            "record_content_feedback",
            buildJsonObject {
                if (postId != null) put("p_post_id", postId)
                if (authorId != null) put("p_author_id", authorId)
                if (topic != null) put("p_topic", topic)
                put("p_feedback", feedback)
            },
        )
    }

    suspend fun fetchHiddenContent(limit: Int = 100): List<ContentFeedbackRecord> =
        rpcArray("get_my_content_feedback", buildJsonObject { put("p_limit", limit) }).map {
            ContentFeedbackRecord(
                id = it.str("id"),
                feedback = it.str("feedback"),
                postId = it.strOrNull("post_id"),
                authorId = it.strOrNull("author_id"),
                topic = it.strOrNull("topic"),
                createdAt = it.str("created_at"),
                authorUsername = it.strOrNull("author_username"),
                authorDisplayName = it.strOrNull("author_display_name"),
                authorAvatarUrl = it.strOrNull("author_avatar_url"),
                postPreview = it.strOrNull("post_preview"),
            )
        }

    suspend fun deleteContentFeedback(feedbackId: String) {
        rpc("delete_content_feedback", buildJsonObject { put("p_feedback_id", feedbackId) })
    }

    suspend fun fetchPagePosts(viewerId: String?, pageId: String, limit: Int = 20, offset: Int = 0): List<Post> {
        val rows = rpcArray(
            "get_page_posts",
            buildJsonObject {
                put("p_page_id", pageId)
                put("p_limit", limit)
                put("p_offset", offset)
            },
        )
        return hydratePosts(rows, viewerId, includeNested = false)
    }

    suspend fun createPagePost(
        pageId: String,
        content: String,
        media: List<UploadedMedia> = emptyList(),
        mediaTypes: List<String> = emptyList(),
    ): String {
        val params = buildJsonObject {
            put("p_page_id", pageId)
            put("p_content", content)
            put(
                "p_media",
                buildJsonArray {
                    media.forEachIndexed { index, item ->
                        add(
                            buildJsonObject {
                                put("type", mediaTypes.getOrElse(index) { "image" })
                                put("storage_path", item.storagePath)
                                put("url", item.url)
                            },
                        )
                    }
                },
            )
        }
        return rpcScalar("create_page_post", params) ?: throw IllegalStateException("Post was not created.")
    }

    suspend fun fetchBookmarkedPosts(viewerId: String): List<Post> {
        val bookmarks = select("bookmarks") {
            filter { eq("user_id", viewerId) }
            order("created_at", Order.DESCENDING)
            limit(60)
        }
        val ids = bookmarks.map { it.str("post_id") }.distinct()
        if (ids.isEmpty()) return emptyList()
        val rows = rpcArray("get_posts", buildJsonObject { put("p_post_ids", JsonArray(ids.map { JsonPrimitive(it) })); put("p_limit", 100) })
        val ordered = ids.mapNotNull { id -> rows.firstOrNull { it.str("id") == id } }
        return hydratePosts(ordered, viewerId, includeNested = true)
    }

    suspend fun fetchPost(postId: String, viewerId: String?): Post? {
        val rows = rpcArray("get_posts", buildJsonObject { put("p_post_id", postId); put("p_limit", 1) })
        return hydratePosts(rows, viewerId, includeNested = true).firstOrNull()
    }

    suspend fun fetchPostsByIds(ids: List<String>, viewerId: String?): List<Post> {
        if (ids.isEmpty()) return emptyList()
        val rows = rpcArray("get_posts", buildJsonObject { put("p_post_ids", JsonArray(ids.map { JsonPrimitive(it) })); put("p_limit", 100) })
        return hydratePosts(rows, viewerId, includeNested = false)
    }

    suspend fun searchPosts(viewerId: String?, query: String, hashtag: String? = null, limit: Int = 30): List<Post> {
        val params = buildJsonObject {
            if (query.isNotBlank()) put("p_query", query.trim())
            if (!hashtag.isNullOrBlank()) put("p_hashtag", hashtag.trim().removePrefix("#").lowercase())
            put("p_limit", limit)
        }
        val rows = rpcArray("search_posts", params)
        // search_posts returns flattened author columns; map them onto the post parser.
        val enriched = rows.map { row ->
            buildJsonObject {
                row.forEach { (key, value) -> put(key, value) }
                put("repost_of", row["repost_of"] ?: JsonNull)
                put("quoted_post_id", row["quoted_post_id"] ?: JsonNull)
            }
        }
        return hydratePosts(enriched, viewerId, includeNested = true)
    }

    suspend fun trendingHashtags(limit: Int = 10): List<TrendingTag> =
        rpcArray(
            "trending_hashtags",
            buildJsonObject {
                put("p_limit", limit)
                put("p_window_hours", 168)
            },
        ).map { TrendingTag(it.str("tag"), it.int("post_count")) }

    private data class NestedRaw(val row: JsonObject, val author: Author)

    private suspend fun hydratePosts(
        rows: List<JsonObject>,
        viewerId: String?,
        includeNested: Boolean,
    ): List<Post> {
        if (rows.isEmpty()) return emptyList()
        val rowIds = rows.map { it.str("id") }.filter { it.isNotBlank() }.toSet()
        val nestedIds = mutableSetOf<String>()
        if (includeNested) {
            rows.forEach { row ->
                row.strOrNull("repost_of")?.let { if (it !in rowIds) nestedIds.add(it) }
                row.strOrNull("quoted_post_id")?.let { if (it !in rowIds) nestedIds.add(it) }
            }
        }
        val nestedPosts = if (nestedIds.isNotEmpty()) {
            val nestedRows = rpcArray("get_posts", buildJsonObject { put("p_post_ids", JsonArray(nestedIds.map { JsonPrimitive(it) })); put("p_limit", 100) })
            hydratePosts(nestedRows, viewerId, includeNested = false)
        } else {
            emptyList()
        }
        val nestedById = nestedPosts.associateBy { it.id }

        val allIds = (rowIds + nestedPosts.map { it.id }).toSet()
        val authorIds = (rows.map { it.str("author_id") } + nestedPosts.map { it.authorId }).toSet()
        val authors = fetchAuthorMap(authorIds)

        // Search results carry flattened author columns; direct rows must be joined with profiles.
        val searchAuthorById = rows.associate { row ->
            row.str("id") to Author(
                id = row.str("author_id"),
                username = row.strOrNull("author_username") ?: authors[row.str("author_id")]?.username.orEmpty(),
                displayName = row.strOrNull("author_display_name")
                    ?: authors[row.str("author_id")]?.displayName.orEmpty(),
                avatarUrl = row.strOrNull("author_avatar_url") ?: authors[row.str("author_id")]?.avatarUrl,
                verified = row.bool("author_verified"),
                isPrivate = row.bool("author_is_private"),
                isVip = row.bool("author_is_vip"),
                vipTitle = row.strOrNull("author_vip_title"),
            )
        }

        val mediaByPost = select("post_media") {
            filter { isIn("post_id", allIds.toList()) }
            order("position", Order.ASCENDING)
        }.groupBy { it.str("post_id") }
        val pollByPost = select("poll_options") {
            filter { isIn("post_id", allIds.toList()) }
            order("position", Order.ASCENDING)
        }.groupBy { it.str("post_id") }

        val reactionRowsByPost = if (allIds.isNotEmpty()) {
            select("post_reactions") {
                filter { isIn("post_id", allIds.toList()) }
            }.groupBy { it.str("post_id") }
        } else {
            emptyMap()
        }

        val liked = mutableSetOf<String>()
        val bookmarked = mutableSetOf<String>()
        val voted = mutableMapOf<String, String>()
        if (viewerId != null && allIds.isNotEmpty()) {
            select("post_likes") {
                filter {
                    eq("user_id", viewerId)
                    isIn("post_id", allIds.toList())
                }
            }.forEach { liked.add(it.str("post_id")) }
            select("bookmarks") {
                filter {
                    eq("user_id", viewerId)
                    isIn("post_id", allIds.toList())
                }
            }.forEach { bookmarked.add(it.str("post_id")) }
            select("poll_votes") {
                filter {
                    eq("user_id", viewerId)
                    isIn("post_id", allIds.toList())
                }
            }.forEach { row -> voted[row.str("post_id")] = row.str("option_id") }
        }

        fun buildPost(row: JsonObject): Post {
            val id = row.str("id")
            val authorId = row.str("author_id")
            val author = searchAuthorById[id] ?: authors[authorId]
            ?: Author(authorId, "unknown", "Unavailable account", null)
            val media = mediaByPost[id].orEmpty().map { m ->
                PostMedia(
                    id = m.str("id"),
                    mediaType = m.str("media_type"),
                    storagePath = m.str("storage_path"),
                    url = m.str("url"),
                    thumbnailUrl = m.strOrNull("thumbnail_url"),
                    altText = m.strOrNull("alt_text"),
                    position = m.int("position"),
                )
            }
            val poll = pollByPost[id].orEmpty().map { p ->
                PollOption(
                    id = p.str("id"),
                    optionText = p.str("option_text"),
                    votesCount = p.int("votes_count"),
                    position = p.int("position"),
                )
            }
            return Post(
                id = id,
                authorId = authorId,
                content = row.str("content"),
                visibility = row.strOrNull("visibility") ?: "public",
                communityId = row.strOrNull("community_id"),
                pageId = row.strOrNull("page_id"),
                repostOf = row.strOrNull("repost_of"),
                quotedPostId = row.strOrNull("quoted_post_id"),
                linkUrl = row.strOrNull("link_url"),
                linkTitle = row.strOrNull("link_title"),
                linkDescription = row.strOrNull("link_description"),
                linkImage = row.strOrNull("link_image"),
                location = row.strOrNull("location"),
                likesCount = row.int("likes_count"),
                commentsCount = row.int("comments_count"),
                repostsCount = row.int("reposts_count"),
                createdAt = row.str("created_at"),
                editedAt = row.strOrNull("edited_at"),
                isHidden = row.bool("is_hidden"),
                isArchived = row.bool("is_archived"),
                isAnonymous = row.bool("is_anonymous"),
                sharesCount = row.int("shares_count"),
                author = author,
                media = media,
                poll = poll,
                liked = id in liked,
                bookmarked = id in bookmarked,
                votedOptionId = voted[id],
                repost = row.strOrNull("repost_of")?.let { nestedById[it] },
                quoted = row.strOrNull("quoted_post_id")?.let { nestedById[it] },
                reactions = reactionRowsByPost[id].orEmpty()
                    .map { it.strOrNull("reaction_type").orEmpty() }
                    .filter { it.isNotBlank() }
                    .groupingBy { it }
                    .eachCount()
                    .map { (type, count) -> PostReactionSummary(type, count) },
                myReaction = reactionRowsByPost[id].orEmpty()
                    .firstOrNull { viewerId != null && it.strOrNull("user_id") == viewerId }
                    ?.strOrNull("reaction_type"),
            )
        }

        return rows.map(::buildPost)
    }

    suspend fun createPost(
        content: String,
        visibility: String = "public",
        communityId: String? = null,
        media: List<UploadedMedia> = emptyList(),
        mediaTypes: List<String> = emptyList(),
        pollOptions: List<String>? = null,
        repostOf: String? = null,
        quotedPostId: String? = null,
        location: String? = null,
        linkUrl: String? = null,
        linkTitle: String? = null,
        linkDescription: String? = null,
        linkImage: String? = null,
        isAnonymous: Boolean = false,
    ): String {
        val params = buildJsonObject {
            put("p_content", content)
            put("p_visibility", if (communityId != null) "community" else visibility)
            put(
                "p_media",
                buildJsonArray {
                    media.forEachIndexed { index, item ->
                        add(
                            buildJsonObject {
                                put("type", mediaTypes.getOrElse(index) { "image" })
                                put("storage_path", item.storagePath)
                                put("url", item.url)
                            },
                        )
                    }
                },
            )
            if (communityId != null) put("p_community_id", communityId)
            if (!pollOptions.isNullOrEmpty()) {
                put("p_poll_options", JsonArray(pollOptions.map { JsonPrimitive(it) }))
            }
            if (repostOf != null) put("p_repost_of", repostOf)
            if (quotedPostId != null) put("p_quoted_post_id", quotedPostId)
            if (!location.isNullOrBlank()) put("p_location", location.trim())
            if (!linkUrl.isNullOrBlank()) put("p_link_url", linkUrl.trim())
            if (!linkTitle.isNullOrBlank()) put("p_link_title", linkTitle.trim())
            if (!linkDescription.isNullOrBlank()) put("p_link_description", linkDescription.trim())
            if (!linkImage.isNullOrBlank()) put("p_link_image", linkImage.trim())
            if (isAnonymous) put("p_is_anonymous", true)
        }
        return rpcScalar("create_post", params) ?: throw IllegalStateException("Post was not created.")
    }

    suspend fun updatePostContent(postId: String, content: String) {
        rpc("update_post_content", buildJsonObject { put("p_post_id", postId); put("p_content", content) })
    }

    suspend fun deletePost(postId: String) {
        rpc("delete_post", buildJsonObject { put("p_post_id", postId) })
    }

    suspend fun setPostHidden(postId: String, hidden: Boolean) {
        rpc("set_post_hidden", buildJsonObject { put("p_post_id", postId); put("p_hidden", hidden) })
    }

    suspend fun setPostArchived(postId: String, archived: Boolean) {
        rpc("set_post_archived", buildJsonObject { put("p_post_id", postId); put("p_archived", archived) })
    }

    suspend fun togglePostLike(postId: String, userId: String, currentlyLiked: Boolean) {
        if (currentlyLiked) {
            postgrest.from("chatty", "post_likes").delete {
                filter {
                    eq("post_id", postId)
                    eq("user_id", userId)
                }
            }
        } else {
            postgrest.from("chatty", "post_likes").insert(
                buildJsonObject {
                    put("post_id", postId)
                    put("user_id", userId)
                },
            )
        }
    }

    suspend fun toggleBookmark(postId: String, userId: String, currentlyBookmarked: Boolean) {
        if (currentlyBookmarked) {
            postgrest.from("chatty", "bookmarks").delete {
                filter {
                    eq("post_id", postId)
                    eq("user_id", userId)
                }
            }
        } else {
            postgrest.from("chatty", "bookmarks").insert(
                buildJsonObject {
                    put("post_id", postId)
                    put("user_id", userId)
                },
            )
        }
    }

    suspend fun repost(postId: String) {
        createPost(content = "", repostOf = postId)
        // Match the Web client: a repost also records a feed share.
        runCatching { recordPostShare(postId, "feed", null) }
    }

    suspend fun setPostReaction(postId: String, reaction: String?) {
        rpc(
            "set_post_reaction",
            buildJsonObject {
                put("p_post_id", postId)
                if (reaction == null) put("p_reaction_type", null as String?)
                else put("p_reaction_type", reaction)
            },
        )
    }

    suspend fun recordPostShare(postId: String, targetType: String, targetId: String?) {
        rpc(
            "share_post",
            buildJsonObject {
                put("p_post_id", postId)
                put("p_target_type", targetType)
                if (targetId == null) put("p_target_id", null as String?)
                else put("p_target_id", targetId)
            },
        )
    }

    suspend fun revealAnonymousAuthor(postId: String): RevealedAuthor? {
        val row = rpcArray("reveal_anonymous_author", buildJsonObject { put("p_post_id", postId) })
            .firstOrNull() ?: return null
        return RevealedAuthor(
            authorId = row.strOrNull("author_id") ?: row.strOrNull("id") ?: return null,
            username = row.strOrNull("username") ?: "unknown",
            displayName = row.strOrNull("display_name") ?: "Unavailable account",
            avatarUrl = row.strOrNull("avatar_url"),
        )
    }

    suspend fun unrepost(originalPostId: String, userId: String) {
        postgrest.from("chatty", "posts").delete {
            filter {
                eq("author_id", userId)
                eq("repost_of", originalPostId)
            }
        }
    }

    suspend fun votePoll(optionId: String) {
        rpc("vote_poll", buildJsonObject { put("p_option_id", optionId) })
    }

    suspend fun fetchComments(postId: String, viewerId: String?): List<Comment> {
        val rows = select("comments") {
            filter { eq("post_id", postId) }
            order("created_at", Order.ASCENDING)
        }
        if (rows.isEmpty()) return emptyList()
        val authors = fetchAuthorMap(rows.map { it.str("author_id") }.toSet())
        val liked = if (viewerId != null) {
            select("comment_likes") {
                filter {
                    eq("user_id", viewerId)
                    isIn("comment_id", rows.map { it.str("id") })
                }
            }.map { it.str("comment_id") }.toSet()
        } else {
            emptySet()
        }
        return rows.map { row ->
            val authorId = row.str("author_id")
            Comment(
                id = row.str("id"),
                postId = row.str("post_id"),
                authorId = authorId,
                parentId = row.strOrNull("parent_id"),
                content = row.str("content"),
                likesCount = row.int("likes_count"),
                createdAt = row.str("created_at"),
                author = authors[authorId] ?: Author(authorId, "unknown", "Unavailable account", null),
                liked = row.str("id") in liked,
            )
        }
    }

    suspend fun addComment(postId: String, authorId: String, parentId: String?, content: String) {
        postgrest.from("chatty", "comments").insert(
            buildJsonObject {
                put("post_id", postId)
                put("author_id", authorId)
                if (parentId != null) put("parent_id", parentId)
                put("content", content.trim())
            },
        )
    }

    suspend fun deleteComment(commentId: String) {
        postgrest.from("chatty", "comments").delete { filter { eq("id", commentId) } }
    }

    suspend fun toggleCommentLike(commentId: String, userId: String, currentlyLiked: Boolean) {
        if (currentlyLiked) {
            postgrest.from("chatty", "comment_likes").delete {
                filter {
                    eq("comment_id", commentId)
                    eq("user_id", userId)
                }
            }
        } else {
            postgrest.from("chatty", "comment_likes").insert(
                buildJsonObject {
                    put("comment_id", commentId)
                    put("user_id", userId)
                },
            )
        }
    }

    // ---------------------------------------------------------------------
    // Social graph
    // ---------------------------------------------------------------------

    suspend fun fetchFollowStatus(viewerId: String, targetId: String): String {
        val rows = select("follows") {
            filter {
                eq("follower_id", viewerId)
                eq("following_id", targetId)
            }
            limit(1)
        }
        return rows.firstOrNull()?.strOrNull("status") ?: "none"
    }

    suspend fun followUser(targetId: String): String {
        val payload = rpc("follow_user", buildJsonObject { put("target_user_id", targetId) })
        return parseScalarString(payload) ?: "none"
    }

    suspend fun unfollowUser(targetId: String) {
        rpc("unfollow_user", buildJsonObject { put("target_user_id", targetId) })
    }

    suspend fun acceptFollowRequest(followerId: String) {
        rpc("accept_follow_request", buildJsonObject { put("follower_id", followerId) })
    }

    suspend fun rejectFollowRequest(followerId: String) {
        rpc("reject_follow_request", buildJsonObject { put("follower_id", followerId) })
    }

    suspend fun incomingFollowRequests(limit: Int = 50): List<FollowRequest> =
        rpcArray("incoming_follow_requests", buildJsonObject { put("p_limit", limit) }).map {
            FollowRequest(
                followerId = it.str("follower_id").ifBlank { it.str("id") },
                username = it.str("username"),
                displayName = it.strOrNull("display_name") ?: it.str("username"),
                avatarUrl = it.strOrNull("avatar_url"),
            )
        }

    suspend fun fetchFollowList(userId: String, kind: String, limit: Int = 100): List<FollowListUser> =
        rpcArray(
            "get_follow_list",
            buildJsonObject {
                put("p_user_id", userId)
                put("p_kind", kind)
                put("p_limit", limit)
            },
        ).map {
            FollowListUser(
                id = it.str("id"),
                username = it.str("username"),
                displayName = it.strOrNull("display_name") ?: it.str("username"),
                avatarUrl = it.strOrNull("avatar_url"),
                bio = it.strOrNull("bio"),
                isPrivate = it.bool("is_private"),
                verified = it.bool("verified"),
            )
        }

    suspend fun searchUsers(query: String, limit: Int = 20): List<SearchUserRow> {
        if (query.isBlank()) return emptyList()
        return rpcArray(
            "search_users",
            buildJsonObject {
                put("p_query", query.trim())
                put("p_limit", limit)
            },
        ).map {
            SearchUserRow(
                id = it.str("id"),
                username = it.str("username"),
                displayName = it.strOrNull("display_name") ?: it.str("username"),
                bio = it.strOrNull("bio"),
                avatarUrl = it.strOrNull("avatar_url"),
                isPrivate = it.bool("is_private"),
                followersCount = it.int("followers_count"),
                followingCount = it.int("following_count"),
                relationshipStatus = it.strOrNull("relationship_status") ?: "none",
            )
        }
    }

    suspend fun suggestedUsers(limit: Int = 20): List<SuggestedUser> =
        rpcArray("suggested_users", buildJsonObject { put("p_limit", limit) }).map {
            SuggestedUser(
                id = it.str("id"),
                username = it.str("username"),
                displayName = it.strOrNull("display_name") ?: it.str("username"),
                avatarUrl = it.strOrNull("avatar_url"),
                followersCount = it.int("followers_count"),
                mutualCount = it.int("mutual_count"),
            )
        }

    suspend fun blockUser(targetId: String) {
        rpc("block_user", buildJsonObject { put("target_user_id", targetId) })
    }

    suspend fun unblockUser(targetId: String) {
        rpc("unblock_user", buildJsonObject { put("target_user_id", targetId) })
    }

    suspend fun muteUser(targetId: String) {
        rpc("mute_user", buildJsonObject { put("target_user_id", targetId) })
    }

    suspend fun unmuteUser(targetId: String) {
        rpc("unmute_user", buildJsonObject { put("target_user_id", targetId) })
    }

    suspend fun isBlockedByMe(viewerId: String, targetId: String): Boolean =
        select("blocks") {
            filter {
                eq("blocker_id", viewerId)
                eq("blocked_id", targetId)
            }
            limit(1)
        }.isNotEmpty()

    suspend fun isMutedByMe(viewerId: String, targetId: String): Boolean =
        select("mutes") {
            filter {
                eq("muter_id", viewerId)
                eq("muted_id", targetId)
            }
            limit(1)
        }.isNotEmpty()

    suspend fun listBlockedUsers(): List<BlockedOrMutedUser> =
        rpcArray("list_blocked_users").map {
            BlockedOrMutedUser(it.str("id"), it.str("username"), it.strOrNull("display_name") ?: it.str("username"), it.strOrNull("avatar_url"))
        }

    suspend fun listMutedUsers(): List<BlockedOrMutedUser> =
        rpcArray("list_muted_users").map {
            BlockedOrMutedUser(it.str("id"), it.str("username"), it.strOrNull("display_name") ?: it.str("username"), it.strOrNull("avatar_url"))
        }

    // ---------------------------------------------------------------------
    // Stories
    // ---------------------------------------------------------------------

    suspend fun listActiveStories(viewerId: String): List<Story> {
        val now = Instant.now().toString()
        val rows = select("stories") {
            filter { gt("expires_at", now) }
            order("created_at", Order.DESCENDING)
            limit(80)
        }
        if (rows.isEmpty()) return emptyList()
        val authors = fetchAuthorMap(rows.map { it.str("author_id") }.toSet())
        val storyIds = rows.map { it.str("id") }
        val seen = select("story_views") {
            filter {
                eq("viewer_id", viewerId)
                isIn("story_id", storyIds)
            }
        }.map { it.str("story_id") }.toSet()
        return rows.map { row ->
            val authorId = row.str("author_id")
            Story(
                id = row.str("id"),
                authorId = authorId,
                mediaType = row.str("media_type"),
                url = row.str("url"),
                caption = row.strOrNull("caption"),
                privacy = row.str("privacy"),
                createdAt = row.str("created_at"),
                expiresAt = row.str("expires_at"),
                author = authors[authorId] ?: Author(authorId, "unknown", "Unavailable account", null),
                seen = row.str("id") in seen || authorId == viewerId,
            )
        }
    }

    suspend fun createStory(
        userId: String,
        bytes: ByteArray,
        mime: String,
        extension: String,
        caption: String,
        privacy: String,
    ) {
        val uploaded = uploadPublicMedia("stories", userId, bytes, mime, extension)
        val mediaType = if (mime.startsWith("video/")) "video" else "image"
        rpc(
            "create_story",
            buildJsonObject {
                put("p_media_type", mediaType)
                put("p_storage_path", uploaded.storagePath)
                put("p_url", uploaded.url)
                if (caption.isNotBlank()) put("p_caption", caption.trim())
                put("p_privacy", privacy)
            },
        )
    }

    suspend fun deleteStory(storyId: String) {
        postgrest.from("chatty", "stories").delete { filter { eq("id", storyId) } }
    }

    suspend fun markStoryViewed(storyId: String, viewerId: String) {
        val existing = select("story_views") {
            filter {
                eq("story_id", storyId)
                eq("viewer_id", viewerId)
            }
            limit(1)
        }
        if (existing.isEmpty()) {
            postgrest.from("chatty", "story_views").insert(
                buildJsonObject {
                    put("story_id", storyId)
                    put("viewer_id", viewerId)
                },
            )
        }
    }

    // ---------------------------------------------------------------------
    // Messaging
    // ---------------------------------------------------------------------

    suspend fun listConversations(userId: String): List<ConversationItem> {
        val mine = select("conversation_members") {
            filter {
                eq("user_id", userId)
                eq("is_archived", false)
            }
        }
        val conversationIds = mine.map { it.str("conversation_id") }.distinct()
        if (conversationIds.isEmpty()) return emptyList()
        val conversations = select("conversations") { filter { isIn("id", conversationIds) } }
        val memberships = select("conversation_members") { filter { isIn("conversation_id", conversationIds) } }
        val messages = select("messages") {
            filter { isIn("conversation_id", conversationIds) }
            order("created_at", Order.DESCENDING)
            limit(500)
        }
        val profiles = fetchAuthorMap(memberships.map { it.str("user_id") }.toSet())
        val myByConversation = mine.associateBy { it.str("conversation_id") }

        return conversations.map { conv ->
            val id = conv.str("id")
            val kind = conv.strOrNull("kind") ?: "direct"
            val memberRows = memberships.filter { it.str("conversation_id") == id }
            val members = memberRows.map { row ->
                val memberId = row.str("user_id")
                val profile = profiles[memberId]
                Member(
                    id = memberId,
                    username = profile?.username ?: "unknown",
                    displayName = profile?.displayName ?: "Unavailable account",
                    avatarUrl = profile?.avatarUrl,
                    role = row.strOrNull("role") ?: "member",
                )
            }
            val other = memberRows.map { it.str("user_id") }.firstOrNull { it != userId }?.let { profiles[it] }
            val convMessages = messages.filter { it.str("conversation_id") == id }
            val last = convMessages.firstOrNull()
            val myMembership = myByConversation[id]
            val lastReadAt = myMembership?.strOrNull("last_read_at")
            val unread = convMessages.count { msg ->
                msg.str("sender_id") != userId && msg.strOrNull("deleted_at") == null &&
                    (lastReadAt == null || msg.str("created_at") > lastReadAt)
            }
            val lastText = when {
                last == null -> "No messages yet"
                last.strOrNull("deleted_at") != null -> "Message deleted"
                last.str("message_type") != "text" -> last.strOrNull("attachment_name") ?: "${last.str("message_type")} attachment"
                else -> last.str("content")
            }
            ConversationItem(
                id = id,
                kind = kind,
                title = if (kind == "group") conv.strOrNull("title") ?: "Group chat" else other?.displayName ?: "Direct message",
                avatarUrl = if (kind == "group") null else other?.avatarUrl,
                lastMessage = lastText,
                lastMessageAt = last?.str("created_at") ?: conv.str("updated_at"),
                unreadCount = unread,
                isMuted = myMembership?.bool("is_muted") ?: false,
                members = members,
            )
        }.sortedByDescending { it.lastMessageAt }
    }

    suspend fun getMessages(conversationId: String): List<Message> {
        val rows = select("messages") {
            filter { eq("conversation_id", conversationId) }
            order("created_at", Order.ASCENDING)
            limit(300)
        }
        if (rows.isEmpty()) return emptyList()
        val senders = fetchAuthorMap(rows.map { it.str("sender_id") }.toSet())
        val reactionsByMessage = select("message_reactions") {
            filter { isIn("message_id", rows.map { it.str("id") }) }
        }.groupBy { it.str("message_id") }
        return rows.map { row ->
            val senderId = row.str("sender_id")
            val sender = senders[senderId]
            Message(
                id = row.str("id"),
                conversationId = row.str("conversation_id"),
                senderId = senderId,
                senderName = sender?.displayName ?: "Unknown",
                senderAvatar = sender?.avatarUrl,
                content = row.str("content"),
                messageType = row.strOrNull("message_type") ?: "text",
                attachmentPath = row.strOrNull("attachment_path"),
                attachmentUrl = row.strOrNull("attachment_url"),
                attachmentName = row.strOrNull("attachment_name"),
                attachmentMime = row.strOrNull("attachment_mime"),
                sharedType = row.strOrNull("shared_type"),
                sharedId = row.strOrNull("shared_id"),
                createdAt = row.str("created_at"),
                editedAt = row.strOrNull("edited_at"),
                deletedAt = row.strOrNull("deleted_at"),
                reactions = reactionsByMessage[row.str("id")].orEmpty().map {
                    MessageReaction(it.str("message_id"), it.str("user_id"), it.str("emoji"))
                },
            )
        }
    }

    suspend fun sendMessage(conversationId: String, senderId: String, content: String) {
        val trimmed = content.trim()
        if (trimmed.isEmpty()) throw IllegalStateException("Message cannot be empty.")
        postgrest.from("chatty", "messages").insert(
            buildJsonObject {
                put("conversation_id", conversationId)
                put("sender_id", senderId)
                put("content", trimmed)
                put("message_type", "text")
            },
        )
    }

    suspend fun sendAttachmentMessage(
        conversationId: String,
        senderId: String,
        name: String,
        mime: String,
        bytes: ByteArray,
        caption: String,
    ) {
        val path = uploadPrivateAttachment(senderId, conversationId, name, bytes, mime)
        val type = when {
            mime.startsWith("image/") -> "image"
            mime.startsWith("video/") -> "video"
            else -> "file"
        }
        postgrest.from("chatty", "messages").insert(
            buildJsonObject {
                put("conversation_id", conversationId)
                put("sender_id", senderId)
                put("content", caption.trim())
                put("message_type", type)
                put("attachment_path", path)
                put("attachment_url", path)
                put("attachment_name", name.take(255))
                put("attachment_size", bytes.size)
                put("attachment_mime", mime.take(100))
            },
        )
    }

    suspend fun editMessage(messageId: String, content: String) {
        postgrest.from("chatty", "messages").update({ set("content", content.trim()) }) {
            filter { eq("id", messageId) }
        }
    }

    suspend fun deleteMessage(messageId: String) {
        postgrest.from("chatty", "messages").delete { filter { eq("id", messageId) } }
    }

    suspend fun addMessageReaction(messageId: String, userId: String, emoji: String) {
        postgrest.from("chatty", "message_reactions").insert(
            buildJsonObject {
                put("message_id", messageId)
                put("user_id", userId)
                put("emoji", emoji)
            },
        )
    }

    suspend fun removeMessageReaction(messageId: String, userId: String, emoji: String) {
        postgrest.from("chatty", "message_reactions").delete {
            filter {
                eq("message_id", messageId)
                eq("user_id", userId)
                eq("emoji", emoji)
            }
        }
    }

    suspend fun getOrCreateDirectConversation(targetId: String): String =
        rpcScalar("get_or_create_direct_conversation", buildJsonObject { put("target_user_id", targetId) })
            ?: throw IllegalStateException("Conversation could not be created.")

    suspend fun createGroupConversation(title: String, memberIds: List<String>): String =
        rpcScalar(
            "create_group_conversation",
            buildJsonObject {
                put("p_title", title.trim())
                put("p_member_ids", JsonArray(memberIds.map { JsonPrimitive(it) }))
            },
        ) ?: throw IllegalStateException("Group could not be created.")

    suspend fun markConversationRead(conversationId: String) {
        rpc("mark_conversation_read", buildJsonObject { put("p_conversation_id", conversationId) })
    }

    suspend fun leaveConversation(conversationId: String) {
        rpc("leave_conversation", buildJsonObject { put("p_conversation_id", conversationId) })
    }

    suspend fun addConversationMembers(conversationId: String, userIds: List<String>): Int {
        val json = rpc(
            "add_conversation_members",
            buildJsonObject {
                put("p_conversation_id", conversationId)
                put("p_user_ids", JsonArray(userIds.map { JsonPrimitive(it) }))
            },
        )
        return json.trim().trim('"').toIntOrNull() ?: 0
    }

    suspend fun setConversationMemberRole(conversationId: String, userId: String, role: String) {
        rpc(
            "set_conversation_member_role",
            buildJsonObject {
                put("p_conversation_id", conversationId)
                put("p_user_id", userId)
                put("p_role", role)
            },
        )
    }

    suspend fun setConversationMuted(conversationId: String, userId: String, muted: Boolean) {
        postgrest.from("chatty", "conversation_members").update({ set("is_muted", muted) }) {
            filter {
                eq("conversation_id", conversationId)
                eq("user_id", userId)
            }
        }
    }

    // ---------------------------------------------------------------------
    // Communities
    // ---------------------------------------------------------------------

    suspend fun searchCommunities(query: String, limit: Int = 30): List<Community> {
        val params = buildJsonObject {
            if (query.isNotBlank()) put("p_query", query.trim())
            put("p_limit", limit)
        }
        return rpcArray("search_communities", params).map { it.toCommunity() }
    }

    suspend fun fetchCommunity(communityId: String, userId: String): Community? {
        val rows = select("communities") { filter { eq("id", communityId) }; limit(1) }
        val community = rows.firstOrNull()?.toCommunity() ?: return null
        val membership = select("community_members") {
            filter {
                eq("community_id", communityId)
                eq("user_id", userId)
            }
            limit(1)
        }.firstOrNull()
        return community.copy(
            isMember = membership?.str("status") == "active",
            membershipRole = membership?.strOrNull("role"),
            membershipStatus = membership?.strOrNull("status"),
        )
    }

    suspend fun fetchMyCommunities(userId: String): List<Community> {
        val memberships = select("community_members") {
            filter {
                eq("user_id", userId)
                eq("status", "active")
            }
        }
        val ids = memberships.map { it.str("community_id") }.distinct()
        if (ids.isEmpty()) return emptyList()
        return select("communities") { filter { isIn("id", ids) } }.map {
            it.toCommunity().copy(isMember = true, membershipRole = "member", membershipStatus = "active")
        }
    }

    suspend fun fetchCommunityMembers(communityId: String): List<CommunityMember> {
        val rows = select("community_members") {
            filter {
                eq("community_id", communityId)
                eq("status", "active")
            }
        }
        val profiles = fetchAuthorMap(rows.map { it.str("user_id") }.toSet())
        return rows.map { row ->
            val id = row.str("user_id")
            val profile = profiles[id]
            CommunityMember(
                userId = id,
                username = profile?.username ?: "unknown",
                displayName = profile?.displayName ?: "Unavailable account",
                avatarUrl = profile?.avatarUrl,
                role = row.strOrNull("role") ?: "member",
                status = row.strOrNull("status") ?: "active",
            )
        }
    }

    suspend fun fetchCommunityPendingRequests(communityId: String): List<CommunityMember> {
        val rows = select("community_members") {
            filter {
                eq("community_id", communityId)
                eq("status", "pending")
            }
        }
        val profiles = fetchAuthorMap(rows.map { it.str("user_id") }.toSet())
        return rows.map { row ->
            val id = row.str("user_id")
            val profile = profiles[id]
            CommunityMember(
                userId = id,
                username = profile?.username ?: "unknown",
                displayName = profile?.displayName ?: "Unavailable account",
                avatarUrl = profile?.avatarUrl,
                role = row.strOrNull("role") ?: "member",
                status = "pending",
            )
        }
    }

    suspend fun createCommunity(slug: String, name: String, description: String?, isPrivate: Boolean): String =
        rpcScalar(
            "create_community",
            buildJsonObject {
                put("p_slug", slug.trim().lowercase())
                put("p_name", name.trim())
                if (!description.isNullOrBlank()) put("p_description", description.trim())
                put("p_is_private", isPrivate)
            },
        ) ?: throw IllegalStateException("Community was not created.")

    suspend fun joinCommunity(communityId: String): String =
        parseScalarString(rpc("join_community", buildJsonObject { put("p_community_id", communityId) })) ?: "active"

    suspend fun leaveCommunity(communityId: String) {
        rpc("leave_community", buildJsonObject { put("p_community_id", communityId) })
    }

    suspend fun approveCommunityRequest(communityId: String, userId: String) {
        rpc(
            "approve_community_request",
            buildJsonObject {
                put("p_community_id", communityId)
                put("p_user_id", userId)
            },
        )
    }

    suspend fun rejectCommunityRequest(communityId: String, userId: String) {
        rpc(
            "reject_community_request",
            buildJsonObject {
                put("p_community_id", communityId)
                put("p_user_id", userId)
            },
        )
    }

    suspend fun inviteToCommunity(communityId: String, inviteeId: String) {
        rpc(
            "invite_to_community",
            buildJsonObject {
                put("p_community_id", communityId)
                put("p_invitee_id", inviteeId)
            },
        )
    }

    suspend fun fetchMyInvitations(userId: String): List<CommunityInvitation> {
        val rows = select("community_invitations") {
            filter {
                eq("invitee_id", userId)
                eq("status", "pending")
            }
        }
        if (rows.isEmpty()) return emptyList()
        val communities = select("communities") {
            filter { isIn("id", rows.map { it.str("community_id") }.distinct()) }
        }.associateBy { it.str("id") }
        val inviters = fetchAuthorMap(rows.map { it.str("inviter_id") }.toSet())
        return rows.map { row ->
            CommunityInvitation(
                id = row.str("id"),
                communityId = row.str("community_id"),
                communityName = communities[row.str("community_id")]?.strOrNull("name") ?: "Community",
                inviterName = inviters[row.str("inviter_id")]?.displayName ?: "Someone",
            )
        }
    }

    suspend fun respondCommunityInvitation(invitationId: String, accept: Boolean) {
        rpc(
            "respond_community_invitation",
            buildJsonObject {
                put("p_invitation_id", invitationId)
                put("p_accept", accept)
            },
        )
    }

    suspend fun setCommunityMemberRole(communityId: String, userId: String, role: String) {
        rpc(
            "set_community_member_role",
            buildJsonObject {
                put("p_community_id", communityId)
                put("p_user_id", userId)
                put("p_role", role)
            },
        )
    }

    suspend fun removeCommunityMember(communityId: String, userId: String) {
        rpc(
            "remove_community_member",
            buildJsonObject {
                put("p_community_id", communityId)
                put("p_user_id", userId)
            },
        )
    }

    suspend fun setCommunityBan(communityId: String, userId: String, banned: Boolean) {
        rpc(
            "set_community_ban",
            buildJsonObject {
                put("p_community_id", communityId)
                put("p_user_id", userId)
                put("p_banned", banned)
            },
        )
    }

    suspend fun updateCommunity(
        communityId: String,
        name: String? = null,
        description: String? = null,
        rules: String? = null,
        isPrivate: Boolean? = null,
    ) {
        val payload = buildJsonObject {
            if (name != null) put("name", name.trim())
            if (description != null) put("description", description.trim().ifBlank { null as String? })
            if (rules != null) put("rules", rules.trim().ifBlank { null as String? })
            if (isPrivate != null) put("is_private", isPrivate)
        }
        if (payload.isEmpty()) return
        postgrest.from("chatty", "communities").update(payload) {
            filter { eq("id", communityId) }
        }
    }

    suspend fun uploadCommunityImage(
        communityId: String,
        userId: String,
        kind: String,
        bytes: ByteArray,
        mime: String,
        extension: String,
    ): String {
        val uploaded = uploadPublicMedia("community-media", userId, bytes, mime, extension)
        val payload = buildJsonObject {
            if (kind == "avatar") put("avatar_url", uploaded.url) else put("cover_url", uploaded.url)
        }
        postgrest.from("chatty", "communities").update(payload) {
            filter { eq("id", communityId) }
        }
        return uploaded.url
    }

    // ---------------------------------------------------------------------
    // Notifications
    // ---------------------------------------------------------------------

    suspend fun listNotifications(userId: String, limit: Int = 60): List<NotificationItem> {
        val rows = select("notifications") {
            filter { eq("user_id", userId) }
            order("created_at", Order.DESCENDING)
            limit(limit.toLong())
        }
        val actors = fetchAuthorMap(rows.mapNotNull { it.strOrNull("actor_id") }.toSet())
        return rows.map { row ->
            val actorId = row.strOrNull("actor_id")
            val actor = actorId?.let { actors[it] }
            NotificationItem(
                id = row.str("id"),
                type = row.str("type"),
                groupType = row.str("group_type"),
                actorName = actor?.displayName,
                actorAvatar = actor?.avatarUrl,
                entityType = row.strOrNull("entity_type"),
                entityId = row.strOrNull("entity_id"),
                isRead = row.bool("is_read"),
                createdAt = row.str("created_at"),
            )
        }
    }

    suspend fun markNotificationRead(notificationId: String) {
        postgrest.from("chatty", "notifications").update({ set("is_read", true) }) {
            filter { eq("id", notificationId) }
        }
    }

    suspend fun markAllNotificationsRead() {
        rpc("mark_all_notifications_read")
    }

    suspend fun deleteNotification(notificationId: String) {
        postgrest.from("chatty", "notifications").delete { filter { eq("id", notificationId) } }
    }

    suspend fun fetchNotificationPreferences(userId: String): Map<String, Boolean> {
        val defaults = linkedMapOf(
            "follows" to true, "likes" to true, "comments" to true, "mentions" to true,
            "reposts" to true, "messages" to true, "communities" to true, "system" to true,
        )
        select("notification_preferences") { filter { eq("user_id", userId) } }.forEach {
            defaults[it.str("group_type")] = it.bool("enabled")
        }
        return defaults
    }

    suspend fun setNotificationPreference(userId: String, group: String, enabled: Boolean) {
        val existing = select("notification_preferences") {
            filter {
                eq("user_id", userId)
                eq("group_type", group)
            }
            limit(1)
        }
        if (existing.isEmpty()) {
            postgrest.from("chatty", "notification_preferences").insert(
                buildJsonObject {
                    put("user_id", userId)
                    put("group_type", group)
                    put("enabled", enabled)
                },
            )
        } else {
            postgrest.from("chatty", "notification_preferences").update({ set("enabled", enabled) }) {
                filter {
                    eq("user_id", userId)
                    eq("group_type", group)
                }
            }
        }
    }

    // ---------------------------------------------------------------------
    // Settings and account lifecycle
    // ---------------------------------------------------------------------

    suspend fun fetchPreferences(userId: String): UserPreferences {
        val row = select("user_preferences") { filter { eq("user_id", userId) }; limit(1) }.firstOrNull()
            ?: return UserPreferences(userId)
        return UserPreferences(
            userId = userId,
            theme = row.strOrNull("theme") ?: "system",
            emailNotifications = row.bool("email_notifications"),
            pushNotifications = row.bool("push_notifications"),
            inAppNotifications = row.bool("in_app_notifications"),
            allowMentions = row.strOrNull("allow_mentions") ?: "everyone",
            allowMessages = row.strOrNull("allow_messages") ?: "everyone",
            showActivityStatus = row.bool("show_activity_status"),
        )
    }

    suspend fun savePreferences(prefs: UserPreferences) {
        val existing = select("user_preferences") { filter { eq("user_id", prefs.userId) }; limit(1) }
        val payload = buildJsonObject {
            put("theme", prefs.theme)
            put("email_notifications", prefs.emailNotifications)
            put("push_notifications", prefs.pushNotifications)
            put("in_app_notifications", prefs.inAppNotifications)
            put("allow_mentions", prefs.allowMentions)
            put("allow_messages", prefs.allowMessages)
            put("show_activity_status", prefs.showActivityStatus)
        }
        if (existing.isEmpty()) {
            postgrest.from("chatty", "user_preferences").insert(
                buildJsonObject {
                    put("user_id", prefs.userId)
                    payload.forEach { (key, value) -> put(key, value) }
                },
            )
        } else {
            postgrest.from("chatty", "user_preferences").update(payload) {
                filter { eq("user_id", prefs.userId) }
            }
        }
    }

    // ---------------------------------------------------------------------
    // Firebase push device tokens (auth-derived RPCs, migration 31)
    // ---------------------------------------------------------------------

    suspend fun registerDeviceToken(
        token: String,
        deviceId: String? = null,
        appVersion: String? = null,
        locale: String? = null,
    ): String? {
        val params = buildJsonObject {
            put("p_platform", "android")
            put("p_token", token)
            if (deviceId != null) put("p_device_id", deviceId)
            if (appVersion != null) put("p_app_version", appVersion)
            if (locale != null) put("p_locale", locale)
        }
        return runCatching { rpcScalar("register_device_token", params) }.getOrNull()?.trim('"')
    }

    suspend fun unregisterDeviceToken(token: String): Boolean {
        val result = rpc(
            "unregister_device_token",
            buildJsonObject {
                put("p_platform", "android")
                put("p_token", token)
            },
        )
        return result.trim().trim('"').equals("true", ignoreCase = true)
    }

    suspend fun touchActivity() {
        rpc("touch_activity")
    }

    suspend fun exportMyData(): String = rpc("export_my_data")

    suspend fun deactivateMyAccount() {
        rpc("deactivate_my_account")
    }

    suspend fun reactivateMyAccount() {
        rpc("reactivate_my_account")
    }

    suspend fun deleteMyAccount() {
        rpc("delete_my_account")
    }

    // ---------------------------------------------------------------------
    // Moderation
    // ---------------------------------------------------------------------

    suspend fun reportContent(targetType: String, targetId: String, reason: String, details: String?) {
        val params = buildJsonObject {
            put("p_target_type", targetType)
            put("p_target_id", targetId)
            put("p_reason", reason)
            if (!details.isNullOrBlank()) put("p_details", details.trim())
        }
        rpc("report_content", params)
    }

    suspend fun listModerationReports(status: String = "open", limit: Int = 100): List<ModerationReport> =
        rpcArray(
            "list_moderation_reports",
            buildJsonObject {
                put("p_status", status)
                put("p_limit", limit)
            },
        ).map {
            ModerationReport(
                id = it.str("id"),
                targetType = it.str("target_type"),
                targetId = it.str("target_id"),
                reason = it.str("reason"),
                details = it.strOrNull("details"),
                status = it.str("status"),
                createdAt = it.str("created_at"),
                targetPreview = it.strOrNull("target_preview"),
                targetAuthorId = it.strOrNull("target_author_id"),
                targetAuthorUsername = it.strOrNull("target_author_username"),
            )
        }

    suspend fun resolveReport(reportId: String, resolution: String, note: String?) {
        val params = buildJsonObject {
            put("p_report_id", reportId)
            put("p_resolution", resolution)
            if (!note.isNullOrBlank()) put("p_note", note.trim())
        }
        rpc("moderate_resolve_report", params)
    }

    suspend fun setContentHidden(targetType: String, targetId: String, hidden: Boolean, reason: String?) {
        val params = buildJsonObject {
            put("p_target_type", targetType)
            put("p_target_id", targetId)
            put("p_hidden", hidden)
            if (!reason.isNullOrBlank()) put("p_reason", reason.trim())
        }
        rpc("moderate_set_content_hidden", params)
    }

    suspend fun setUserSuspension(userId: String, suspended: Boolean, reason: String?) {
        val params = buildJsonObject {
            put("p_user_id", userId)
            put("p_suspended", suspended)
            if (!reason.isNullOrBlank()) put("p_reason", reason.trim())
        }
        rpc("moderate_set_user_suspension", params)
    }

    suspend fun updateReportStatus(reportId: String, status: String) {
        rpc("moderate_update_report_status", buildJsonObject {
            put("p_report_id", reportId)
            put("p_status", status)
        })
    }

    suspend fun adminPlatformOverview(): JsonObject? =
        parseJsonArray(rpc("admin_platform_overview")).firstOrNull()

    // ---------------------------------------------------------------------
    // Messages: shared content, typing, receipts
    // ---------------------------------------------------------------------

    suspend fun sendSharedMessage(
        conversationId: String,
        senderId: String,
        sharedType: String,
        sharedId: String,
        caption: String = "",
    ) {
        postgrest.from("chatty", "messages").insert(
            buildJsonObject {
                put("conversation_id", conversationId)
                put("sender_id", senderId)
                put("content", caption.trim())
                put("message_type", "shared")
                put("shared_type", sharedType)
                put("shared_id", sharedId)
            },
        )
    }

    suspend fun setTyping(conversationId: String, isTyping: Boolean) {
        rpc("set_typing", buildJsonObject {
            put("p_conversation_id", conversationId)
            put("p_is_typing", isTyping)
        })
    }

    suspend fun getTypingUsers(conversationId: String): List<String> =
        select("conversation_typing") { filter { eq("conversation_id", conversationId) } }
            .map { it.str("user_id") }
            .filter { it.isNotBlank() }

    suspend fun markConversationDelivered(conversationId: String) {
        rpc("mark_conversation_delivered", buildJsonObject { put("p_conversation_id", conversationId) })
    }

    // ---------------------------------------------------------------------
    // Friends, hidden users
    // ---------------------------------------------------------------------

    suspend fun fetchFriendStatus(targetId: String): String =
        rpcScalar("friend_status", buildJsonObject { put("p_target_id", targetId) }) ?: "none"

    suspend fun sendFriendRequest(targetId: String): String? =
        rpcScalar("send_friend_request", buildJsonObject { put("p_target_id", targetId) })

    suspend fun respondFriendRequest(requestId: String, accept: Boolean) {
        rpc("respond_friend_request", buildJsonObject {
            put("p_request_id", requestId)
            put("p_accept", accept)
        })
    }

    suspend fun cancelFriendRequest(targetId: String) {
        rpc("cancel_friend_request", buildJsonObject { put("p_target_id", targetId) })
    }

    suspend fun removeFriend(targetId: String) {
        rpc("remove_friend", buildJsonObject { put("p_target_id", targetId) })
    }

    suspend fun listFriendRequests(): List<FriendRequestRow> =
        rpcArray("list_friend_requests").map {
            FriendRequestRow(
                id = it.str("id"),
                requesterId = it.str("requester_id"),
                username = it.str("username"),
                displayName = it.str("display_name"),
                avatarUrl = it.strOrNull("avatar_url"),
                createdAt = it.str("created_at"),
            )
        }

    suspend fun listFriends(): List<SocialUser> =
        rpcArray("list_friends").map {
            SocialUser(
                id = it.str("id"),
                username = it.str("username"),
                displayName = it.str("display_name"),
                avatarUrl = it.strOrNull("avatar_url"),
                verified = it.bool("verified"),
            )
        }

    suspend fun isUserHidden(targetId: String): Boolean =
        rpcScalar("is_user_hidden", buildJsonObject { put("p_target_id", targetId) }) == "true"

    suspend fun hideUser(targetId: String) {
        rpc("hide_user", buildJsonObject { put("p_target_id", targetId) })
    }

    suspend fun unhideUser(targetId: String) {
        rpc("unhide_user", buildJsonObject { put("p_target_id", targetId) })
    }

    suspend fun listHiddenUsers(): List<SocialUser> =
        rpcArray("list_hidden_users").map {
            SocialUser(
                id = it.str("id"),
                username = it.str("username"),
                displayName = it.str("display_name"),
                avatarUrl = it.strOrNull("avatar_url"),
                verified = it.bool("verified"),
            )
        }

    // ---------------------------------------------------------------------
    // Shorts
    // ---------------------------------------------------------------------

    suspend fun fetchShortsFeed(
        limit: Int = 10,
        cursor: String? = null,
        hashtag: String? = null,
        authorId: String? = null,
    ): List<ShortItem> =
        rpcArray("get_shorts_feed", buildJsonObject {
            put("p_limit", limit)
            if (!cursor.isNullOrBlank()) put("p_cursor", cursor)
            if (!hashtag.isNullOrBlank()) put("p_hashtag", hashtag)
            if (!authorId.isNullOrBlank()) put("p_author_id", authorId)
        }).map { row ->
            val tags = (row["hashtags"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty()
            ShortItem(
                id = row.str("id"),
                authorId = row.str("author_id"),
                authorUsername = row.str("author_username"),
                authorDisplayName = row.str("author_display_name"),
                authorAvatarUrl = row.strOrNull("author_avatar_url"),
                authorVerified = row.bool("author_verified"),
                caption = row.strOrNull("caption"),
                videoUrl = row.str("video_url"),
                thumbnailUrl = row.strOrNull("thumbnail_url"),
                durationSeconds = row.strOrNull("duration_seconds")?.toDoubleOrNull(),
                viewsCount = row.int("views_count"),
                likesCount = row.int("likes_count"),
                commentsCount = row.int("comments_count"),
                sharesCount = row.int("shares_count"),
                createdAt = row.str("created_at"),
                likedByMe = row.bool("liked_by_me"),
                hashtags = tags,
            )
        }

    suspend fun fetchShort(shortId: String): ShortItem? {
        val row = runCatching {
            select("shorts") { filter { eq("id", shortId) }; limit(1) }.firstOrNull()
        }.getOrNull() ?: return null
        val authorId = row.str("author_id")
        val profile = runCatching {
            fetchProfileRow(authorId)
        }.getOrNull()
        val myLiked = runCatching {
            rpcArray("get_shorts_feed", buildJsonObject {
                put("p_limit", 50)
                put("p_author_id", authorId)
            }).firstOrNull { it.str("id") == shortId }?.bool("liked_by_me") ?: false
        }.getOrDefault(false)
        return ShortItem(
            id = row.str("id"),
            authorId = authorId,
            authorUsername = profile?.strOrNull("username") ?: "unknown",
            authorDisplayName = profile?.strOrNull("display_name") ?: "Unknown creator",
            authorAvatarUrl = profile?.strOrNull("avatar_url"),
            authorVerified = profile?.bool("verified") ?: false,
            caption = row.strOrNull("caption"),
            videoUrl = row.str("video_url"),
            thumbnailUrl = row.strOrNull("thumbnail_url"),
            durationSeconds = row.strOrNull("duration_seconds")?.toDoubleOrNull(),
            viewsCount = row.int("views_count"),
            likesCount = row.int("likes_count"),
            commentsCount = row.int("comments_count"),
            sharesCount = row.int("shares_count"),
            createdAt = row.str("created_at"),
            likedByMe = myLiked,
            hashtags = emptyList(),
        )
    }

    suspend fun getShortComments(shortId: String): List<ShortComment> =
        rpcArray("get_short_comments", buildJsonObject {
            put("p_short_id", shortId)
            put("p_limit", 100)
            put("p_offset", 0)
        }).map {
            ShortComment(
                id = it.str("id"),
                shortId = it.str("short_id"),
                authorId = it.str("author_id"),
                authorUsername = it.str("author_username"),
                authorDisplayName = it.str("author_display_name"),
                authorAvatarUrl = it.strOrNull("author_avatar_url"),
                content = it.str("content"),
                parentId = it.strOrNull("parent_id"),
                createdAt = it.str("created_at"),
            )
        }

    suspend fun createShort(
        videoPath: String,
        videoUrl: String,
        thumbnailUrl: String? = null,
        caption: String? = null,
        durationSeconds: Double? = null,
        visibility: String = "public",
    ): String =
        rpcScalar("create_short", buildJsonObject {
            put("p_video_path", videoPath)
            put("p_video_url", videoUrl)
            if (!thumbnailUrl.isNullOrBlank()) put("p_thumbnail_url", thumbnailUrl)
            if (!caption.isNullOrBlank()) put("p_caption", caption.trim())
            if (durationSeconds != null) put("p_duration_seconds", durationSeconds)
            put("p_visibility", visibility)
        }) ?: throw IllegalStateException("Short could not be created.")

    suspend fun deleteShort(shortId: String) {
        rpc("delete_short", buildJsonObject { put("p_short_id", shortId) })
    }

    suspend fun recordShortView(shortId: String, completed: Boolean = false) {
        rpc("record_short_view", buildJsonObject {
            put("p_short_id", shortId)
            put("p_completed", completed)
        })
    }

    suspend fun toggleShortLike(shortId: String): Boolean =
        rpcScalar("toggle_short_like", buildJsonObject { put("p_short_id", shortId) }) == "true"

    suspend fun addShortComment(shortId: String, content: String, parentId: String? = null): String =
        rpcScalar("add_short_comment", buildJsonObject {
            put("p_short_id", shortId)
            put("p_content", content.trim())
            if (!parentId.isNullOrBlank()) put("p_parent_id", parentId)
        }) ?: throw IllegalStateException("Comment could not be created.")

    suspend fun deleteShortComment(commentId: String) {
        rpc("delete_short_comment", buildJsonObject { put("p_comment_id", commentId) })
    }

    // ---------------------------------------------------------------------
    // Marketplace
    // ---------------------------------------------------------------------

    suspend fun fetchMarketplaceListings(
        query: String? = null,
        category: String? = null,
        country: String? = null,
        status: String? = null,
        limit: Int = 30,
        offset: Int = 0,
    ): List<MarketplaceListing> =
        rpcArray("get_marketplace_listings", buildJsonObject {
            if (!query.isNullOrBlank()) put("p_query", query.trim())
            if (!category.isNullOrBlank()) put("p_category", category)
            if (!country.isNullOrBlank()) put("p_country", country.trim())
            if (!status.isNullOrBlank()) put("p_status", status)
            put("p_limit", limit)
            put("p_offset", offset)
        }).map { row ->
            MarketplaceListing(
                id = row.str("id"),
                sellerId = row.str("seller_id"),
                sellerUsername = row.str("seller_username"),
                sellerDisplayName = row.str("seller_display_name"),
                sellerAvatarUrl = row.strOrNull("seller_avatar_url"),
                sellerVerified = row.bool("seller_verified"),
                title = row.str("title"),
                description = row.str("description"),
                category = row.str("category"),
                price = row.strOrNull("price")?.toDoubleOrNull() ?: 0.0,
                currency = row.str("currency"),
                country = row.strOrNull("country"),
                address = row.strOrNull("address"),
                phone = row.strOrNull("phone"),
                email = row.strOrNull("email"),
                contactPhoneVisible = row.bool("contact_phone_visible"),
                contactEmailVisible = row.bool("contact_email_visible"),
                status = row.str("status"),
                viewsCount = row.int("views_count"),
                coverUrl = row.strOrNull("cover_url"),
                mediaCount = row.int("media_count"),
                createdAt = row.str("created_at"),
                updatedAt = row.str("updated_at"),
            )
        }

    suspend fun fetchMarketplaceListing(listingId: String): MarketplaceListing? {
        fetchMarketplaceListings(limit = 60).firstOrNull { it.id == listingId }?.let { return it }
        val row = runCatching {
            select("marketplace_listings") { filter { eq("id", listingId) }; limit(1) }.firstOrNull()
        }.getOrNull() ?: return null
        val sellerId = row.str("seller_id")
        val profile = runCatching {
            fetchProfileRow(sellerId)
        }.getOrNull()
        return MarketplaceListing(
            id = row.str("id"),
            sellerId = sellerId,
            sellerUsername = profile?.strOrNull("username") ?: "unknown",
            sellerDisplayName = profile?.strOrNull("display_name") ?: "Unknown seller",
            sellerAvatarUrl = profile?.strOrNull("avatar_url"),
            sellerVerified = profile?.bool("verified") ?: false,
            title = row.str("title"),
            description = row.str("description"),
            category = row.str("category"),
            price = row.strOrNull("price")?.toDoubleOrNull() ?: 0.0,
            currency = row.strOrNull("currency") ?: "USD",
            country = row.strOrNull("country"),
            address = row.strOrNull("address"),
            phone = row.strOrNull("phone"),
            email = row.strOrNull("email"),
            contactPhoneVisible = row.bool("contact_phone_visible"),
            contactEmailVisible = row.bool("contact_email_visible"),
            status = row.strOrNull("status") ?: "available",
            viewsCount = row.int("views_count"),
            coverUrl = null,
            mediaCount = 0,
            createdAt = row.str("created_at"),
            updatedAt = row.str("updated_at"),
        )
    }

    suspend fun fetchListingMedia(listingId: String): List<MarketplaceMedia> =
        select("marketplace_media") {
            filter { eq("listing_id", listingId) }
            order("position", Order.ASCENDING)
        }.map {
            MarketplaceMedia(
                id = it.str("id"),
                listingId = it.str("listing_id"),
                mediaType = it.str("media_type"),
                storagePath = it.strOrNull("storage_path"),
                url = it.str("url"),
                position = it.int("position"),
            )
        }

    suspend fun createMarketplaceListing(
        title: String,
        description: String,
        category: String,
        price: Double,
        currency: String,
        country: String?,
        address: String?,
        phone: String?,
        email: String?,
        contactPhoneVisible: Boolean,
        contactEmailVisible: Boolean,
        media: List<Triple<String, String, String>> = emptyList(),
    ): String =
        rpcScalar("create_marketplace_listing", buildJsonObject {
            put("p_title", title.trim())
            put("p_description", description.trim())
            put("p_category", category.trim())
            put("p_price", price)
            put("p_currency", currency.trim().uppercase())
            if (!country.isNullOrBlank()) put("p_country", country.trim())
            if (!address.isNullOrBlank()) put("p_address", address.trim())
            if (!phone.isNullOrBlank()) put("p_phone", phone.trim())
            if (!email.isNullOrBlank()) put("p_email", email.trim())
            put("p_contact_phone_visible", contactPhoneVisible)
            put("p_contact_email_visible", contactEmailVisible)
            put("p_media", buildJsonArray {
                media.forEach { (mediaType, storagePath, url) ->
                    add(buildJsonObject {
                        put("media_type", mediaType)
                        put("storage_path", storagePath)
                        put("url", url)
                    })
                }
            })
        }) ?: throw IllegalStateException("Listing could not be created.")

    suspend fun updateMarketplaceListing(listingId: String, patch: JsonObject) {
        postgrest.from("chatty", "marketplace_listings").update(patch) {
            filter { eq("id", listingId) }
        }
    }

    suspend fun deleteMarketplaceListing(listingId: String) {
        postgrest.from("chatty", "marketplace_listings").delete {
            filter { eq("id", listingId) }
        }
    }

    suspend fun incrementMarketplaceViews(listingId: String) {
        rpc("increment_marketplace_views", buildJsonObject { put("p_listing_id", listingId) })
    }

    suspend fun addListingMedia(listingId: String, mediaType: String, storagePath: String, url: String, position: Int) {
        postgrest.from("chatty", "marketplace_media").insert(
            buildJsonObject {
                put("listing_id", listingId)
                put("media_type", mediaType)
                put("storage_path", storagePath)
                put("url", url)
                put("position", position)
            },
        )
    }

    suspend fun deleteListingMedia(mediaId: String) {
        postgrest.from("chatty", "marketplace_media").delete {
            filter { eq("id", mediaId) }
        }
    }

    // ---------------------------------------------------------------------
    // Jobs
    // ---------------------------------------------------------------------

    suspend fun fetchJobs(
        query: String? = null,
        category: String? = null,
        country: String? = null,
        employmentType: String? = null,
        status: String? = null,
        limit: Int = 30,
        offset: Int = 0,
    ): List<JobListing> =
        rpcArray("get_jobs", buildJsonObject {
            if (!query.isNullOrBlank()) put("p_query", query.trim())
            if (!category.isNullOrBlank()) put("p_category", category)
            if (!country.isNullOrBlank()) put("p_country", country.trim())
            if (!employmentType.isNullOrBlank()) put("p_employment_type", employmentType)
            if (!status.isNullOrBlank()) put("p_status", status)
            put("p_limit", limit)
            put("p_offset", offset)
        }).map { row ->
            JobListing(
                id = row.str("id"),
                employerId = row.str("employer_id"),
                employerUsername = row.str("employer_username"),
                employerDisplayName = row.str("employer_display_name"),
                employerAvatarUrl = row.strOrNull("employer_avatar_url"),
                employerVerified = row.bool("employer_verified"),
                title = row.str("title"),
                companyName = row.str("company_name"),
                description = row.str("description"),
                category = row.str("category"),
                country = row.strOrNull("country"),
                city = row.strOrNull("city"),
                employmentType = row.str("employment_type"),
                salaryMin = row.strOrNull("salary_min")?.toDoubleOrNull(),
                salaryMax = row.strOrNull("salary_max")?.toDoubleOrNull(),
                currency = row.strOrNull("currency"),
                requirements = row.strOrNull("requirements"),
                contactEmail = row.strOrNull("contact_email"),
                contactPhone = row.strOrNull("contact_phone"),
                applyUrl = row.strOrNull("apply_url"),
                applicationInstructions = row.strOrNull("application_instructions"),
                allowChattyApply = row.bool("allow_chatty_apply"),
                status = row.str("status"),
                expiresAt = row.strOrNull("expires_at"),
                createdAt = row.str("created_at"),
                updatedAt = row.str("updated_at"),
                myApplicationId = row.strOrNull("my_application_id"),
                myApplicationStatus = row.strOrNull("my_application_status"),
            )
        }

    suspend fun fetchJob(jobId: String): JobListing? {
        fetchJobs(limit = 60).firstOrNull { it.id == jobId }?.let { return it }
        val row = runCatching {
            select("jobs") { filter { eq("id", jobId) }; limit(1) }.firstOrNull()
        }.getOrNull() ?: return null
        val employerId = row.str("employer_id")
        val profile = runCatching {
            fetchProfileRow(employerId)
        }.getOrNull()
        val application = runCatching {
            select("job_applications") { filter { eq("job_id", jobId) }; limit(1) }.firstOrNull()
        }.getOrNull()
        return JobListing(
            id = row.str("id"),
            employerId = employerId,
            employerUsername = profile?.strOrNull("username") ?: "unknown",
            employerDisplayName = profile?.strOrNull("display_name") ?: "Unknown employer",
            employerAvatarUrl = profile?.strOrNull("avatar_url"),
            employerVerified = profile?.bool("verified") ?: false,
            title = row.str("title"),
            companyName = row.str("company_name"),
            description = row.str("description"),
            category = row.str("category"),
            country = row.strOrNull("country"),
            city = row.strOrNull("city"),
            employmentType = row.strOrNull("employment_type") ?: "full_time",
            salaryMin = row.strOrNull("salary_min")?.toDoubleOrNull(),
            salaryMax = row.strOrNull("salary_max")?.toDoubleOrNull(),
            currency = row.strOrNull("currency"),
            requirements = row.strOrNull("requirements"),
            contactEmail = row.strOrNull("contact_email"),
            contactPhone = row.strOrNull("contact_phone"),
            applyUrl = row.strOrNull("apply_url"),
            applicationInstructions = row.strOrNull("application_instructions"),
            allowChattyApply = row.bool("allow_chatty_apply"),
            status = row.strOrNull("status") ?: "open",
            expiresAt = row.strOrNull("expires_at"),
            createdAt = row.str("created_at"),
            updatedAt = row.str("updated_at"),
            myApplicationId = application?.strOrNull("id"),
            myApplicationStatus = application?.strOrNull("status"),
        )
    }

    suspend fun createJob(
        employerId: String,
        title: String,
        companyName: String,
        description: String,
        category: String,
        country: String?,
        city: String?,
        employmentType: String,
        salaryMin: Double?,
        salaryMax: Double?,
        currency: String,
        requirements: String?,
        contactEmail: String?,
        contactPhone: String?,
        applyUrl: String?,
        applicationInstructions: String?,
        allowChattyApply: Boolean,
        expiresAt: String? = null,
    ): String {
        val payload = buildJsonObject {
            put("employer_id", employerId)
            put("title", title.trim())
            put("company_name", companyName.trim())
            put("description", description.trim())
            put("category", category.trim())
            if (!country.isNullOrBlank()) put("country", country.trim())
            if (!city.isNullOrBlank()) put("city", city.trim())
            put("employment_type", employmentType)
            if (salaryMin != null) put("salary_min", salaryMin)
            if (salaryMax != null) put("salary_max", salaryMax)
            put("currency", currency.trim().uppercase().ifBlank { "USD" })
            if (!requirements.isNullOrBlank()) put("requirements", requirements.trim())
            if (!contactEmail.isNullOrBlank()) put("contact_email", contactEmail.trim())
            if (!contactPhone.isNullOrBlank()) put("contact_phone", contactPhone.trim())
            if (!applyUrl.isNullOrBlank()) put("apply_url", applyUrl.trim())
            if (!applicationInstructions.isNullOrBlank()) put("application_instructions", applicationInstructions.trim())
            put("allow_chatty_apply", allowChattyApply)
            if (!expiresAt.isNullOrBlank()) put("expires_at", expiresAt)
        }
        postgrest.from("chatty", "jobs").insert(payload)
        return fetchJobs(query = title.trim(), limit = 10).firstOrNull {
            it.employerId == employerId && it.title == title.trim()
        }?.id ?: throw IllegalStateException("Job was created but could not be reloaded.")
    }

    suspend fun updateJob(jobId: String, patch: JsonObject) {
        postgrest.from("chatty", "jobs").update(patch) {
            filter { eq("id", jobId) }
        }
    }

    suspend fun deleteJob(jobId: String) {
        postgrest.from("chatty", "jobs").delete {
            filter { eq("id", jobId) }
        }
    }

    suspend fun applyToJob(jobId: String, coverLetter: String?, resumeUrl: String?): String =
        rpcScalar("apply_to_job", buildJsonObject {
            put("p_job_id", jobId)
            if (!coverLetter.isNullOrBlank()) put("p_cover_letter", coverLetter.trim())
            if (!resumeUrl.isNullOrBlank()) put("p_resume_url", resumeUrl.trim())
        }) ?: throw IllegalStateException("Application could not be submitted.")

    suspend fun withdrawJobApplication(applicationId: String) {
        rpc("withdraw_job_application", buildJsonObject { put("p_application_id", applicationId) })
    }

    suspend fun updateJobApplicationStatus(applicationId: String, status: String) {
        rpc("update_job_application_status", buildJsonObject {
            put("p_application_id", applicationId)
            put("p_status", status)
        })
    }

    suspend fun listJobApplications(jobId: String): List<JobApplication> =
        rpcArray("list_job_applications", buildJsonObject { put("p_job_id", jobId) }).map {
            JobApplication(
                id = it.str("id"),
                jobId = it.str("job_id"),
                applicantId = it.str("applicant_id"),
                username = it.str("username"),
                displayName = it.str("display_name"),
                avatarUrl = it.strOrNull("avatar_url"),
                coverLetter = it.strOrNull("cover_letter"),
                resumeUrl = it.strOrNull("resume_url"),
                status = it.str("status"),
                createdAt = it.str("created_at"),
            )
        }

    // ---------------------------------------------------------------------
    // Row mappers
    // ---------------------------------------------------------------------

    private fun JsonObject.toProfileDetail(
        socialLinks: List<SocialLink> = SocialLinks.parse(this["social_links"]),
    ): ProfileDetail =
        ProfileDetail(
            id = str("id"),
            username = str("username"),
            displayName = strOrNull("display_name") ?: str("username"),
            bio = strOrNull("bio"),
            avatarUrl = strOrNull("avatar_url"),
            coverUrl = strOrNull("cover_url"),
            website = strOrNull("website"),
            location = strOrNull("location"),
            locationVisible = bool("location_visible"),
            isPrivate = bool("is_private"),
            verified = bool("verified"),
            isVip = bool("is_vip"),
            vipTitle = strOrNull("vip_title"),
            followersCount = int("followers_count"),
            followingCount = int("following_count"),
            createdAt = str("created_at"),
            socialLinks = socialLinks,
        )

    private fun JsonObject.toCommunity(): Community =
        Community(
            id = str("id"),
            slug = str("slug"),
            name = str("name"),
            description = strOrNull("description"),
            rules = strOrNull("rules"),
            avatarUrl = strOrNull("avatar_url"),
            coverUrl = strOrNull("cover_url"),
            isPrivate = bool("is_private"),
            membersCount = int("members_count"),
            ownerId = str("owner_id"),
            isMember = bool("is_member"),
        )

    // ---------------------------------------------------------------------
    // Verification
    // ---------------------------------------------------------------------

    suspend fun submitVerificationRequest(
        targetType: String,
        targetId: String,
        proofDocuments: String = "",
        category: String? = null,
        officialName: String? = null,
        accountUsername: String? = null,
        identificationInfo: String? = null,
        evidence: List<String> = emptyList(),
        reason: String? = null,
    ): String? {
        val params = buildJsonObject {
            put("p_target_type", targetType)
            put("p_target_id", targetId)
            put("p_proof_documents", proofDocuments)
            if (category != null) put("p_category", category)
            if (officialName != null) put("p_official_name", officialName)
            if (accountUsername != null) put("p_account_username", accountUsername)
            if (identificationInfo != null) put("p_identification_info", identificationInfo)
            put("p_evidence", buildJsonArray { evidence.forEach { add(JsonPrimitive(it)) } })
            if (reason != null) put("p_reason", reason)
        }
        return rpcScalar("submit_verification_request", params)
    }

    suspend fun fetchMyVerificationRequests(
        userId: String,
        targetType: String = "profile",
        targetId: String = userId,
    ): List<JsonObject> {
        return select("verification_requests") {
            filter { eq("user_id", userId) }
        }.filter { it.strOrNull("target_type") == targetType && it.strOrNull("target_id") == targetId }
    }

    suspend fun listVerificationRequests(status: String = "pending", limit: Int = 100): List<JsonObject> =
        rpcArray("list_verification_requests", buildJsonObject {
            put("p_status", status)
            put("p_limit", limit)
        })

    suspend fun reviewVerificationRequest(requestId: String, approve: Boolean, rejectionReason: String? = null): Boolean {
        val params = buildJsonObject {
            put("p_request_id", requestId)
            put("p_approve", approve)
            if (rejectionReason != null) put("p_rejection_reason", rejectionReason)
        }
        rpc("review_verification_request", params)
        return true
    }


    // ---------------------------------------------------------------------
    // Pages
    // ---------------------------------------------------------------------

    suspend fun fetchPages(query: String? = null): List<PageSummary> =
        select("pages") {
            if (!query.isNullOrBlank()) filter { ilike("name", "%$query%") }
            order("name", io.github.jan.supabase.postgrest.query.Order.ASCENDING)
            limit(50)
        }.map { it.toPageSummary() }

    suspend fun fetchPageById(pageId: String): PageSummary? =
        select("pages") { filter { eq("id", pageId) }; limit(1) }.firstOrNull()?.toPageSummary()

    suspend fun fetchMyPages(userId: String): List<JsonObject> =
        select("pages") { filter { eq("owner_id", userId) } }

    suspend fun createPage(
        name: String,
        username: String,
        description: String?,
        category: String?,
        website: String? = null,
        contactInfo: String? = null,
        isPrivate: Boolean = false,
    ): String? {
        val params = buildJsonObject {
            put("p_name", name)
            put("p_username", username)
            if (description != null) put("p_description", description)
            if (category != null) put("p_category", category)
            if (!contactInfo.isNullOrBlank()) put("p_contact_info", contactInfo) else put("p_contact_info", null as String?)
            if (!website.isNullOrBlank()) put("p_website", website) else put("p_website", null as String?)
            put("p_is_private", isPrivate)
        }
        return rpcScalar("create_page", params)
    }

    suspend fun fetchPageRole(pageId: String, userId: String): String? =
        select("page_members") {
            filter {
                eq("page_id", pageId)
                eq("user_id", userId)
            }
            limit(1)
        }.firstOrNull()?.strOrNull("role")

    suspend fun updatePage(pageId: String, patch: JsonObject) {
        rpc(
            "update_page",
            buildJsonObject {
                put("p_page_id", pageId)
                put("p_patch", patch)
            },
        )
    }

    suspend fun uploadPageImage(
        pageId: String,
        userId: String,
        kind: String,
        bytes: ByteArray,
        mime: String,
        extension: String,
    ): String {
        val bucket = if (kind == "avatar") "avatars" else "covers"
        val uploaded = uploadPublicMedia(bucket, userId, bytes, mime, extension)
        val patch = buildJsonObject {
            if (kind == "avatar") put("avatar_url", uploaded.url) else put("cover_url", uploaded.url)
        }
        updatePage(pageId, patch)
        return uploaded.url
    }

    suspend fun followPage(pageId: String) {
        rpc("follow_page", buildJsonObject { put("p_page_id", pageId) })
    }

    suspend fun unfollowPage(pageId: String, userId: String) {
        rpc("unfollow_page", buildJsonObject { put("p_page_id", pageId) })
    }

    suspend fun deletePage(pageId: String) {
        rpc("delete_page", buildJsonObject { put("p_page_id", pageId) })
    }

    suspend fun fetchPageMembers(pageId: String): List<PageMember> {
        val rows = rpcArray("get_page_members", buildJsonObject { put("p_page_id", pageId) })
        if (rows.isEmpty()) return emptyList()
        val profiles = fetchAuthorMap(rows.map { it.str("user_id") }.toSet())
        return rows.map { row ->
            val userId = row.str("user_id")
            val profile = profiles[userId]
            PageMember(
                userId = userId,
                username = row.strOrNull("username") ?: profile?.username ?: "unknown",
                displayName = row.strOrNull("display_name") ?: profile?.displayName ?: "Unavailable account",
                avatarUrl = row.strOrNull("avatar_url") ?: profile?.avatarUrl,
                role = row.strOrNull("role") ?: "follower",
            )
        }
    }

    suspend fun setPageMemberRole(pageId: String, userId: String, role: String) {
        rpc(
            "set_page_member_role",
            buildJsonObject {
                put("p_page_id", pageId)
                put("p_user_id", userId)
                put("p_role", role)
            },
        )
    }

    suspend fun removePageMember(pageId: String, userId: String) {
        rpc(
            "remove_page_member",
            buildJsonObject {
                put("p_page_id", pageId)
                put("p_user_id", userId)
            },
        )
    }

    // ---------------------------------------------------------------------
    // Hashtags Overview & Results
    // ---------------------------------------------------------------------
    suspend fun fetchHashtagOverview(tag: String): HashtagOverview {
        val normalized = tag.trim().removePrefix("#").lowercase()
        val jsonStr = rpc("get_hashtag_overview", buildJsonObject { put("p_hashtag", normalized) })
        val obj = parseJsonObject(jsonStr)
        return HashtagOverview(
            tag = obj.strOrNull("tag") ?: normalized,
            postCount = obj.long("post_count"),
            shortCount = obj.long("short_count"),
            totalCount = obj.long("total_count"),
            weeklyCount = obj.long("weekly_count"),
            trendingScore = obj.double("trending_score"),
            rank = obj.longOrNull("rank"),
        )
    }

    suspend fun fetchHashtagPosts(viewerId: String?, tag: String, limit: Int = 30): List<Post> {
        val normalized = tag.trim().removePrefix("#").lowercase()
        val rows = parseJsonArray(
            rpc("get_hashtag_posts", buildJsonObject {
                put("p_hashtag", normalized)
                put("p_limit", limit)
                put("p_offset", 0)
            })
        )
        return hydratePosts(rows, viewerId, true)
    }

    // ---------------------------------------------------------------------
    // Presence Session & Status
    // ---------------------------------------------------------------------
    suspend fun presenceHeartbeat(
        sessionId: String,
        platform: String = "android",
        authSessionId: String? = currentAuthSessionId(),
    ): String =
        rpc("presence_heartbeat", buildJsonObject {
            put("p_session_id", sessionId)
            put("p_platform", platform)
            if (!authSessionId.isNullOrBlank()) put("p_auth_session_id", authSessionId)
        })

    fun currentAuthSessionId(): String? =
        authSessionIdFromToken(SupabaseClientInstance.client.auth.currentSessionOrNull()?.accessToken)

    suspend fun listMySessions(): List<ActiveSession> =
        rpcArray("list_my_sessions").map {
            ActiveSession(
                sessionId = it.str("session_id"),
                authSessionId = it.strOrNull("auth_session_id"),
                platform = it.strOrNull("platform") ?: "android",
                createdAt = it.str("created_at"),
                lastSeenAt = it.str("last_seen_at"),
                isCurrent = it.bool("is_current"),
            )
        }

    suspend fun revokeMySession(authSessionId: String, currentAuthSessionId: String?): Boolean =
        rpcScalar(
            "revoke_my_session",
            buildJsonObject {
                put("p_auth_session_id", authSessionId)
                if (!currentAuthSessionId.isNullOrBlank()) {
                    put("p_current_auth_session_id", currentAuthSessionId)
                }
            },
        ) == "true"

    suspend fun clearOtherPresenceSessions(currentAuthSessionId: String?) {
        runCatching {
            rpc(
                "clear_other_presence_sessions",
                buildJsonObject {
                    if (!currentAuthSessionId.isNullOrBlank()) {
                        put("p_current_auth_session_id", currentAuthSessionId)
                    }
                },
            )
        }
    }

    suspend fun presenceEnd(sessionId: String) {
        runCatching {
            rpc("presence_end", buildJsonObject { put("p_session_id", sessionId) })
        }
    }

    suspend fun getUserPresenceStatus(userId: String): UserPresenceStatus {
        val jsonStr = rpc("get_user_presence_status", buildJsonObject { put("p_user_id", userId) })
        val obj = parseJsonObject(jsonStr)
        return UserPresenceStatus(
            userId = obj.str("user_id"),
            online = obj.bool("online"),
            lastSeenAt = obj.strOrNull("last_seen_at"),
            onlineVisible = obj.bool("online_visible"),
            lastSeenVisible = obj.bool("last_seen_visible"),
        )
    }

    // ---------------------------------------------------------------------
    // Verification Workflows (Request Info & Respond Info)
    // ---------------------------------------------------------------------
    suspend fun requestVerificationInfo(requestId: String, message: String): Boolean {
        rpc("request_verification_info", buildJsonObject {
            put("p_request_id", requestId)
            put("p_message", message)
        })
        return true
    }

    suspend fun respondVerificationRequest(requestId: String, response: String): Boolean {
        rpc("respond_verification_request", buildJsonObject {
            put("p_request_id", requestId)
            put("p_response", response)
        })
        return true
    }

    suspend fun getVerificationRequestEvents(requestId: String): List<VerificationEvent> {
        val rows = parseJsonArray(
            rpc("get_verification_request_events", buildJsonObject { put("p_request_id", requestId) })
        )
        return rows.map { row ->
            VerificationEvent(
                id = row.str("id"),
                requestId = row.str("request_id"),
                actorId = row.strOrNull("actor_id"),
                actorUsername = row.strOrNull("actor_username"),
                eventType = row.str("event_type"),
                message = row.strOrNull("message"),
                createdAt = row.str("created_at"),
            )
        }
    }




    suspend fun submitUserReport(
        category: String,
        subject: String,
        description: String,
        screenshotUrl: String? = null,
    ): Boolean {
        rpc("submit_user_report", buildJsonObject {
            put("p_category", category)
            put("p_subject", subject.trim())
            put("p_description", description.trim())
            put("p_platform", "android")
            put("p_app_version", chatty.techvisiondz.com.BuildConfig.VERSION_NAME)
            put("p_screenshot_url", screenshotUrl)
        })
        return true
    }

    suspend fun uploadReportScreenshot(userId: String, bytes: ByteArray, fileName: String): String {
        if (bytes.size > 5 * 1024 * 1024) {
            throw IllegalArgumentException("Screenshot file size must not exceed 5 MB.")
        }
        val uploaded = uploadPublicMedia("report-attachments", userId, bytes, "image/png", "png")
        return uploaded.url
    }

    private fun JsonObject.toPageSummary(): PageSummary =
        PageSummary(
            id = str("id"),
            name = str("name"),
            username = str("username"),
            description = strOrNull("description"),
            ownerId = str("owner_id"),
            isOwnerPage = bool("is_owner_page"),
            verified = bool("verified"),
            avatarUrl = strOrNull("avatar_url"),
            coverUrl = strOrNull("cover_url"),
            category = strOrNull("category"),
            website = strOrNull("website"),
            contactInfo = strOrNull("contact_info"),
            isPrivate = bool("is_private"),
            followersCount = int("followers_count"),
        )

}
