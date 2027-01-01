package chatty.techvisiondz.com.feature.home.presentation

import chatty.techvisiondz.com.feature.home.domain.model.FoundationCheck

/** Immutable state rendered by the home screen. */
data class HomeUiState(
    val checks: List<FoundationCheck> = emptyList(),
)
