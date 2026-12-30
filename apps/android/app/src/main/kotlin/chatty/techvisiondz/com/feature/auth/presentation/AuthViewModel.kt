package chatty.techvisiondz.com.feature.auth.presentation

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import chatty.techvisiondz.com.feature.auth.data.SupabaseAuthRepository
import chatty.techvisiondz.com.feature.auth.domain.model.AuthUser
import chatty.techvisiondz.com.feature.auth.domain.repository.AuthRepository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

enum class AuthMode {
    Login,
    Register,
    Recovery,
}

data class AuthUiState(
    val mode: AuthMode = AuthMode.Login,
    val email: String = "",
    val password: String = "",
    val username: String = "",
    val displayName: String = "",
    val isLoading: Boolean = false,
    val errorMessage: String? = null,
    val successMessage: String? = null,
    val currentUser: AuthUser? = null,
)

/** ViewModel managing authentication state and actions on Android using Supabase Auth repository. */
class AuthViewModel(
    private val authRepository: AuthRepository = SupabaseAuthRepository()
) : ViewModel() {
    private val _uiState = MutableStateFlow(AuthUiState())
    val uiState: StateFlow<AuthUiState> = _uiState.asStateFlow()

    init {
        viewModelScope.launch {
            authRepository.currentUser.collect { user ->
                _uiState.update { it.copy(currentUser = user) }
            }
        }
    }

    fun updateMode(mode: AuthMode) {
        _uiState.update { it.copy(mode = mode, errorMessage = null, successMessage = null) }
    }

    fun updateEmail(email: String) {
        _uiState.update { it.copy(email = email) }
    }

    fun updatePassword(password: String) {
        _uiState.update { it.copy(password = password) }
    }

    fun updateUsername(username: String) {
        _uiState.update { it.copy(username = username) }
    }

    fun updateDisplayName(displayName: String) {
        _uiState.update { it.copy(displayName = displayName) }
    }

    fun authenticate() {
        val currentState = _uiState.value
        if (currentState.email.isBlank() || (currentState.mode != AuthMode.Recovery && currentState.password.isBlank())) {
            _uiState.update { it.copy(errorMessage = "Please fill in all required fields.") }
            return
        }
        if (currentState.mode == AuthMode.Register && currentState.username.isBlank()) {
            _uiState.update { it.copy(errorMessage = "Username is required for registration.") }
            return
        }

        _uiState.update { it.copy(isLoading = true, errorMessage = null, successMessage = null) }

        viewModelScope.launch {
            try {
                when (currentState.mode) {
                    AuthMode.Login -> {
                        val result = authRepository.signIn(currentState.email, currentState.password)
                        if (result.isSuccess) {
                            _uiState.update {
                                it.copy(
                                    isLoading = false,
                                    successMessage = "Successfully logged in.",
                                    currentUser = result.getOrNull()
                                )
                            }
                        } else {
                            val err = result.exceptionOrNull()?.message ?: "Login failed."
                            _uiState.update { it.copy(isLoading = false, errorMessage = err) }
                        }
                    }
                    AuthMode.Register -> {
                        val result = authRepository.signUp(
                            email = currentState.email,
                            password = currentState.password,
                            username = currentState.username,
                            displayName = currentState.displayName,
                        )
                        if (result.isSuccess) {
                            _uiState.update {
                                it.copy(
                                    isLoading = false,
                                    successMessage = "Registration successful! Please check your email for verification.",
                                )
                            }
                        } else {
                            val err = result.exceptionOrNull()?.message ?: "Registration failed."
                            _uiState.update { it.copy(isLoading = false, errorMessage = err) }
                        }
                    }
                    AuthMode.Recovery -> {
                        val result = authRepository.resetPassword(currentState.email)
                        if (result.isSuccess) {
                            _uiState.update {
                                it.copy(
                                    isLoading = false,
                                    successMessage = "Password recovery instructions sent to your email.",
                                )
                            }
                        } else {
                            val err = result.exceptionOrNull()?.message ?: "Password recovery failed."
                            _uiState.update { it.copy(isLoading = false, errorMessage = err) }
                        }
                    }
                }
            } catch (e: Exception) {
                _uiState.update {
                    it.copy(isLoading = false, errorMessage = e.message ?: "Authentication failed.")
                }
            }
        }
    }

    fun logout() {
        viewModelScope.launch {
            authRepository.signOut()
            _uiState.update { it.copy(currentUser = null, successMessage = "Logged out successfully.") }
        }
    }
}
