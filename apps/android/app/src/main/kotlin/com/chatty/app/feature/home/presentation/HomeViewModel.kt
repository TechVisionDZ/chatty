package com.chatty.app.feature.home.presentation

import androidx.lifecycle.ViewModel
import com.chatty.app.feature.home.domain.usecase.GetFoundationSnapshotUseCase
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Owns the home screen state. It depends only on domain use cases so the
 * presentation layer stays free of data-source concerns.
 */
class HomeViewModel(
    getFoundationSnapshot: GetFoundationSnapshotUseCase = GetFoundationSnapshotUseCase(),
) : ViewModel() {
    private val _uiState =
        MutableStateFlow(
            HomeUiState(checks = getFoundationSnapshot().checks),
        )

    val uiState: StateFlow<HomeUiState> = _uiState.asStateFlow()
}
