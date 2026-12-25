package com.chatty.app.feature.profile.presentation

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.chatty.app.feature.profile.data.UserProfileRepository
import com.chatty.app.feature.profile.domain.model.UserProfile
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** UI state for the User Profile screen. */
data class UserProfileUiState(
    val profile: UserProfile? = null,
    val isLoading: Boolean = false,
    val errorMessage: String? = null,
)

/** ViewModel managing user profile state and interactions. */
class UserProfileViewModel(
    private val userId: String,
    private val repository: UserProfileRepository = UserProfileRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(UserProfileUiState(isLoading = true))
    val uiState: StateFlow<UserProfileUiState> = _uiState.asStateFlow()

    init {
        load()
    }

    fun load() {
        _uiState.update { it.copy(isLoading = true, errorMessage = null) }
        viewModelScope.launch {
            runCatching { repository.fetchProfile(userId) }
                .onSuccess { profile ->
                    _uiState.update {
                        it.copy(profile = profile, isLoading = false, errorMessage = null)
                    }
                }
                .onFailure { cause ->
                    _uiState.update {
                        it.copy(
                            isLoading = false,
                            errorMessage = cause.message ?: "Unable to load profile.",
                        )
                    }
                }
        }
    }
}
