package com.chatty.app.core.network

import com.chatty.app.BuildConfig
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.auth.Auth
import io.github.jan.supabase.postgrest.Postgrest

/** Singleton Supabase client for the Android application. */
object SupabaseClientInstance {
    /** True when the build received both a Supabase URL and a publishable/anon key. */
    val isConfigured: Boolean = BuildConfig.SUPABASE_CONFIGURED

    val client =
        createSupabaseClient(
            supabaseUrl = BuildConfig.SUPABASE_URL.ifBlank { "https://placeholder.supabase.co" },
            supabaseKey = BuildConfig.SUPABASE_ANON_KEY.ifBlank { "placeholder-anon-key" },
        ) {
            install(Auth)
            install(Postgrest)
        }
}
