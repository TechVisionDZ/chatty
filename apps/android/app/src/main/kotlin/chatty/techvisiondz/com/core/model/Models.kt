package chatty.techvisiondz.com.core.model

data class Author(
    val id: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
    val verified: Boolean = false,
    val isPrivate: Boolean = false,
    val isVip: Boolean = false,
    val vipTitle: String? = null,
)

data class PostMedia(
    val id: String,
    val mediaType: String,
    val storagePath: String,
    val url: String,
    val thumbnailUrl: String?,
    val altText: String?,
    val position: Int,
)

data class PollOption(
    val id: String,
    val optionText: String,
    val votesCount: Int,
    val position: Int,
)

data class Post(
    val id: String,
    val authorId: String,
    val content: String,
    val visibility: String,
    val communityId: String?,
    val pageId: String? = null,
    val repostOf: String?,
    val quotedPostId: String?,
    val linkUrl: String?,
    val linkTitle: String?,
    val linkDescription: String?,
    val linkImage: String?,
    val location: String?,
    val likesCount: Int,
    val commentsCount: Int,
    val repostsCount: Int,
    val createdAt: String,
    val editedAt: String?,
    val isHidden: Boolean,
    val isArchived: Boolean = false,
    val isAnonymous: Boolean = false,
    val sharesCount: Int = 0,
    val author: Author,
    val media: List<PostMedia> = emptyList(),
    val poll: List<PollOption> = emptyList(),
    val liked: Boolean = false,
    val bookmarked: Boolean = false,
    val votedOptionId: String? = null,
    val repost: Post? = null,
    val quoted: Post? = null,
    val recommendationReason: String? = null,
    val recommendationTopics: List<String> = emptyList(),
    val reactions: List<PostReactionSummary> = emptyList(),
    val myReaction: String? = null,
)

data class PostReactionSummary(val type: String, val count: Int)

data class RevealedAuthor(
    val authorId: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
)

data class Comment(
    val id: String,
    val postId: String,
    val authorId: String,
    val parentId: String?,
    val content: String,
    val likesCount: Int,
    val createdAt: String,
    val author: Author,
    val liked: Boolean = false,
)

data class Story(
    val id: String,
    val authorId: String,
    val mediaType: String,
    val url: String,
    val caption: String?,
    val privacy: String,
    val createdAt: String,
    val expiresAt: String,
    val author: Author,
    val seen: Boolean,
)

data class SocialLink(
    val platform: String,
    val url: String,
)

data class ProfileDetail(
    val id: String,
    val username: String,
    val displayName: String,
    val bio: String?,
    val avatarUrl: String?,
    val coverUrl: String?,
    val website: String?,
    val location: String?,
    val locationVisible: Boolean,
    val isPrivate: Boolean,
    val verified: Boolean,
    val isVip: Boolean = false,
    val vipTitle: String? = null,
    val followersCount: Int,
    val followingCount: Int,
    val createdAt: String,
    val socialLinks: List<SocialLink> = emptyList(),
)

data class SearchUserRow(
    val id: String,
    val username: String,
    val displayName: String,
    val bio: String?,
    val avatarUrl: String?,
    val isPrivate: Boolean,
    val followersCount: Int,
    val followingCount: Int,
    val relationshipStatus: String,
)

data class SuggestedUser(
    val id: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
    val followersCount: Int,
    val mutualCount: Int,
)

data class FollowListUser(
    val id: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
    val bio: String?,
    val isPrivate: Boolean,
    val verified: Boolean,
)

data class FollowRequest(
    val followerId: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
)

data class TrendingTag(val tag: String, val postCount: Int)

data class Community(
    val id: String,
    val slug: String,
    val name: String,
    val description: String?,
    val rules: String? = null,
    val avatarUrl: String?,
    val coverUrl: String?,
    val isPrivate: Boolean,
    val membersCount: Int,
    val ownerId: String,
    val isMember: Boolean = false,
    val membershipRole: String? = null,
    val membershipStatus: String? = null,
)

data class CommunityInvitation(
    val id: String,
    val communityId: String,
    val communityName: String,
    val inviterName: String,
)

