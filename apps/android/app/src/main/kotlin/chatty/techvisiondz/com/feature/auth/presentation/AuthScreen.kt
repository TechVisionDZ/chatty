package chatty.techvisiondz.com.feature.auth.presentation

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.R
import chatty.techvisiondz.com.core.designsystem.theme.GlobalSocialNetworkTheme
import chatty.techvisiondz.com.core.util.GenderOptions
import chatty.techvisiondz.com.core.util.RegistrationStepTitles
import chatty.techvisiondz.com.core.util.normalizePhoneNumber

@Composable
fun AuthRoute(viewModel: AuthViewModel = viewModel()) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    AuthScreen(
        uiState = uiState,
        onModeChanged = viewModel::updateMode,
        onEmailChanged = viewModel::updateEmail,
        onPasswordChanged = viewModel::updatePassword,
        onUsernameChanged = viewModel::updateUsername,
        onDisplayNameChanged = viewModel::updateDisplayName,
        onFirstNameChanged = viewModel::updateFirstName,
        onLastNameChanged = viewModel::updateLastName,
        onAgeChanged = viewModel::updateAge,
        onGenderChanged = viewModel::updateGender,
        onPhoneNumberChanged = viewModel::updatePhoneNumber,
        onCountryChanged = viewModel::updateCountry,
        onConfirmPasswordChanged = viewModel::updateConfirmPassword,
        onNext = viewModel::registrationNext,
        onBack = viewModel::registrationBack,
        onSubmit = viewModel::authenticate,
    )
}

@Composable
fun AuthField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    keyboardType: KeyboardType = KeyboardType.Text,
    isPassword: Boolean = false,
    supportingText: String? = null,
) {
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        label = { Text(label) },
        singleLine = true,
        supportingText = supportingText?.let { { Text(it, style = MaterialTheme.typography.bodySmall) } },
        visualTransformation = if (isPassword) PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None,
        keyboardOptions = KeyboardOptions(
            keyboardType = if (isPassword) KeyboardType.Password else keyboardType,
        ),
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(12.dp),
    )
}

