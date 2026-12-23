package com.notificationhandler.notification_handler

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PendingIntentCacheTest {
    @Test
    fun capsAtMaxEntriesAndEvictsOldest() {
        val cache = BoundedIntentCache<String>(PendingIntentCache.MAX_ENTRIES)
        for (i in 0 until PendingIntentCache.MAX_ENTRIES + 5) {
            cache.put("key-$i", "com.example.app", "intent-$i")
        }

        assertEquals(PendingIntentCache.MAX_ENTRIES, cache.size())
        for (i in 0 until 5) {
            assertFalse("Expected key-$i to be evicted", cache.containsKey("key-$i"))
        }
        assertTrue(cache.containsKey("key-5"))
        assertTrue(cache.containsKey("key-${PendingIntentCache.MAX_ENTRIES + 4}"))
    }

    @Test
    fun accessRefreshesLruRecency() {
        val cache = BoundedIntentCache<String>(3)
        cache.put("a", "pkg.one", "intent-a")
        cache.put("b", "pkg.one", "intent-b")
        cache.put("c", "pkg.one", "intent-c")

        // Touch "a" so "b" becomes least-recently-used.
        assertEquals("intent-a", cache.get("a"))

        cache.put("d", "pkg.one", "intent-d")

        assertEquals(3, cache.size())
        assertTrue(cache.containsKey("a"))
        assertFalse(cache.containsKey("b"))
        assertTrue(cache.containsKey("c"))
        assertTrue(cache.containsKey("d"))
    }

    @Test
    fun tryUseRemovesFailedOrThrowingEntries() {
        val cache = BoundedIntentCache<String>(10)
        cache.put("ok", "pkg.one", "intent-ok")
        cache.put("canceled", "pkg.one", "intent-canceled")
        cache.put("boom", "pkg.one", "intent-boom")

        assertTrue(cache.tryUse("ok") { it == "intent-ok" })
        assertTrue(cache.containsKey("ok"))

        assertFalse(cache.tryUse("canceled") { false })
        assertFalse(cache.containsKey("canceled"))

        assertFalse(cache.tryUse("boom") { throw IllegalStateException("canceled") })
        assertFalse(cache.containsKey("boom"))

        assertFalse(cache.tryUse("missing") { true })
    }

    @Test
    fun removeByKeysAndRemoveByPackage() {
        val cache = BoundedIntentCache<String>(20)
        cache.put("a1", "com.alpha", "i1")
        cache.put("a2", "com.alpha", "i2")
        cache.put("b1", "com.beta", "i3")
        cache.put("b2", "com.beta", "i4")

        cache.removeByKeys(listOf("b1", "nonexistent"))
        assertFalse(cache.containsKey("b1"))
        assertTrue(cache.containsKey("b2"))

        cache.removeByPackage("com.alpha")
        assertFalse(cache.containsKey("a1"))
        assertFalse(cache.containsKey("a2"))
        assertTrue(cache.containsKey("b2"))
        assertEquals(1, cache.size())
    }

    @Test
    fun clearRemovesAllEntriesAndIgnoresBlankKeys() {
        val cache = BoundedIntentCache<String>(10)
        cache.put("", "com.alpha", "ignored")
        cache.put("k1", "", "ignored")
        assertEquals(0, cache.size())

        cache.put("k1", "com.alpha", "i1")
        cache.put("k2", "com.beta", "i2")
        assertEquals(2, cache.size())

        cache.clear()
        assertEquals(0, cache.size())
        assertNull(cache.get("k1"))
        assertNull(cache.get("k2"))
    }
}
