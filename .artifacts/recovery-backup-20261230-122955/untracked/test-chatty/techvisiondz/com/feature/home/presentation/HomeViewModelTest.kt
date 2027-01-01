package chatty.techvisiondz.com.feature.home.presentation

import chatty.techvisiondz.com.feature.home.domain.model.FoundationComponent
import chatty.techvisiondz.com.feature.home.domain.usecase.GetFoundationSnapshotUseCase
import org.junit.Assert.assertEquals
import org.junit.Test

class HomeViewModelTest {
    @Test
    fun `exposes the foundation snapshot through immutable ui state`() {
        val viewModel = HomeViewModel(GetFoundationSnapshotUseCase())

        val components = viewModel.uiState.value.checks.map { it.component }

        assertEquals(
            listOf(
                FoundationComponent.WebClient,
                FoundationComponent.AndroidClient,
                FoundationComponent.Backend,
            ),
            components,
        )
    }
}
