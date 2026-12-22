package com.notificationhandler.notification_handler

import android.app.ActivityOptions
import android.app.PendingIntent
import android.os.Build

/**
 * Pure-Kotlin thread-safe bounded LRU cache keyed by notification key and tagged
 * with package name so entries can be invalidated individually, by package, or all
 * at once. Split from [PendingIntentCache] so JVM unit tests can exercise LRU
 * eviction and invalidation without Android framework stubs.
 */
internal class BoundedIntentCache<T>(private val maxSize: Int = PendingIntentCache.MAX_ENTRIES) {
    init {
        require(maxSize > 0) { "maxSize must be positive" }
    }

    private data class Entry<T>(val packageName: String, val value: T)

    private val lock = Any()
    private val map = object : LinkedHashMap<String, Entry<T>>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Entry<T>>?): Boolean =
            size > maxSize
    }

    fun put(key: String, packageName: String, value: T) {
        if (key.isBlank() || packageName.isBlank()) return
        synchronized(lock) {
            map[key] = Entry(packageName, value)
        }
    }

    fun get(key: String): T? {
        if (key.isBlank()) return null
        return synchronized(lock) { map[key]?.value }
    }

    fun containsKey(key: String): Boolean =
        synchronized(lock) { map.containsKey(key) }

    /**
     * Invokes [action] with the cached value for [key] outside the cache lock.
     * If [key] is missing, [action] returns false, or [action] throws, removes
     * the stale entry (if still unchanged) and returns false.
     */
    fun tryUse(key: String, action: (T) -> Boolean): Boolean {
        if (key.isBlank()) return false
        val entry = synchronized(lock) { map[key] } ?: return false
        val succeeded = try {
            action(entry.value)
        } catch (_: Exception) {
            false
        }
        if (!succeeded) {
            synchronized(lock) {
                if (map[key] === entry) {
                    map.remove(key)
                }
            }
        }
        return succeeded
    }

    fun removeByKeys(keys: Collection<String>) {
        if (keys.isEmpty()) return
        synchronized(lock) {
            for (key in keys) {
                if (key.isNotBlank()) map.remove(key)
            }
        }
    }

    fun removeByPackage(packageName: String) {
        if (packageName.isBlank()) return
        synchronized(lock) {
            val it = map.entries.iterator()
            while (it.hasNext()) {
                if (it.next().value.packageName == packageName) {
                    it.remove()
                }
            }
        }
    }

    fun clear() {
        synchronized(lock) {
            map.clear()
        }
    }

    fun size(): Int = synchronized(lock) { map.size }
}

/**
 * In-memory bounded LRU cache of notification [PendingIntent]s so tapping an entry
 * in Activity or Catch-Up Digest can open the exact conversation/screen instead of
 * only the app's launcher activity.
 */
object PendingIntentCache {
    const val MAX_ENTRIES = 200

    private val store = BoundedIntentCache<PendingIntent>(MAX_ENTRIES)

    fun put(key: String, packageName: String, intent: PendingIntent?) {
        if (key.isBlank() || packageName.isBlank() || intent == null) return
        store.put(key, packageName, intent)
    }

    /**
     * Fires the cached [PendingIntent] for [key]. Returns false (and evicts the
     * entry) on cache miss or if the PendingIntent has been canceled/expired.
     */
    fun tryOpen(key: String?): Boolean {
        if (key.isNullOrBlank()) return false
        return store.tryUse(key) { intent ->
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    val options = ActivityOptions.makeBasic()
                        .setPendingIntentBackgroundActivityStartMode(
                            ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
                        )
                        .toBundle()
                    intent.send(options)
                } else {
                    intent.send()
                }
                true
            } catch (_: PendingIntent.CanceledException) {
                false
            }
        }
    }

    fun removeByKeys(keys: Collection<String>) {
        store.removeByKeys(keys)
    }

    fun removeByPackage(packageName: String) {
        store.removeByPackage(packageName)
    }

    fun clear() {
        store.clear()
    }

    fun size(): Int = store.size()
}
