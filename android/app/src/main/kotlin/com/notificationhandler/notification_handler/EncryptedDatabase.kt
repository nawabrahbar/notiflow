package com.notificationhandler.notification_handler

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.system.Os
import android.system.OsConstants
import android.util.Base64
import net.zetetic.database.DatabaseErrorHandler
import net.zetetic.database.sqlcipher.SQLiteDatabase
import java.io.File
import java.io.RandomAccessFile
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal data class PreparedDatabase(val name: String, val password: ByteArray)

internal object EncryptedDatabase {
    private const val KEY_ALIAS = "notiflow.database.wrapping.v1"
    private const val KEY_PREFS = "notiflow_database_keys"
    private const val GCM_TAG_BITS = 128
    private val lock = Any()

    // SQLCipher's default corruption handler must never remove user data.
    private val preserveOnCorruption = DatabaseErrorHandler { _, error -> throw error }

    fun prepare(context: Context, name: String): PreparedDatabase = synchronized(lock) {
        require(name.isNotEmpty() && !name.contains('/') && !name.contains('\\'))
        System.loadLibrary("sqlcipher")
        val app = context.applicationContext
        val encryptedName = "$name.encrypted"
        val temporaryName = "$name.migrating"
        val source = app.getDatabasePath(name)
        val encrypted = app.getDatabasePath(encryptedName)
        val temporary = app.getDatabasePath(temporaryName)
        val password = databasePassword(app, name, encrypted.exists())

        fun hasFiles(databaseName: String): Boolean =
            listOf("", "-wal", "-shm", "-journal").any {
                app.getDatabasePath("$databaseName$it").exists()
            }
        fun deleteFiles(databaseName: String) {
            app.deleteDatabase(databaseName)
            check(!hasFiles(databaseName)) { "Could not remove database files after migration" }
        }

        if (encrypted.exists()) {
            verify(encrypted, password)
            syncDirectory(encrypted)
            if (hasFiles(name)) deleteFiles(name)
            if (hasFiles(temporaryName)) deleteFiles(temporaryName)
        } else if (source.exists()) {
            if (hasFiles(temporaryName)) deleteFiles(temporaryName)
            migrate(source, temporary, encrypted, password)
            deleteFiles(name)
        } else if (hasFiles(temporaryName) || hasFiles(name)) {
            error("Database migration is incomplete and its original is missing")
        }
        PreparedDatabase(encryptedName, password)
    }

    private fun databasePassword(context: Context, name: String, encryptedExists: Boolean): ByteArray {
        val prefs = context.getSharedPreferences(KEY_PREFS, Context.MODE_PRIVATE)
        val encoded = prefs.getString(name, null)
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (encoded == null && encryptedExists) {
            error("The encrypted database key is unavailable")
        }
        if (encoded != null && !store.containsAlias(KEY_ALIAS)) {
            error("The database wrapping key is unavailable")
        }
        val wrappingKey = if (store.containsAlias(KEY_ALIAS)) {
            store.getKey(KEY_ALIAS, null) as? SecretKey
                ?: error("The database wrapping key is invalid")
        } else {
            KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
                init(
                    KeyGenParameterSpec.Builder(
                        KEY_ALIAS,
                        KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
                    )
                        .setKeySize(256)
                        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                        .build()
                )
            }.generateKey()
        }

        if (encoded != null) {
            val wrapped = Base64.decode(encoded, Base64.NO_WRAP)
            require(wrapped.size > 12 + GCM_TAG_BITS / 8) { "Invalid database key" }
            return Cipher.getInstance("AES/GCM/NoPadding").run {
                init(Cipher.DECRYPT_MODE, wrappingKey, GCMParameterSpec(GCM_TAG_BITS, wrapped.copyOfRange(0, 12)))
                updateAAD(name.toByteArray(Charsets.UTF_8))
                doFinal(wrapped.copyOfRange(12, wrapped.size))
            }
        }

