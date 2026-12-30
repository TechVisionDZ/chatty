package chatty.techvisiondz.com.feature.home.domain.usecase

import chatty.techvisiondz.com.feature.home.domain.model.FoundationComponent
import chatty.techvisiondz.com.feature.home.domain.model.FoundationReadiness
import org.junit.Assert.assertEquals
import org.junit.Test

class GetFoundationSnapshotUseCaseTest {
    private val useCase = GetFoundationSnapshotUseCase()

    @Test
    fun `reports both clients ready and backend intentionally disconnected`() {
        val snapshot = useCase()
        val byComponent = snapshot.checks.associateBy { it.component }

        assertEquals(FoundationComponent.entries.size, snapshot.checks.size)
        assertEquals(
            FoundationReadiness.Ready,
            checkNotNull(byComponent[FoundationComponent.WebClient]).readiness,
        )
        assertEquals(
            FoundationReadiness.Ready,
            checkNotNull(byComponent[FoundationComponent.AndroidClient]).readiness,
        )
        assertEquals(
            FoundationReadiness.NotConnected,
            checkNotNull(byComponent[FoundationComponent.Backend]).readiness,
        )
    }
}
