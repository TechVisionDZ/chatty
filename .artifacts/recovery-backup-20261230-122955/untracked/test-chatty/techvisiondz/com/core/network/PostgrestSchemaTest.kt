package chatty.techvisiondz.com.core.network

import io.github.jan.supabase.postgrest.Postgrest
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PostgrestSchemaTest {
    private val mainSourceRoot = File("src/main/kotlin")

    private fun kotlinSourceFiles(): List<File> =
        mainSourceRoot.walkTopDown().filter { it.isFile && it.extension == "kt" }.toList()

    private fun source(relativePath: String): String {
        val file = File(mainSourceRoot, relativePath)
        assertTrue("Source file is missing: ${file.path}", file.isFile)
        return file.readText()
    }

    @Test
    fun `postgrest config targets the chatty schema`() {
        val config = Postgrest.Config().apply { configureChattySchema() }

        assertEquals("chatty", CHATTY_SCHEMA)
        assertEquals("chatty", config.defaultSchema)
    }

    @Test
    fun `supabase client installs postgrest with chatty schema`() {
        val clientSource = source("chatty/techvisiondz/com/core/network/SupabaseClient.kt")

        assertTrue(
            "Postgrest must be installed with configureChattySchema()",
            Regex("""install\(Postgrest\)\s*\{\s*configureChattySchema\(\)\s*\}""").containsMatchIn(clientSource),
        )
    }

    @Test
    fun `rpc helper relies on the configured chatty schema`() {
        val rpcPattern = Regex("""\.rpc\(""")
        val filesWithRpcCalls =
            kotlinSourceFiles().filter { rpcPattern.containsMatchIn(it.readText()) }
                .map { it.relativeTo(mainSourceRoot).invariantSeparatorsPath }

        assertEquals(
            listOf("chatty/techvisiondz/com/core/data/ChattyRepository.kt"),
            filesWithRpcCalls,
        )

        val repositorySource = source("chatty/techvisiondz/com/core/data/ChattyRepository.kt")
        assertTrue(repositorySource.contains("val result = postgrest.rpc(name, params)"))
        assertEquals(1, rpcPattern.findAll(repositorySource).count())
        assertFalse("RPC helper must not override the configured schema", repositorySource.contains("defaultSchema"))
        assertFalse("RPC helper must not target public", repositorySource.contains("schema = \"public\""))
    }

    @Test
    fun `all table queries keep an explicit chatty schema`() {
        val fromCallPattern = Regex("""\.from\(\s*([^,)]+)""")
        val schemas = mutableListOf<String>()

        kotlinSourceFiles().forEach { file ->
            fromCallPattern.findAll(file.readText()).forEach { match ->
                val schema = match.groupValues[1].trim()
                schemas += schema
                assertTrue(
                    "Table query in ${file.name} must set the chatty schema, got $schema",
                    schema == "\"chatty\"" || schema == "CHATTY_SCHEMA",
                )
            }
        }

        assertTrue("Expected explicit chatty table queries", schemas.isNotEmpty())
    }

    @Test
    fun `no main source falls back to the public schema`() {
        val publicSchemaPattern =
            Regex("""(defaultSchema\s*=\s*"public"|from\(\s*"public"\s*,|schema\s*=\s*"public")""")

        kotlinSourceFiles().forEach { file ->
            assertFalse(
                "Unexpected public schema fallback in ${file.name}",
                publicSchemaPattern.containsMatchIn(file.readText()),
            )
        }
    }

    @Test
    fun `every rpc called by the repository exists in the chatty migrations`() {
        val repositorySource = source("chatty/techvisiondz/com/core/data/ChattyRepository.kt")
        val rpcNames =
            Regex("""\b(?:rpc|rpcArray|rpcScalar)\(\s*"([a-z0-9_]+)"""")
                .findAll(repositorySource)
                .map { it.groupValues[1] }
                .toSet()
        val migrationsDir = File("../../../supabase/migrations")
        assertTrue("Migrations directory is missing: ${migrationsDir.absolutePath}", migrationsDir.isDirectory)
        val migrationsSql =
            migrationsDir.listFiles { file -> file.isFile && file.extension == "sql" }
                ?.joinToString("\n") { it.readText() }
                .orEmpty()
        val chattyFunctions =
            Regex("""CREATE\s+OR\s+REPLACE\s+FUNCTION\s+chatty\.([a-z0-9_]+)\s*\(""", RegexOption.IGNORE_CASE)
                .findAll(migrationsSql)
                .map { it.groupValues[1] }
                .toSet()

        assertTrue("Expected repository RPC calls", rpcNames.isNotEmpty())
        rpcNames.forEach { name ->
            assertTrue("RPC $name is missing from the chatty schema migrations", name in chattyFunctions)
        }
    }
}