@Composable
fun AuthScreen(
    uiState: AuthUiState,
    onModeChanged: (AuthMode) -> Unit,
    onEmailChanged: (String) -> Unit,
    onPasswordChanged: (String) -> Unit,
    onUsernameChanged: (String) -> Unit,
    onDisplayNameChanged: (String) -> Unit,
    onFirstNameChanged: (String) -> Unit = {},
    onLastNameChanged: (String) -> Unit = {},
    onAgeChanged: (String) -> Unit = {},
    onGenderChanged: (String) -> Unit = {},
    onPhoneNumberChanged: (String) -> Unit = {},
    onCountryChanged: (String) -> Unit = {},
    onConfirmPasswordChanged: (String) -> Unit = {},
    onNext: () -> Unit = {},
    onBack: () -> Unit = {},
    onSubmit: () -> Unit,
    modifier: Modifier = Modifier,
) {
    if (uiState.isRestoring && uiState.currentUser == null) {
        Box(
            modifier = modifier.fillMaxSize().background(MaterialTheme.colorScheme.background),
            contentAlignment = Alignment.Center,
        ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                CircularProgressIndicator()
                Text("Restoring session…", style = MaterialTheme.typography.bodyMedium)
            }
        }
        return
    }
    Scaffold(modifier = modifier) { innerPadding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
                .background(MaterialTheme.colorScheme.background)
                .padding(16.dp),
            contentAlignment = Alignment.TopCenter,
        ) {
            val scrollState = rememberScrollState()
            Card(
                modifier = Modifier
                    .fillMaxWidth()
                    .verticalScroll(scrollState),
                shape = RoundedCornerShape(28.dp),
                colors = CardDefaults.cardColors(
                    containerColor = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.85f)
                ),
                elevation = CardDefaults.cardElevation(defaultElevation = 8.dp),
            ) {
                Column(
                    modifier = Modifier.padding(20.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Image(
                        painter = painterResource(R.drawable.chatty_android_logo),
                        contentDescription = "Chatty",
                        modifier = Modifier
                            .size(60.dp)
                            .clip(RoundedCornerShape(16.dp)),
                    )

                    Text(
                        text = when (uiState.mode) {
                            AuthMode.Login -> "Welcome back to Chatty"
                            AuthMode.Register -> "Create your Chatty account"
                            AuthMode.Recovery -> "Reset your password"
                        },
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.Bold,
                    )

                    if (uiState.mode == AuthMode.Register) {
                        val step = uiState.registrationStep.coerceIn(0, 4)
                        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Row(
                                Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                            ) {
                                Text(
                                    "Step ${step + 1} of ${RegistrationStepTitles.size}",
                                    style = MaterialTheme.typography.labelMedium,
                                )
                                Text(
                                    RegistrationStepTitles[step],
                                    style = MaterialTheme.typography.labelMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                            LinearProgressIndicator(
                                progress = { (step + 1) / RegistrationStepTitles.size.toFloat() },
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                    }

                    uiState.errorMessage?.let { error ->
                        Surface(
                            color = MaterialTheme.colorScheme.errorContainer,
                            shape = RoundedCornerShape(12.dp),
                        ) {
                            Text(
                                text = error,
                                modifier = Modifier.fillMaxWidth().padding(12.dp),
                                color = MaterialTheme.colorScheme.onErrorContainer,
                                style = MaterialTheme.typography.bodySmall,
                            )
                        }
                    }

                    uiState.successMessage?.let { success ->
                        Surface(
                            color = MaterialTheme.colorScheme.primaryContainer,
                            shape = RoundedCornerShape(12.dp),
                        ) {
                            Text(
                                text = success,
                                modifier = Modifier.fillMaxWidth().padding(12.dp),
                                color = MaterialTheme.colorScheme.onPrimaryContainer,
                                style = MaterialTheme.typography.bodySmall,
                            )
                        }
                    }

                    if (uiState.mode == AuthMode.Register) {
                        when (uiState.registrationStep.coerceIn(0, 4)) {
                            0 -> {
                                AuthField(uiState.firstName, onFirstNameChanged, "First name")
                                AuthField(uiState.lastName, onLastNameChanged, "Last name")
                                AuthField(
                                    uiState.username,
                                    onUsernameChanged,
                                    "Username",
                                    supportingText = "3–30 characters: letters, numbers and underscore.",
                                )
                            }
                            1 -> {
                                AuthField(
                                    uiState.age,
                                    onAgeChanged,
                                    "Age",
                                    keyboardType = KeyboardType.Number,
                                    supportingText = "Chatty is for people aged 13 and older. Your age is private by default.",
                                )
                                Text(
                                    "Gender",
                                    style = MaterialTheme.typography.labelLarge,
                                    modifier = Modifier.fillMaxWidth(),
                                )
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .horizontalScroll(rememberScrollState()),
                                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                                ) {
                                    GenderOptions.forEach { (value, label) ->
                                        OutlinedButton(onClick = { onGenderChanged(value) }) {
                                            Text(
                                                if (uiState.gender == value) "● $label" else label,
                                                maxLines = 1,
                                                softWrap = false,
                                            )
                                        }
                                    }
                                }
                            }
                            2 -> {
                                AuthField(
                                    uiState.phoneNumber,
                                    onPhoneNumberChanged,
                                    "Phone number (+country code)",
                                    keyboardType = KeyboardType.Phone,
                                    supportingText = "International format, for example +213555123456. " +
                                        (normalizePhoneNumber(uiState.phoneNumber)?.let { "Saved as $it." } ?: ""),
                                )
                                AuthField(
                                    uiState.country,
                                    onCountryChanged,
                                    "Country",
                                    supportingText = "Phone number and country are private and never public without your permission.",
                                )
                            }
                            3 -> {
                                AuthField(uiState.email, onEmailChanged, "Email address", keyboardType = KeyboardType.Email)
                                AuthField(uiState.password, onPasswordChanged, "Password (8+ characters)", isPassword = true)
                                AuthField(uiState.confirmPassword, onConfirmPasswordChanged, "Confirm password", isPassword = true)
                            }
                            else -> {
                                val rows = listOf(
                                    "Name" to "${uiState.firstName} ${uiState.lastName}".trim(),
                                    "Username" to "@${uiState.username}",
                                    "Age" to uiState.age,
                                    "Gender" to (GenderOptions.firstOrNull { it.first == uiState.gender }?.second ?: uiState.gender),
                                    "Phone" to (normalizePhoneNumber(uiState.phoneNumber) ?: uiState.phoneNumber),
                                    "Country" to uiState.country,
                                    "Email" to uiState.email,
                                )
                                Surface(
                                    color = MaterialTheme.colorScheme.surface,
                                    shape = RoundedCornerShape(12.dp),
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                        rows.forEachIndexed { index, (label, value) ->
                                            if (index > 0) HorizontalDivider()
                                            Row(
                                                Modifier.fillMaxWidth(),
                                                horizontalArrangement = Arrangement.SpaceBetween,
                                            ) {
                                                Text(label, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                                Text(value, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.Medium)
                                            }
                                        }
                                        Spacer(Modifier.height(4.dp))
                                        Text(
                                            "By creating an account you agree to the Terms of Service and Privacy Policy. Your phone number, age, gender and country stay private.",
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                }
                            }
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            if (uiState.registrationStep > 0) {
                                OutlinedButton(
                                    onClick = onBack,
                                    enabled = !uiState.isLoading,
                                    modifier = Modifier.weight(1f).height(50.dp),
                                    shape = RoundedCornerShape(14.dp),
                                ) { Text("Back") }
                            }
                            Button(
                                onClick = if (uiState.registrationStep >= 4) onSubmit else onNext,
                                enabled = !uiState.isLoading,
                                modifier = Modifier.weight(1f).height(50.dp),
                                shape = RoundedCornerShape(14.dp),
                            ) {
                                Text(
                                    when {
                                        uiState.isLoading -> "Creating…"
                                        uiState.registrationStep >= 4 -> "Create account"
                                        else -> "Next"
                                    },
                                    fontWeight = FontWeight.Bold,
                                )
                            }
                        }
                    } else {
                        AuthField(uiState.email, onEmailChanged, "Email address", keyboardType = KeyboardType.Email)
                        if (uiState.mode != AuthMode.Recovery) {
                            AuthField(uiState.password, onPasswordChanged, "Password", isPassword = true)
                        }
                        Button(
                            onClick = onSubmit,
                            enabled = !uiState.isLoading,
                            modifier = Modifier.fillMaxWidth().height(50.dp),
                            shape = RoundedCornerShape(14.dp),
                            colors = ButtonDefaults.buttonColors(
                                containerColor = MaterialTheme.colorScheme.primary
                            ),
                        ) {
                            Text(
                                text = when (uiState.mode) {
                                    AuthMode.Login -> if (uiState.isLoading) "Signing in…" else "Sign In"
                                    AuthMode.Recovery -> "Send Reset Instructions"
                                    else -> "Create Account"
                                },
                                fontWeight = FontWeight.Bold,
                            )
                        }
                    }

                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        if (uiState.mode == AuthMode.Login) {
                            TextButton(onClick = { onModeChanged(AuthMode.Register) }) {
                                Text("Don't have an account? Sign up")
                            }
                            TextButton(onClick = { onModeChanged(AuthMode.Recovery) }) {
                                Text("Forgot password?", style = MaterialTheme.typography.bodySmall)
                            }
                        } else {
                            TextButton(onClick = { onModeChanged(AuthMode.Login) }) {
                                Text("Already have an account? Sign in")
                            }
                        }
                    }
                }
            }
        }
    }
}

@Preview(showBackground = true)
@Composable
private fun AuthScreenPreview() {
    GlobalSocialNetworkTheme {
        AuthScreen(
            uiState = AuthUiState(),
            onModeChanged = {},
            onEmailChanged = {},
            onPasswordChanged = {},
            onUsernameChanged = {},
            onDisplayNameChanged = {},
            onSubmit = {},
        )
    }
}
