package com.notificationhandler.notification_handler

import android.content.Context
import android.database.sqlite.SQLiteDatabase as AndroidDatabase
import android.database.sqlite.SQLiteException
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import net.zetetic.database.sqlcipher.SQLiteDatabase
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class EncryptedDatabaseTest {
    private val name = "isolated-encryption-test.db"
    private lateinit var context: Context

    @Before
    fun setup() {
        context = InstrumentationRegistry.getInstrumentation().targetContext
        cleanupFiles()
        context.getSharedPreferences("notiflow_database_keys", Context.MODE_PRIVATE)
            .edit().remove(name).commit()
    }

    @After
    fun cleanup() {
        cleanupFiles()
        context.getSharedPreferences("notiflow_database_keys", Context.MODE_PRIVATE)
            .edit().remove(name).commit()
    }

    private fun cleanupFiles() {
        context.deleteDatabase(name)
        context.deleteDatabase("$name.encrypted")
        context.deleteDatabase("$name.migrating")
    }

    @Test
    fun migratesExistingRowsAndVersionAndRemovesPlaintextOnlyAfterVerification() {
        context.openOrCreateDatabase(name, Context.MODE_PRIVATE, null).use { db ->
            db.execSQL("CREATE TABLE sample (id INTEGER PRIMARY KEY AUTOINCREMENT, message TEXT)")
            db.execSQL("INSERT INTO sample VALUES (1, 'synthetic private message')")
            db.execSQL("INSERT INTO sample VALUES (50, 'deleted')")
            db.execSQL("DELETE FROM sample WHERE id = 50")
            db.version = 5
        }
        context.getDatabasePath("$name.migrating").writeText("incomplete")

        val prepared = EncryptedDatabase.prepare(context, name)
        assertFalse(context.getDatabasePath(name).exists())
        assertFalse(context.getDatabasePath("$name.migrating").exists())
        val encrypted = context.getDatabasePath(prepared.name)
        val db = SQLiteDatabase.openDatabase(
            encrypted.absolutePath, prepared.password, null, SQLiteDatabase.OPEN_READWRITE, null
        )
        try {
            assertEquals(5, db.version)
            db.rawQuery("SELECT message FROM sample WHERE id = 1", null).use {
                assertTrue(it.moveToFirst())
                assertEquals("synthetic private message", it.getString(0))
            }
            db.execSQL("INSERT INTO sample (message) VALUES ('new')")
            db.rawQuery("SELECT id FROM sample WHERE message = 'new'", null).use {
                assertTrue(it.moveToFirst())
                assertEquals(51, it.getInt(0))
            }
        } finally {
            db.close()
        }
        try {
            AndroidDatabase.openDatabase(encrypted.absolutePath, null, AndroidDatabase.OPEN_READONLY).use { plain ->
                plain.rawQuery("SELECT message FROM sample", null).use { it.moveToFirst() }
            }
            fail("Encrypted database must not open as ordinary SQLite")
        } catch (_: SQLiteException) {
            // Expected: SQLite cannot read the encrypted database.
        }
        val reopened = EncryptedDatabase.prepare(context, name)
        assertArrayEquals(prepared.password, reopened.password)
    }

    @Test
    fun corruptOriginalIsNotReplacedOrDeleted() {
        val source = context.getDatabasePath(name)
        source.parentFile?.mkdirs()
        source.writeText("not a database")
        try {
            EncryptedDatabase.prepare(context, name)
            fail("Invalid database must not be migrated")
        } catch (_: Exception) {
            assertEquals("not a database", source.readText())
            assertFalse(context.getDatabasePath("$name.encrypted").exists())
        }
    }

    @Test
    fun failedMigrationCanRetryAfterOriginalIsRepaired() {
        val source = context.getDatabasePath(name)
        source.parentFile?.mkdirs()
        source.writeText("not a database")
        try {
            EncryptedDatabase.prepare(context, name)
            fail("Invalid database must not be migrated")
        } catch (_: Exception) {
            assertTrue(source.delete())
        }
        context.openOrCreateDatabase(name, Context.MODE_PRIVATE, null).use {
            it.execSQL("CREATE TABLE sample (value TEXT)")
            it.execSQL("INSERT INTO sample VALUES ('recovered')")
        }
        val prepared = EncryptedDatabase.prepare(context, name)
        SQLiteDatabase.openDatabase(
            context.getDatabasePath(prepared.name).absolutePath,
            prepared.password, null, SQLiteDatabase.OPEN_READWRITE, null
        ).use { db ->
            db.rawQuery("SELECT value FROM sample", null).use {
                assertTrue(it.moveToFirst())
                assertEquals("recovered", it.getString(0))
            }
        }
        assertFalse(source.exists())
    }

    @Test
    fun missingKeyDoesNotOverwriteEncryptedDatabaseOrDeleteOriginal() {
        context.openOrCreateDatabase(name, Context.MODE_PRIVATE, null).use {
            it.execSQL("CREATE TABLE sample (value TEXT)")
            it.execSQL("INSERT INTO sample VALUES ('original')")
        }
        val prepared = EncryptedDatabase.prepare(context, name)
        val encrypted = context.getDatabasePath(prepared.name)
        val encryptedBytes = encrypted.readBytes()
        val original = context.getDatabasePath(name)
        original.writeText("recoverable original")
        context.getSharedPreferences("notiflow_database_keys", Context.MODE_PRIVATE)
            .edit().remove(name).commit()

        try {
            EncryptedDatabase.prepare(context, name)
            fail("A missing key must not be replaced")
        } catch (_: IllegalStateException) {
            assertArrayEquals(encryptedBytes, encrypted.readBytes())
            assertEquals("recoverable original", original.readText())
        }
    }

    @Test
    fun incompleteMigrationWithoutOriginalIsNotReplaced() {
        val temporary = context.getDatabasePath("$name.migrating")
        temporary.parentFile?.mkdirs()
        temporary.writeText("interrupted data")
        try {
            EncryptedDatabase.prepare(context, name)
            fail("Incomplete migration without an original must stop")
        } catch (_: IllegalStateException) {
            assertEquals("interrupted data", temporary.readText())
            assertFalse(context.getDatabasePath("$name.encrypted").exists())
        }
    }

    @Test
    fun invalidEncryptedCopyDoesNotDeleteRemainingOriginal() {
        context.openOrCreateDatabase(name, Context.MODE_PRIVATE, null).use {
            it.execSQL("CREATE TABLE sample (value TEXT)")
            it.execSQL("INSERT INTO sample VALUES ('original')")
        }
        val prepared = EncryptedDatabase.prepare(context, name)
        val encrypted = context.getDatabasePath(prepared.name)
        encrypted.writeText("invalid encrypted database")
        val original = context.getDatabasePath(name)
        original.writeText("recoverable original")
        try {
            EncryptedDatabase.prepare(context, name)
            fail("Invalid encrypted database must not be accepted")
        } catch (_: Exception) {
            assertEquals("recoverable original", original.readText())
            assertEquals("invalid encrypted database", encrypted.readText())
        }
    }
}
