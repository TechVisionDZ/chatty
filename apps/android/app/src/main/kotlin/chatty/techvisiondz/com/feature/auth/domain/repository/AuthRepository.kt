package chatty.techvisiondz.com.feature.auth.domain.repository

import chatty.techvisiondz.com.feature.auth.domain.model.AuthDeepLink
import chatty.techvisiondz.com.feature.auth.domain.model.AuthUser
import kotlinx.coroutines.flow.StateFlow

interface AuthRepository {
    val currentUser: StateFlow<AuthUser?>
    val isRestoring: StateFlow<Boolean>
    suspend fun signIn(email: String, password: String): Result<AuthUser>
    suspend fun signUp(
        email: String,
        password: String,
        username: String,
        displayName: String,
        firstName: String = "",
        lastName: String = "",
        age: Int? = null,
        gender: String = "",
        phoneNumber: String = "",
        country: String = "",
    ): Result<Unit>
    suspend fun resetPassword(email: String): Result<Unit>
    suspend fun updatePassword(newPassword: String): Result<Unit>
    suspend fun signOut(): Result<Unit>
    suspend fun signOutOthers(): Result<Unit>
    suspend fun signOutAll(): Result<Unit>
    suspend fun restoreSession()
    suspend fun completeAuthLink(link: AuthDeepLink): Result<Unit>
}
