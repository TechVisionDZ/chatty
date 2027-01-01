package chatty.techvisiondz.com.feature.auth

import chatty.techvisiondz.com.feature.auth.domain.model.AuthDeepLink
import chatty.techvisiondz.com.feature.auth.domain.model.AuthLinkKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AuthDeepLinkTest {
    @Test
    fun parsesRecoveryPkceLink() {
        val link = AuthDeepLink.parse("chatty://auth-callback/recovery?code=abc123")
        assertEquals(AuthLinkKind.PasswordRecovery, link?.kind)
        assertEquals("abc123", link?.code)
        assertTrue(link?.hasCredentials == true)
    }

    @Test
    fun parsesConfirmationPkceLink() {
        val link = AuthDeepLink.parse("chatty://auth-callback/confirm?code=xyz789")
        assertEquals(AuthLinkKind.EmailConfirmation, link?.kind)
        assertEquals("xyz789", link?.code)
        assertTrue(link?.hasCredentials == true)
    }

    @Test
    fun parsesImplicitRecoveryFragment() {
        val link = AuthDeepLink.parse(
            "chatty://auth-callback#access_token=tok&refresh_token=ref&type=recovery",
        )
        assertEquals(AuthLinkKind.PasswordRecovery, link?.kind)
        assertEquals("tok", link?.accessToken)
        assertEquals("ref", link?.refreshToken)
        assertTrue(link?.hasCredentials == true)
    }

    @Test
    fun parsesImplicitConfirmationFragment() {
        val link = AuthDeepLink.parse(
            "chatty://auth-callback#access_token=tok&refresh_token=ref&type=signup",
        )
        assertEquals(AuthLinkKind.EmailConfirmation, link?.kind)
        assertTrue(link?.hasCredentials == true)
    }

    @Test
    fun keepsExpiredLinkError() {
        val link = AuthDeepLink.parse(
            "chatty://auth-callback/recovery?error=access_denied&error_description=Email+link+is+invalid+or+has+expired",
        )
        assertEquals(AuthLinkKind.PasswordRecovery, link?.kind)
        assertEquals("access_denied", link?.error)
        assertEquals("Email link is invalid or has expired", link?.errorDescription)
        assertFalse(link?.hasCredentials == true)
    }

    @Test
    fun returnsNullForOtherLinks() {
        assertNull(AuthDeepLink.parse("https://example.com/recovery?code=abc"))
        assertNull(AuthDeepLink.parse("chatty://other-host/recovery?code=abc"))
        assertNull(AuthDeepLink.parse("not a uri"))
    }

    @Test
    fun linkWithoutCredentialsIsNotUsable() {
        val link = AuthDeepLink.parse("chatty://auth-callback/recovery")
        assertEquals(AuthLinkKind.PasswordRecovery, link?.kind)
        assertFalse(link?.hasCredentials == true)
    }
}
