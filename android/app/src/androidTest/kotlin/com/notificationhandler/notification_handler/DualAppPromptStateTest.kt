package com.notificationhandler.notification_handler

import android.content.Context
import android.content.ContextWrapper
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class DualAppPromptStateTest {
    private lateinit var context: Context
    private val key = "test.chat#999"

    @Before
    fun setup() {
        val target = InstrumentationRegistry.getInstrumentation().targetContext
        context = object : ContextWrapper(target) {
            override fun getSharedPreferences(name: String?, mode: Int) =
                super.getSharedPreferences("isolated_dual_app_prompt_test", mode)
        }
        DualAppDetector.reset(context)
    }

    @After
    fun cleanup() {
        DualAppDetector.reset(context)
    }

    @Test
    fun promptLimitPersistsAndResetClearsIt() {
        val generation = NativeScheduleStore.resetGeneration
        assertTrue(DualAppDetector.claimClonePrompt(context, key, generation))
        assertTrue(DualAppDetector.claimClonePrompt(context, key, generation))
        assertTrue(DualAppDetector.claimClonePrompt(context, key, generation))
        assertFalse(DualAppDetector.claimClonePrompt(context, key, generation))
        assertFalse(DualAppDetector.claimClonePrompt(context, key, generation + 1))
        DualAppDetector.reset(context)
        assertTrue(DualAppDetector.claimClonePrompt(context, key, generation))
    }

    @Test
    fun releasingAnUnshownPromptRestoresAnAttempt() {
        val generation = NativeScheduleStore.resetGeneration
        repeat(3) { assertTrue(DualAppDetector.claimClonePrompt(context, key, generation)) }
        DualAppDetector.releaseClonePrompt(context, key, generation)
        assertTrue(DualAppDetector.claimClonePrompt(context, key, generation))
        assertFalse(DualAppDetector.claimClonePrompt(context, key, generation))
    }
}
