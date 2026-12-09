package com.notificationhandler.notification_handler

import org.junit.Assert.*
import org.junit.Test

class SensitiveRepeatCacheTest {
    @Test
    fun fingerprintsAreKeyedFramedAndExpire() {
        var now = 0L
        val cache = SensitiveRepeatCache { now }
        val other = SensitiveRepeatCache { now }
        val fingerprint = cache.fingerprint("ab", "c", "")
        assertFalse(fingerprint.contentEquals(other.fingerprint("ab", "c", "")))
        assertFalse(fingerprint.contentEquals(cache.fingerprint("a", "bc", "")))
        cache.put(1, fingerprint)
        assertTrue(cache.matches(1, cache.fingerprint("ab", "c", "")))
        assertFalse(cache.matches(1, cache.fingerprint("ab", "d", "")))
        now = 30_000_000_001L
        assertFalse(cache.matches(1, fingerprint))
    }

    @Test
    fun cacheIsBoundedAndCanBeCleared() {
        val cache = SensitiveRepeatCache()
        val fingerprint = cache.fingerprint("OTP", "123456", "")
        for (id in 0L..256L) cache.put(id, fingerprint)
        assertFalse(cache.matches(0, fingerprint))
        assertTrue(cache.matches(256, fingerprint))
        cache.clear()
        assertFalse(cache.matches(256, fingerprint))
    }
}
