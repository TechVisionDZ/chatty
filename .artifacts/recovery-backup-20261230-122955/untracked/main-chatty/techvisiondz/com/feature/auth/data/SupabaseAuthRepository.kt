package chatty.techvisiondz.com.feature.auth.data

import chatty.techvisiondz.com.core.network.SupabaseClientInstance
import chatty.techvisiondz.com.feature.auth.domain.model.AuthUser
import chatty.techvisiondz.com.feature.auth.domain.repository.AuthRepository
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.providers.builtin.Email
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

    init {
        CoroutineScope(Dispatchers.IO).launch {
            try {
                restoreSession()
                authClient.sessionStatus.collect { _ ->
                    updateCurrentUserFromSession()
                }
            } catch (e: Exception) {
                // Ignore initialization session errors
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
    ): Result<Unit> {
        return runCatching {
            authClient.signUpWith(Email) {
                this.email = email
                this.password = password
                this.data = buildJsonObject {
                    put("username", username)
                    put("display_name", displayName.ifBlank { username })
                }
            }
        }
    }

    override suspend fun resetPassword(email: String): Result<Unit> {
        return runCatching {
            authClient.resetPasswordForEmail(email)
        }
    }

    override suspend fun signOut(): Result<Unit> {
        return runCatching {
            authClient.signOut()
            _currentUser.value = null
        }
    }
}
