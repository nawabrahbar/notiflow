package com.notificationhandler.notification_handler

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.notificationhandler/bridge"
    private var bridge: AndroidNotificationBridge? = null
    private var updates: PlayAppUpdateBridge? = null
    private var pendingDigestOpen = false
    private var pendingInsightsOpen = false
    private var pendingWidgetDestination: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        bridge = AndroidNotificationBridge(applicationContext, channel, this)
        updates = PlayAppUpdateBridge(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        updates?.dispose()
        updates = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AppThemePrefs.applyWindowBackground(this)
        handleDestination(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleDestination(intent)
    }

    private fun handleDestination(intent: Intent?) {
        when (intent?.action) {
            // Widget navigation must not acknowledge a posted Digest summary.
            OverviewWidgets.OPEN_APPS, OverviewWidgets.OPEN_DIGEST -> {
                pendingWidgetDestination = if (intent.action == OverviewWidgets.OPEN_APPS) "apps" else "digest"
                intent.action = Intent.ACTION_MAIN
                bridge?.notifyOpenWidget()
            }
            DigestNotifier.ACTION_OPEN_DIGEST -> {
                DigestNotifier.markReviewed(applicationContext, intent)
                intent.action = Intent.ACTION_MAIN
                pendingDigestOpen = true
                bridge?.notifyOpenDigest()
            }
            DigestNotifier.ACTION_OPEN_INSIGHTS -> {
                intent.action = Intent.ACTION_MAIN
                pendingInsightsOpen = true
                bridge?.notifyOpenInsights()
            }
        }
    }

    fun consumePendingWidgetDestination(): String? =
        pendingWidgetDestination.also { pendingWidgetDestination = null }

    fun consumePendingDigestOpen(): Boolean {
        val pending = pendingDigestOpen
        pendingDigestOpen = false
        return pending
    }

    fun consumePendingInsightsOpen(): Boolean {
        val pending = pendingInsightsOpen
        pendingInsightsOpen = false
        return pending
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (updates?.handleActivityResult(requestCode, resultCode) == true) return
        if (bridge?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (bridge?.handlePermissionResult(requestCode) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
