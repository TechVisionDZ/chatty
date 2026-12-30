package chatty.techvisiondz.com.feature.home.domain.usecase

import chatty.techvisiondz.com.feature.home.domain.model.FoundationCheck
import chatty.techvisiondz.com.feature.home.domain.model.FoundationComponent
import chatty.techvisiondz.com.feature.home.domain.model.FoundationReadiness
import chatty.techvisiondz.com.feature.home.domain.model.FoundationSnapshot

/**
 * Produces the foundation snapshot shown by the shell.
 *
 * The values describe the state of this repository step only; they are not
 * product data. When real backend configuration exists, this use case is the
 * seam that reads it from a repository.
 */
class GetFoundationSnapshotUseCase {
    operator fun invoke(): FoundationSnapshot =
        FoundationSnapshot(
            checks =
                listOf(
                    FoundationCheck(
                        component = FoundationComponent.WebClient,
                        readiness = FoundationReadiness.Ready,
                    ),
                    FoundationCheck(
                        component = FoundationComponent.AndroidClient,
                        readiness = FoundationReadiness.Ready,
                    ),
                    FoundationCheck(
                        component = FoundationComponent.Backend,
                        readiness = FoundationReadiness.NotConnected,
                    ),
                ),
        )
}