        val random = ByteArray(32).also { SecureRandom().nextBytes(it) }
        val password = random.joinToString("") { "%02x".format(it.toInt() and 0xff) }
            .toByteArray(Charsets.US_ASCII)
        random.fill(0)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(Cipher.ENCRYPT_MODE, wrappingKey)
            updateAAD(name.toByteArray(Charsets.UTF_8))
        }
        val wrapped = cipher.iv + cipher.doFinal(password)
        check(prefs.edit().putString(name, Base64.encodeToString(wrapped, Base64.NO_WRAP)).commit()) {
            "Could not save the encrypted database key"
        }
        return password
    }

    private fun migrate(source: File, temporary: File, encrypted: File, password: ByteArray) {
        check(source.isFile) { "Original database is unavailable" }
        temporary.parentFile?.let { check(it.isDirectory || it.mkdirs()) }
        SQLiteDatabase.openOrCreateDatabase(temporary, password, null, preserveOnCorruption).use {
            it.execSQL("PRAGMA user_version = 0")
        }
        val old = SQLiteDatabase.openDatabase(
            source.absolutePath, ByteArray(0), null, SQLiteDatabase.OPEN_READWRITE,
            preserveOnCorruption, null
        )
        try {
            old.rawQuery("PRAGMA wal_checkpoint(FULL)", null).use { cursor ->
                check(cursor.moveToFirst() && cursor.getInt(0) == 0) { "Database checkpoint is busy" }
            }
            val version = old.rawQuery("PRAGMA user_version", null).use { cursor ->
                check(cursor.moveToFirst())
                cursor.getInt(0)
            }
            old.execSQL("ATTACH DATABASE ? AS encrypted KEY ?", arrayOf(temporary.absolutePath, String(password, Charsets.US_ASCII)))
            try {
                old.rawQuery("SELECT sqlcipher_export('encrypted')", null).use { cursor ->
                    check(cursor.moveToFirst())
                }
                old.execSQL("PRAGMA encrypted.user_version = $version")
                val tables = old.rawQuery(
                    "SELECT name FROM main.sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
                    null
                ).use { cursor ->
                    buildList {
                        while (cursor.moveToNext()) add(cursor.getString(0))
                    }
                }
                for (table in tables) {
                    val quoted = "\"" + table.replace("\"", "\"\"") + "\""
                    old.rawQuery(
                        "SELECT (SELECT count(*) FROM main.$quoted), (SELECT count(*) FROM encrypted.$quoted)",
                        null
                    ).use { cursor ->
                        check(cursor.moveToFirst() && cursor.getLong(0) == cursor.getLong(1)) {
                            "Encrypted database row count does not match the original"
                        }
                    }
                    old.rawQuery(
                        "SELECT * FROM main.$quoted EXCEPT SELECT * FROM encrypted.$quoted LIMIT 1",
                        null
                    ).use { cursor ->
                        check(!cursor.moveToFirst()) { "Encrypted database contents do not match the original" }
                    }
                }
            } finally {
                old.execSQL("DETACH DATABASE encrypted")
            }
        } finally {
            old.close()
        }
        verify(temporary, password)
        RandomAccessFile(temporary, "rw").use { it.fd.sync() }
        check(!encrypted.exists()) { "Encrypted database already exists" }
        Os.rename(temporary.absolutePath, encrypted.absolutePath)
        syncDirectory(encrypted)
        verify(encrypted, password)
    }

    private fun syncDirectory(file: File) {
        val directory = Os.open(file.parent, OsConstants.O_RDONLY, 0)
        try {
            Os.fsync(directory)
        } finally {
            Os.close(directory)
        }
    }

    private fun verify(file: File, password: ByteArray) {
        val db = SQLiteDatabase.openDatabase(
            file.absolutePath, password, null, SQLiteDatabase.OPEN_READWRITE,
            preserveOnCorruption, null
        )
        try {
            db.rawQuery("PRAGMA integrity_check", null).use { cursor ->
                check(cursor.moveToFirst() && cursor.getString(0) == "ok" && !cursor.moveToNext()) {
                    "Encrypted database integrity check failed"
                }
            }
            db.rawQuery("PRAGMA cipher_integrity_check", null).use { cursor ->
                check(!cursor.moveToFirst()) { "Encrypted database authentication failed" }
            }
        } finally {
            db.close()
        }
    }
}
