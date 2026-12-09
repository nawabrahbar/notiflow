package com.notificationhandler.notification_handler

import java.nio.ByteBuffer
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/** Process-local, bounded fingerprints; never persisted or exported. */
internal class SensitiveRepeatCache(
    private val nowNanos: () -> Long = System::nanoTime
) {
    private data class Entry(val digest: ByteArray, val createdNanos: Long)

    private val key = ByteArray(32).also { SecureRandom().nextBytes(it) }
    private val entries = object : LinkedHashMap<Long, Entry>(256, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Long, Entry>?): Boolean = size > 256
    }

    fun fingerprint(title: String, message: String, subText: String): ByteArray {
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(key, "HmacSHA256"))
        for (field in listOf(title, message, subText)) {
            val bytes = field.toByteArray(Charsets.UTF_8)
            mac.update(ByteBuffer.allocate(Int.SIZE_BYTES).putInt(bytes.size).array())
            mac.update(bytes)
        }
        return mac.doFinal()
    }

    fun matches(id: Long, digest: ByteArray): Boolean {
        val entry = entries[id] ?: return false
        val age = nowNanos() - entry.createdNanos
        if (age < 0 || age > 30_000_000_000L) {
            entries.remove(id)
            return false
        }
        return MessageDigest.isEqual(entry.digest, digest)
    }

    fun put(id: Long, digest: ByteArray) {
        entries[id] = Entry(digest, nowNanos())
    }

    fun remove(id: Long) {
        entries.remove(id)
    }

    fun clear() {
        entries.clear()
    }
}
