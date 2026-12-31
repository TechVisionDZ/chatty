package chatty.techvisiondz.com.feature.profile.presentation

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.FollowListUser
import chatty.techvisiondz.com.core.model.FollowRequest
import chatty.techvisiondz.com.core.model.Post
import chatty.techvisiondz.com.core.model.ProfileDetail
import chatty.techvisiondz.com.core.model.SocialLink
import chatty.techvisiondz.com.core.model.VerificationApplication
import chatty.techvisiondz.com.core.ui.extensionForMime
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive

/** UI state for the User Profile screen. */
data class UserProfileUiState(
    val viewerId: String = "",
    val profile: ProfileDetail? = null,
    val posts: List<Post> = emptyList(),
    val savedPosts: List<Post> = emptyList(),
    val followList: List<FollowListUser> = emptyList(),
    val followRequests: List<FollowRequest> = emptyList(),
    val followStatus: String = "none",
    val blockedByMe: Boolean = false,
    val mutedByMe: Boolean = false,
    val friendStatus: String = "none",
    val hiddenByMe: Boolean = false,
    val isOwnProfile: Boolean = false,
    val isModerator: Boolean = false,
    val verificationRequests: List<VerificationApplication> = emptyList(),
    val tab: String = "posts",
    val isLoading: Boolean = false,
    val isActionBusy: Boolean = false,
    val errorMessage: String? = null,
    val message: String? = null,
)

