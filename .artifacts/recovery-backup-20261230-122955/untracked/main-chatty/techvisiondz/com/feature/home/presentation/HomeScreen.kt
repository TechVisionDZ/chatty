package chatty.techvisiondz.com.feature.home.presentation

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.R
import chatty.techvisiondz.com.core.designsystem.theme.GlobalSocialNetworkTheme
import chatty.techvisiondz.com.feature.home.domain.model.FoundationCheck
import chatty.techvisiondz.com.feature.home.domain.model.FoundationComponent
import chatty.techvisiondz.com.feature.home.domain.model.FoundationReadiness

/** Stateful entry point used by the activity; collects state lifecycle-aware. */
@Composable
fun HomeRoute(viewModel: HomeViewModel = viewModel()) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    HomeScreen(uiState = uiState)
}

/** Stateless home screen so previews and tests do not need a ViewModel. */
@Composable
fun HomeScreen(uiState: HomeUiState, modifier: Modifier = Modifier) {
    Scaffold(modifier = modifier) { innerPadding ->
        Column(
            modifier =
                Modifier
                    .fillMaxSize()
                    .padding(innerPadding)
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 24.dp, vertical = 32.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp),
        ) {
            Header()
            FoundationSection(checks = uiState.checks)
            Text(
                text = stringResource(R.string.home_shell_note),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun Header() {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Surface(
                color = MaterialTheme.colorScheme.primary,
                shape = RoundedCornerShape(12.dp),
            ) {
                Text(
                    text = stringResource(R.string.brand_mark),
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
                    color = MaterialTheme.colorScheme.onPrimary,
                    style = MaterialTheme.typography.labelLarge,
                    fontWeight = FontWeight.SemiBold,
                )
            }
            Spacer(modifier = Modifier.width(12.dp))
            Text(
                text = stringResource(R.string.app_name),
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.SemiBold,
            )
        }

        Text(
            text = stringResource(R.string.home_phase_label),
            style = MaterialTheme.typography.labelLarge,
            color = MaterialTheme.colorScheme.primary,
        )
        Text(
            text = stringResource(R.string.home_headline),
            style = MaterialTheme.typography.displaySmall,
            fontWeight = FontWeight.SemiBold,
        )
        Text(
            text = stringResource(R.string.home_summary),
            style = MaterialTheme.typography.bodyLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun FoundationSection(checks: List<FoundationCheck>) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(
            text = stringResource(R.string.home_foundation_heading),
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.SemiBold,
        )
        checks.forEach { check ->
            FoundationCheckCard(check = check)
        }
    }
}

@Composable
private fun FoundationCheckCard(check: FoundationCheck) {
    val copy =
        when (check.component) {
            FoundationComponent.WebClient -> stringResource(R.string.foundation_web) to
                stringResource(R.string.foundation_web_description)
            FoundationComponent.AndroidClient -> stringResource(R.string.foundation_android) to
                stringResource(R.string.foundation_android_description)
            FoundationComponent.Backend -> stringResource(R.string.foundation_backend) to
                stringResource(R.string.foundation_backend_description)
        }

    Card(
        modifier = Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        elevation = CardDefaults.cardElevation(defaultElevation = 1.dp),
    ) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = copy.first,
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.Medium,
            )
            Text(
                text = copy.second,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(modifier = Modifier.height(4.dp))
            ReadinessBadge(readiness = check.readiness)
        }
    }
}

@Composable
private fun ReadinessBadge(readiness: FoundationReadiness) {
    val ready = readiness == FoundationReadiness.Ready
    Surface(
        color =
            if (ready) {
                MaterialTheme.colorScheme.primaryContainer
            } else {
                MaterialTheme.colorScheme.surfaceVariant
            },
        contentColor =
            if (ready) {
                MaterialTheme.colorScheme.onPrimaryContainer
            } else {
                MaterialTheme.colorScheme.onSurfaceVariant
            },
        shape = RoundedCornerShape(percent = 50),
    ) {
        Text(
            text =
                stringResource(
                    if (ready) R.string.status_ready else R.string.status_not_connected,
                ),
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
            style = MaterialTheme.typography.labelSmall,
            fontWeight = FontWeight.Medium,
        )
    }
}

@Preview(showBackground = true)
@Composable
private fun HomeScreenPreview() {
    GlobalSocialNetworkTheme {
        HomeScreen(
            uiState =
                HomeUiState(
                    checks =
                        listOf(
                            FoundationCheck(FoundationComponent.WebClient, FoundationReadiness.Ready),
                            FoundationCheck(
                                FoundationComponent.AndroidClient,
                                FoundationReadiness.Ready,
                            ),
                            FoundationCheck(
                                FoundationComponent.Backend,
                                FoundationReadiness.NotConnected,
                            ),
                        ),
                ),
        )
    }
}
