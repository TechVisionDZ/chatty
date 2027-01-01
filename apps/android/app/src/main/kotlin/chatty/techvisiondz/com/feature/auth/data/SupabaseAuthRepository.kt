package chatty.techvisiondz.com.feature.auth.data

import chatty.techvisiondz.com.core.network.SupabaseClientInstance
import chatty.techvisiondz.com.feature.auth.domain.model.AuthDeepLink
import chatty.techvisiondz.com.feature.auth.domain.model.AuthDeepLinks
import chatty.techvisiondz.com.feature.auth.domain.model.AuthUser
import chatty.techvisiondz.com.feature.auth.domain.repository.AuthRepository
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.providers.builtin.Email
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.http.isSuccess
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

class SupabaseAuthRepository : AuthRepository {
    private val authClient = SupabaseClientInstance.client.auth

    private val _currentUser = MutableStateFlow<AuthUser?>(null)
    override val currentUser: StateFlow<AuthUser?> = _currentUser.asStateFlow()

    private val _isRestoring = MutableStateFlow(true)
    override val isRestoring: StateFlow<Boolean> = _isRestoring.asStateFlow()

    init {
        CoroutineScope(Dispatchers.IO).launch {
            try {
                restoreSession()
            } catch (e: Exception) {
                // Ignore initialization session errors
            } finally {
                _isRestoring.value = false
            }
            try {
                authClient.sessionStatus.collect { _ ->
                    updateCurrentUserFromSession()
                }
            } catch (e: Exception) {
                // Ignore session status collection errors
            }
        }
    }

    private fun updateCurrentUserFromSession() {
        val session = authClient.currentSessionOrNull()
        val user = session?.user
        if (user != null) {
            val meta = user.userMetadata
            val username = meta?.get("username")?.jsonPrimitive?.content ?: user.email?.substringBefore("@") ?: "user"
            val displayName = meta?.get("display_name")?.jsonPrimitive?.content ?: username
            _currentUser.value = AuthUser(
                id = user.id,
                email = user.email ?: "",
                username = username,
                displayName = displayName,
            )
        } else {
            _currentUser.value = null
        }
    }

    override suspend fun restoreSession() {
        runCatching {
            authClient.loadFromStorage()
            updateCurrentUserFromSession()
        }
    }

    override suspend fun signIn(email: String, password: String): Result<AuthUser> {
        return runCatching {
            authClient.signInWith(Email) {
                this.email = email
                this.password = password
            }
            updateCurrentUserFromSession()
            _currentUser.value ?: throw IllegalStateException("Session user not found after login")
        }
    }

    override suspend fun signUp(
        email: String,
        password: String,
        username: String,
        displayName: String,
        firstName: String,
        lastName: String,
        age: Int?,
        gender: String,
        phoneNumber: String,
        country: String,
    ): Result<Unit> {
        return runCatching {
            authClient.signUpWith(Email, redirectUrl = AuthDeepLinks.EMAIL_CONFIRM) {
                this.email = email
                this.password = password
                this.data = buildJsonObject {
                    put("username", username)
                    put("display_name", displayName.ifBlank { username })
                    put("first_name", firstName.trim())
                    put("last_name", lastName.trim())
                    if (age != null) put("age", age)
                    if (gender.isNotBlank()) put("gender", gender)
                    if (phoneNumber.isNotBlank()) put("phone_number", phoneNumber)
                    if (country.isNotBlank()) put("country", country.trim())
                }
            }
        }
    }

    override suspend fun resetPassword(email: String): Result<Unit> {
        return runCatching {
            authClient.resetPasswordForEmail(email, redirectUrl = AuthDeepLinks.PASSWORD_RECOVERY)
        }
    }

    /**
     * Completes an email confirmation or password recovery link.
     * PKCE links carry `code`; implicit links carry access and refresh tokens.
     */
    override suspend fun completeAuthLink(link: AuthDeepLink): Result<Unit> = runCatching {
        if (!link.error.isNullOrBlank()) {
            throw IllegalStateException(link.errorDescription ?: link.error)
        }
        when {
            !link.code.isNullOrBlank() -> authClient.exchangeCodeForSession(link.code)
            !link.accessToken.isNullOrBlank() && !link.refreshToken.isNullOrBlank() ->
                authClient.importAuthToken(
                    accessToken = link.accessToken,
                    refreshToken = link.refreshToken,
                    retrieveUser = true,
                    autoRefresh = true,
                )
            else -> throw IllegalStateException("This link does not contain a sign-in code.")
        }
        updateCurrentUserFromSession()
        _currentUser.value ?: throw IllegalStateException("Could not load the user for this link.")
    }

    override suspend fun updatePassword(newPassword: String): Result<Unit> {
        return runCatching {
            authClient.updateUser {
                password = newPassword
            }
        }
    }

    override suspend fun signOut(): Result<Unit> {
        return runCatching {
            authClient.signOut()
            _currentUser.value = null
        }
    }

    /**
     * Revokes every other Supabase Auth session on the server (scope=others).
     * The current device keeps its session.
     */
    override suspend fun signOutOthers(): Result<Unit> = runCatching {
        logoutScope("others")
    }

    /** Revokes every Supabase Auth session for this account, including this device. */
    override suspend fun signOutAll(): Result<Unit> = runCatching {
        logoutScope("global")
        runCatching { authClient.signOut() }
        _currentUser.value = null
    }

    private suspend fun logoutScope(scope: String) {
        val token = authClient.currentSessionOrNull()?.accessToken
            ?: throw IllegalStateException("Not signed in")
        val response = SupabaseClientInstance.httpClient.post(
            "${SupabaseClientInstance.supabaseUrl}/auth/v1/logout?scope=$scope",
        ) {
            header("apikey", SupabaseClientInstance.supabaseKey)
            header("Authorization", "Bearer $token")
        }
        if (!response.status.isSuccess()) {
            throw IllegalStateException("Logout failed (${response.status.value})")
        }
    }
}
