package chatty.techvisiondz.com.feature.profile.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class UserProfileRepositoryTest {
    @Test
    fun `parses a profile row from the PostgREST payload`() {
        val payload =
            """
            [
              {
                "id": "user-1",
                "username": "alice",
                "display_name": "Alice",
                "bio": "Hello",
                "avatar_url": null,
                "cover_url": null,
                "is_private": false,
                "followers_count": 12,
                "following_count": 3
              }
            ]
            """.trimIndent()

        val profile = parseProfile(payload, "user-1")

        assertEquals("user-1", profile.id)
        assertEquals("alice", profile.username)
        assertEquals("Alice", profile.displayName)
        assertEquals("Hello", profile.bio)
        assertNull(profile.avatarUrl)
        assertFalse(profile.isPrivate)
        assertEquals(12, profile.followersCount)
        assertEquals(3, profile.followingCount)
    }

    @Test(expected = IllegalStateException::class)
    fun `rejects an empty profile payload`() {
        parseProfile("[]", "user-1")
    }
}