data class Member(
    val id: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
    val role: String = "member",
)

data class PageMember(
    val userId: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
    val role: String,
)

data class CommunityMember(
    val userId: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
    val role: String,
    val status: String,
)

data class ConversationItem(
    val id: String,
    val kind: String,
    val title: String,
    val avatarUrl: String?,
    val lastMessage: String,
    val lastMessageAt: String,
    val unreadCount: Int,
    val isMuted: Boolean,
    val members: List<Member>,
)

data class MessageReaction(val messageId: String, val userId: String, val emoji: String)

data class Message(
    val id: String,
    val conversationId: String,
    val senderId: String,
    val senderName: String,
    val senderAvatar: String?,
    val content: String,
    val messageType: String,
    val attachmentPath: String?,
    val attachmentUrl: String?,
    val attachmentName: String?,
    val attachmentMime: String?,
    val sharedType: String? = null,
    val sharedId: String? = null,
    val createdAt: String,
    val editedAt: String?,
    val deletedAt: String?,
    val reactions: List<MessageReaction> = emptyList(),
)

data class NotificationItem(
    val id: String,
    val type: String,
    val groupType: String,
    val actorName: String?,
    val actorAvatar: String?,
    val entityType: String?,
    val entityId: String?,
    val isRead: Boolean,
    val createdAt: String,
)

data class UserPreferences(
    val userId: String,
    val theme: String = "system",
    val emailNotifications: Boolean = true,
    val pushNotifications: Boolean = false,
    val inAppNotifications: Boolean = true,
    val allowMentions: String = "everyone",
    val allowMessages: String = "everyone",
    val showActivityStatus: Boolean = false,
)

data class ContentPreferences(
    val userId: String,
    val interests: List<String> = emptyList(),
    val customInterests: List<String> = emptyList(),
    val preferEducational: Boolean = true,
    val preferInformative: Boolean = true,
    val preferTechScience: Boolean = false,
    val preferFollowedSources: Boolean = true,
    val discoverNewCreators: Boolean = true,
    val preferDiversity: Boolean = true,
    val filterStrength: String = "medium",
    val hiddenCategories: List<String> = emptyList(),
    val showExplanations: Boolean = true,
)

data class ContentFeedbackRecord(
    val id: String,
    val feedback: String,
    val postId: String?,
    val authorId: String?,
    val topic: String?,
    val createdAt: String,
    val authorUsername: String?,
    val authorDisplayName: String?,
    val authorAvatarUrl: String?,
    val postPreview: String?,
)

data class RecommendedPage(
    val id: String,
    val name: String,
    val username: String,
    val description: String?,
    val avatarUrl: String?,
    val category: String?,
    val followersCount: Int,
    val reason: String,
)

data class RecommendedGroup(
    val id: String,
    val name: String,
    val slug: String,
    val description: String?,
    val avatarUrl: String?,
    val membersCount: Int,
    val reason: String,
)

data class RecommendedAccount(
    val id: String,
    val username: String,
    val displayName: String,
    val bio: String?,
    val avatarUrl: String?,
    val verified: Boolean,
    val followersCount: Int,
    val mutualCount: Int,
    val reason: String,
)

data class BlockedOrMutedUser(
    val id: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
)

data class ModerationReport(
    val id: String,
    val targetType: String,
    val targetId: String,
    val reason: String,
    val details: String?,
    val status: String,
    val createdAt: String,
    val targetPreview: String?,
    val targetAuthorId: String? = null,
    val targetAuthorUsername: String? = null,
)

data class UploadedMedia(val storagePath: String, val url: String)

data class VerificationApplication(
    val id: String,
    val status: String,
    val category: String? = null,
    val officialName: String? = null,
    val accountUsername: String? = null,
    val identificationInfo: String? = null,
    val evidence: List<String> = emptyList(),
    val reason: String? = null,
    val rejectionReason: String? = null,
    val createdAt: String? = null,
    val reviewedAt: String? = null,
)