/** ViewModel managing user profile state and interactions. */
class UserProfileViewModel(
    private val userId: String,
    private val viewerId: String,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(
        UserProfileUiState(viewerId = viewerId, isOwnProfile = userId == viewerId, isLoading = true),
    )
    val uiState: StateFlow<UserProfileUiState> = _uiState.asStateFlow()

    init {
        load()
    }

    fun load() {
        _uiState.update { it.copy(isLoading = true, errorMessage = null) }
        viewModelScope.launch {
            runCatching {
                val profile = if (userId == viewerId) repo.fetchMyProfile() else repo.fetchProfile(userId)
                val own = userId == viewerId
                val posts = runCatching { repo.fetchFeed(viewerId, authorId = userId) }.getOrDefault(emptyList())
                val followStatus = if (own) "none" else runCatching { repo.fetchFollowStatus(viewerId, userId) }.getOrDefault("none")
                val blocked = if (own) false else runCatching { repo.isBlockedByMe(viewerId, userId) }.getOrDefault(false)
                val muted = if (own) false else runCatching { repo.isMutedByMe(viewerId, userId) }.getOrDefault(false)
                val friend = if (own) "none" else runCatching { repo.fetchFriendStatus(userId) }.getOrDefault("none")
                val hidden = if (own) false else runCatching { repo.isUserHidden(userId) }.getOrDefault(false)
                val requests = if (own) runCatching { repo.incomingFollowRequests(50) }.getOrDefault(emptyList()) else emptyList()
                val roles = if (own) runCatching { repo.fetchMyRoles(viewerId) }.getOrDefault(emptySet()) else emptySet()
                val verificationRequests = if (own) { runCatching { repo.fetchMyVerificationRequests(userId, "profile", userId).map { it.toVerificationApplication() } }.getOrDefault(emptyList()) } else { emptyList<VerificationApplication>() }
                ProfileBundle(profile, posts, followStatus, blocked, muted, friend, hidden, requests, roles, verificationRequests)
            }.onSuccess { bundle ->
                _uiState.update {
                    it.copy(
                        profile = bundle.profile,
                        posts = bundle.posts,
                        followStatus = bundle.followStatus,
                        blockedByMe = bundle.blocked,
                        mutedByMe = bundle.muted,
                        friendStatus = bundle.friendStatus,
                        hiddenByMe = bundle.hidden,
                        followRequests = bundle.requests,
                        verificationRequests = bundle.verificationRequests,
                        isModerator = bundle.roles.contains("moderator") || bundle.roles.contains("admin"),
                        isLoading = false,
                        errorMessage = null,
                    )
                }
            }.onFailure { cause ->
                _uiState.update { it.copy(isLoading = false, errorMessage = cause.userMessage()) }
            }
        }
    }

    private data class ProfileBundle(
        val profile: ProfileDetail?,
        val posts: List<Post>,
        val followStatus: String,
        val blocked: Boolean,
        val muted: Boolean,
        val friendStatus: String,
        val hidden: Boolean,
        val requests: List<FollowRequest>,
        val roles: Set<String>,
        val verificationRequests: List<VerificationApplication>,
    )

    fun selectTab(tab: String) {
        _uiState.update { it.copy(tab = tab) }
        viewModelScope.launch {
            runCatching {
                when (tab) {
                    "followers" -> repo.fetchFollowList(userId, "followers")
                    "following" -> repo.fetchFollowList(userId, "following")
                    "saved" -> emptyList()
                    else -> emptyList()
                }
            }.onSuccess { list ->
                _uiState.update { it.copy(followList = list) }
            }.onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
            if (tab == "saved") {
                runCatching { repo.fetchBookmarkedPosts(viewerId) }
                    .onSuccess { list -> _uiState.update { it.copy(savedPosts = list) } }
                    .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
            }
        }
    }

    private fun act(block: suspend () -> Unit) {
        if (_uiState.value.isActionBusy) return
        _uiState.update { it.copy(isActionBusy = true) }
        viewModelScope.launch {
            runCatching { block() }
                .onSuccess { _uiState.update { it.copy(isActionBusy = false) } }
                .onFailure { cause -> _uiState.update { it.copy(isActionBusy = false, message = cause.userMessage()) } }
        }
    }

    fun toggleFollow() = act {
        val current = _uiState.value.followStatus
        if (current == "none") {
            val status = repo.followUser(userId)
            _uiState.update { state ->
                state.copy(
                    followStatus = status,
                    profile = state.profile?.let {
                        it.copy(followersCount = it.followersCount + if (status == "accepted") 1 else 0)
                    },
                    message = if (status == "pending") "Follow request sent." else "Now following.",
                )
            }
        } else {
            repo.unfollowUser(userId)
            _uiState.update { state ->
                state.copy(
                    followStatus = "none",
                    profile = state.profile?.let { it.copy(followersCount = (it.followersCount - 1).coerceAtLeast(0)) },
                    message = "Unfollowed.",
                )
            }
        }
    }

    fun toggleBlock() = act {
        if (_uiState.value.blockedByMe) {
            repo.unblockUser(userId)
            _uiState.update { it.copy(blockedByMe = false, message = "User unblocked.") }
        } else {
            repo.blockUser(userId)
            _uiState.update { it.copy(blockedByMe = true, followStatus = "none", message = "User blocked.") }
        }
        load()
    }

    fun toggleMute() = act {
        if (_uiState.value.mutedByMe) {
            repo.unmuteUser(userId)
            _uiState.update { it.copy(mutedByMe = false, message = "User unmuted.") }
        } else {
            repo.muteUser(userId)
            _uiState.update { it.copy(mutedByMe = true, message = "User muted.") }
        }
    }

    fun toggleFriend() = act {
        when (_uiState.value.friendStatus) {
            "friends" -> {
                repo.removeFriend(userId)
                _uiState.update { it.copy(friendStatus = "none", message = "Friend removed.") }
            }
            "pending_out" -> {
                repo.cancelFriendRequest(userId)
                _uiState.update { it.copy(friendStatus = "none", message = "Friend request cancelled.") }
            }
            "pending_in" -> {
                val request = repo.listFriendRequests().firstOrNull { it.requesterId == userId }
                if (request == null) {
                    _uiState.update { it.copy(friendStatus = "none", message = "Friend request not found.") }
                } else {
                    repo.respondFriendRequest(request.id, true)
                    _uiState.update { it.copy(friendStatus = "friends", message = "Friend request accepted.") }
                }
            }
            else -> {
                repo.sendFriendRequest(userId)
                _uiState.update { it.copy(friendStatus = "pending_out", message = "Friend request sent.") }
            }
        }
    }

    fun toggleHide() = act {
        if (_uiState.value.hiddenByMe) {
            repo.unhideUser(userId)
            _uiState.update { it.copy(hiddenByMe = false, message = "Account unhidden.") }
        } else {
            repo.hideUser(userId)
            _uiState.update { it.copy(hiddenByMe = true, message = "Account hidden from your feeds.") }
        }
    }

    fun report(reason: String, details: String) = act {
        repo.reportContent("user", userId, reason, details)
        _uiState.update { it.copy(message = "Report submitted.") }
    }

    fun requestVerification(
        category: String?,
        officialName: String?,
        accountUsername: String?,
        identificationInfo: String?,
        evidence: List<String>,
        reason: String?,
    ) = act {
        repo.submitVerificationRequest(
            targetType = "profile",
            targetId = userId,
            proofDocuments = evidence.joinToString("\n"),
            category = category,
            officialName = officialName,
            accountUsername = accountUsername,
            identificationInfo = identificationInfo,
            evidence = evidence,
            reason = reason,
        )
        _uiState.update { it.copy(message = "Verification request submitted.") }
        load()
    }

    fun acceptRequest(followerId: String) = act {
        repo.acceptFollowRequest(followerId)
        load()
    }

    fun rejectRequest(followerId: String) = act {
        repo.rejectFollowRequest(followerId)
        load()
    }

    fun saveProfile(
        displayName: String,
        bio: String,
        website: String,
        location: String,
        locationVisible: Boolean,
        isPrivate: Boolean,
        socialLinks: List<SocialLink>,
    ) = act {
        repo.updateProfile(
            userId = viewerId,
            displayName = displayName.trim(),
            bio = bio.trim(),
            website = website.trim(),
            location = location.trim(),
            locationVisible = locationVisible,
            isPrivate = isPrivate,
            socialLinks = socialLinks,
        )
        _uiState.update { it.copy(message = "Profile updated.") }
        load()
    }

    fun uploadImage(kind: String, bytes: ByteArray, mime: String) {
        if (_uiState.value.isActionBusy) return
        _uiState.update { it.copy(isActionBusy = true) }
        viewModelScope.launch {
            runCatching {
                val bucket = if (kind == "avatar") "avatars" else "covers"
                val uploaded = repo.uploadPublicMedia(bucket, viewerId, bytes, mime, extensionForMime(mime))
                if (kind == "avatar") repo.updateProfile(viewerId, avatarUrl = uploaded.url)
                else repo.updateProfile(viewerId, coverUrl = uploaded.url)
            }.onSuccess {
                _uiState.update { it.copy(isActionBusy = false, message = "${kind.replaceFirstChar { it.uppercase() }} updated.") }
                load()
            }.onFailure { cause ->
                _uiState.update { it.copy(isActionBusy = false, message = cause.userMessage()) }
            }
        }
    }

    fun startConversation(onOpen: (String, String) -> Unit) {
        viewModelScope.launch {
            runCatching { repo.getOrCreateDirectConversation(userId) }
                .onSuccess { conversationId ->
                    onOpen(conversationId, _uiState.value.profile?.displayName ?: "Direct message")
                }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    private fun updatePostInState(postId: String, transform: (Post) -> Post) {
        _uiState.update { state ->
            state.copy(
                posts = state.posts.map { p -> if (p.id == postId) transform(p) else if (p.repost?.id == postId) p.copy(repost = transform(p.repost)) else p },
                savedPosts = state.savedPosts.map { p -> if (p.id == postId) transform(p) else p },
            )
        }
    }

    private fun target(post: Post): Post = if (post.repostOf != null && post.content.isBlank()) post.repost ?: post else post

    fun toggleLike(post: Post) {
        val actual = target(post)
        viewModelScope.launch {
            runCatching { repo.togglePostLike(actual.id, viewerId, actual.liked) }
                .onSuccess {
                    updatePostInState(actual.id) {
                        it.copy(liked = !it.liked, likesCount = (it.likesCount + if (it.liked) -1 else 1).coerceAtLeast(0))
                    }
                }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun toggleBookmark(post: Post) {
        val actual = target(post)
        viewModelScope.launch {
            runCatching { repo.toggleBookmark(actual.id, viewerId, actual.bookmarked) }
                .onSuccess {
                    updatePostInState(actual.id) { it.copy(bookmarked = !it.bookmarked) }
                }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun repost(post: Post) {
        val actual = target(post)
        viewModelScope.launch {
            runCatching {
                if (actual.repostOf != null && actual.authorId == viewerId) repo.unrepost(actual.repostOf, viewerId) else repo.repost(actual.id)
            }.onSuccess { load() }.onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun deletePost(post: Post) {
        val actual = target(post)
        viewModelScope.launch {
            runCatching { repo.deletePost(actual.id) }
                .onSuccess { load() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun reportPost(post: Post, reason: String, details: String) {
        viewModelScope.launch {
            runCatching { repo.reportContent("post", target(post).id, reason, details) }
                .onSuccess { _uiState.update { it.copy(message = "Report submitted.") } }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun vote(optionId: String, post: Post) {
        val actual = target(post)
        if (actual.votedOptionId == optionId) return
        viewModelScope.launch {
            runCatching { repo.votePoll(optionId) }.onSuccess { load() }
                .onFailure { cause -> _uiState.update { it.copy(message = cause.userMessage()) } }
        }
    }

    fun clearMessage() = _uiState.update { it.copy(message = null) }
}

private fun JsonObject.toVerificationApplication(): VerificationApplication =
    VerificationApplication(
        id = this["id"]?.jsonPrimitive?.contentOrNull.orEmpty(),
        status = this["status"]?.jsonPrimitive?.contentOrNull.orEmpty(),
        category = this["category"]?.jsonPrimitive?.contentOrNull,
        officialName = this["official_name"]?.jsonPrimitive?.contentOrNull,
        accountUsername = this["account_username"]?.jsonPrimitive?.contentOrNull,
        identificationInfo = this["identification_info"]?.jsonPrimitive?.contentOrNull,
        evidence = this["evidence"]?.jsonArray?.mapNotNull { it.jsonPrimitive.contentOrNull } ?: emptyList(),
        reason = this["reason"]?.jsonPrimitive?.contentOrNull,
        rejectionReason = this["rejection_reason"]?.jsonPrimitive?.contentOrNull,
        createdAt = this["created_at"]?.jsonPrimitive?.contentOrNull,
        reviewedAt = this["reviewed_at"]?.jsonPrimitive?.contentOrNull,
    )
