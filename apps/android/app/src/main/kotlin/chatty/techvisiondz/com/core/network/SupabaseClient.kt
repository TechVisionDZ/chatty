package chatty.techvisiondz.com.core.network

import chatty.techvisiondz.com.BuildConfig
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.auth.Auth
import io.github.jan.supabase.auth.FlowType
import io.github.jan.supabase.auth.auth
import chatty.techvisiondz.com.feature.auth.domain.model.AuthDeepLinks
import io.github.jan.supabase.postgrest.Postgrest
import io.ktor.client.HttpClient
import io.ktor.client.engine.android.Android

/** Schema that holds every Chatty table and database function (RPC). */
internal const val CHATTY_SCHEMA: String = "chatty"

/**
 * Points PostgREST at the chatty schema. RPC calls have no per-call schema argument,
 * so they always resolve against the configured default schema.
 */
internal fun Postgrest.Config.configureChattySchema() {
    defaultSchema = CHATTY_SCHEMA
}

/** Singleton Supabase client for the Android application. */
object SupabaseClientInstance {
    /** True when the build received both a Supabase URL and a publishable/anon key. */
    val isConfigured: Boolean = BuildConfig.SUPABASE_CONFIGURED

    val supabaseUrl: String = BuildConfig.SUPABASE_URL.trimEnd('/')

    val supabaseKey: String = BuildConfig.SUPABASE_ANON_KEY

    val client =
        createSupabaseClient(
            supabaseUrl = supabaseUrl.ifBlank { "https://placeholder.supabase.co" },
            supabaseKey = supabaseKey.ifBlank { "placeholder-anon-key" },
        ) {
            install(Auth) {
                // Native auth links use chatty://auth-callback/... and the PKCE flow.
                scheme = AuthDeepLinks.SCHEME
                host = AuthDeepLinks.HOST
                flowType = FlowType.PKCE
            }
            install(Postgrest) {
                configureChattySchema()
            }
        }

    /** Shared HTTP client used for Storage REST calls with explicit content types. */
    val httpClient: HttpClient = HttpClient(Android) { expectSuccess = false }

    /** Bearer token for the current session, or the publishable key when signed out. */
    fun accessToken(): String = client.auth.currentSessionOrNull()?.accessToken ?: supabaseKey
}