data class PageSummary(
    val id: String,
    val name: String,
    val username: String,
    val description: String? = null,
    val ownerId: String = "",
    val isOwnerPage: Boolean = false,
    val verified: Boolean = false,
    val avatarUrl: String? = null,
    val coverUrl: String? = null,
    val category: String? = null,
    val website: String? = null,
    val contactInfo: String? = null,
    val isPrivate: Boolean = false,
    val followersCount: Int = 0,
)

data class ShortItem(
    val id: String,
    val authorId: String,
    val authorUsername: String,
    val authorDisplayName: String,
    val authorAvatarUrl: String?,
    val authorVerified: Boolean,
    val caption: String?,
    val videoUrl: String,
    val thumbnailUrl: String?,
    val durationSeconds: Double?,
    val viewsCount: Int,
    val likesCount: Int,
    val commentsCount: Int,
    val sharesCount: Int,
    val createdAt: String,
    val likedByMe: Boolean,
    val hashtags: List<String>,
)

data class ShortComment(
    val id: String,
    val shortId: String,
    val authorId: String,
    val authorUsername: String,
    val authorDisplayName: String,
    val authorAvatarUrl: String?,
    val content: String,
    val parentId: String?,
    val createdAt: String,
)

data class MarketplaceListing(
    val id: String,
    val sellerId: String,
    val sellerUsername: String,
    val sellerDisplayName: String,
    val sellerAvatarUrl: String?,
    val sellerVerified: Boolean,
    val title: String,
    val description: String,
    val category: String,
    val price: Double,
    val currency: String,
    val country: String?,
    val address: String?,
    val phone: String?,
    val email: String?,
    val contactPhoneVisible: Boolean,
    val contactEmailVisible: Boolean,
    val status: String,
    val viewsCount: Int,
    val coverUrl: String?,
    val mediaCount: Int,
    val createdAt: String,
    val updatedAt: String,
)

data class MarketplaceMedia(
    val id: String,
    val listingId: String,
    val mediaType: String,
    val storagePath: String?,
    val url: String,
    val position: Int,
)

data class JobListing(
    val id: String,
    val employerId: String,
    val employerUsername: String,
    val employerDisplayName: String,
    val employerAvatarUrl: String?,
    val employerVerified: Boolean,
    val title: String,
    val companyName: String,
    val description: String,
    val category: String,
    val country: String?,
    val city: String?,
    val employmentType: String,
    val salaryMin: Double?,
    val salaryMax: Double?,
    val currency: String?,
    val requirements: String?,
    val contactEmail: String?,
    val contactPhone: String?,
    val applyUrl: String?,
    val applicationInstructions: String?,
    val allowChattyApply: Boolean,
    val status: String,
    val expiresAt: String?,
    val createdAt: String,
    val updatedAt: String,
    val myApplicationId: String?,
    val myApplicationStatus: String?,
)

data class JobApplication(
    val id: String,
    val jobId: String,
    val applicantId: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
    val coverLetter: String?,
    val resumeUrl: String?,
    val status: String,
    val createdAt: String,
)

data class SocialUser(
    val id: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
    val verified: Boolean = false,
)

data class FriendRequestRow(
    val id: String,
    val requesterId: String,
    val username: String,
    val displayName: String,
    val avatarUrl: String?,
    val createdAt: String,
)

data class HashtagOverview(
    val tag: String,
    val postCount: Long,
    val shortCount: Long,
    val totalCount: Long,
    val weeklyCount: Long,
    val trendingScore: Double,
    val rank: Long?,
)

data class ActiveSession(
    val sessionId: String,
    val authSessionId: String?,
    val platform: String,
    val createdAt: String,
    val lastSeenAt: String,
    val isCurrent: Boolean = false,
)

data class UserPresenceStatus(
    val userId: String,
    val online: Boolean,
    val lastSeenAt: String?,
    val onlineVisible: Boolean,
    val lastSeenVisible: Boolean,
)

data class VerificationEvent(
    val id: String,
    val requestId: String,
    val actorId: String?,
    val actorUsername: String?,
    val eventType: String,
    val message: String?,
    val createdAt: String,
)

