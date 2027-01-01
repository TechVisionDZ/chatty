package chatty.techvisiondz.com.feature.home.domain.model

/** The foundation areas tracked by the home screen. */
enum class FoundationComponent {
    WebClient,
    AndroidClient,
    Backend,
}

/** Whether a foundation area is ready or intentionally not yet connected. */
enum class FoundationReadiness {
    Ready,
    NotConnected,
}

/**
 * A single foundation check. This model is pure Kotlin and deliberately contains
 * no user-facing copy; the presentation layer maps it to string resources.
 */
data class FoundationCheck(
    val component: FoundationComponent,
    val readiness: FoundationReadiness,
)

/** The complete foundation snapshot rendered by the home screen. */
data class FoundationSnapshot(
    val checks: List<FoundationCheck>,
)
