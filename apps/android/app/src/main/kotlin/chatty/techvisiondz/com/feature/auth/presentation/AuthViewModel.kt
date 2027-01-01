package chatty.techvisiondz.com.feature.auth.presentation

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import chatty.techvisiondz.com.core.util.RegistrationForm
import chatty.techvisiondz.com.core.util.validateRegistrationStep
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
    val firstName: String = "",
    val lastName: String = "",
    val age: String = "",
    val gender: String = "",
    val phoneNumber: String = "",
    val country: String = "",
    val confirmPassword: String = "",
    val registrationStep: Int = 0,
    val isLoading: Boolean = false,
    val isRestoring: Boolean = true,
    val errorMessage: String? = null,
    val successMessage: String? = null,
    val currentUser: AuthUser? = null,
) {
    fun toRegistrationForm(): RegistrationForm = RegistrationForm(
        firstName = firstName,
        lastName = lastName,
        username = username,
        age = age,
        gender = gender,
        phoneNumber = phoneNumber,
        country = country,
        email = email,
        password = password,
        confirmPassword = confirmPassword,
    )
}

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
        viewModelScope.launch {
            authRepository.isRestoring.collect { restoring ->
                _uiState.update { it.copy(isRestoring = restoring) }
            }
        }
    }

    fun updateMode(mode: AuthMode) {
        _uiState.update {
            it.copy(
                mode = mode,
                registrationStep = 0,
                errorMessage = null,
                successMessage = null,
            )
        }
    }

    fun updateEmail(email: String) = _uiState.update { it.copy(email = email) }
    fun updatePassword(password: String) = _uiState.update { it.copy(password = password) }
    fun updateUsername(username: String) = _uiState.update { it.copy(username = username) }
    fun updateDisplayName(displayName: String) = _uiState.update { it.copy(displayName = displayName) }
    fun updateFirstName(value: String) = _uiState.update { it.copy(firstName = value) }
    fun updateLastName(value: String) = _uiState.update { it.copy(lastName = value) }
    fun updateAge(value: String) = _uiState.update { it.copy(age = value) }
    fun updateGender(value: String) = _uiState.update { it.copy(gender = value) }
    fun updatePhoneNumber(value: String) = _uiState.update { it.copy(phoneNumber = value) }
    fun updateCountry(value: String) = _uiState.update { it.copy(country = value) }
    fun updateConfirmPassword(value: String) = _uiState.update { it.copy(confirmPassword = value) }

    fun registrationNext() {
        val state = _uiState.value
        val error = validateRegistrationStep(state.registrationStep, state.toRegistrationForm())
        if (error != null) {
            _uiState.update { it.copy(errorMessage = error) }
            return
        }
        _uiState.update {
            it.copy(
                registrationStep = (it.registrationStep + 1).coerceAtMost(4),
                errorMessage = null,
            )
        }
    }

    fun registrationBack() {
        _uiState.update {
            it.copy(
                registrationStep = (it.registrationStep - 1).coerceAtLeast(0),
                errorMessage = null,
            )
        }
    }

    fun authenticate() {
        val currentState = _uiState.value
        if (currentState.mode == AuthMode.Register) {
            val form = currentState.toRegistrationForm()
            for (step in 0..3) {
                val error = validateRegistrationStep(step, form)
                if (error != null) {
                    _uiState.update { it.copy(errorMessage = error, registrationStep = step) }
                    return
                }
            }
        }
        if (currentState.email.isBlank() || (currentState.mode != AuthMode.Recovery && currentState.password.isBlank())) {
            _uiState.update { it.copy(errorMessage = "Please fill in all required fields.") }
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
                        val displayName = "${currentState.firstName.trim()} ${currentState.lastName.trim()}".trim()
                        val result = authRepository.signUp(
                            email = currentState.email.trim(),
                            password = currentState.password,
                            username = currentState.username.trim(),
                            displayName = displayName.ifBlank { currentState.username.trim() },
                            firstName = currentState.firstName.trim(),
                            lastName = currentState.lastName.trim(),
                            age = currentState.age.trim().toIntOrNull(),
                            gender = currentState.gender,
                            phoneNumber = chatty.techvisiondz.com.core.util.normalizePhoneNumber(currentState.phoneNumber).orEmpty(),
                            country = currentState.country.trim(),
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
            val result = authRepository.signOut()
            if (result.isSuccess) {
                _uiState.update {
                    it.copy(
                        currentUser = null,
                        successMessage = "Logged out successfully.",
                        errorMessage = null,
                        mode = AuthMode.Login,
                        password = "",
                        confirmPassword = "",
                    )
                }
            } else {
                val err = result.exceptionOrNull()?.message ?: "Logout failed. Please try again."
                _uiState.update { it.copy(errorMessage = err) }
            }
        }
    }
}
