package com.chatty.app.feature.home.presentation

import com.chatty.app.feature.home.domain.model.FoundationCheck

/** Immutable state rendered by the home screen. */
data class HomeUiState(
    val checks: List<FoundationCheck> = emptyList(),
)
