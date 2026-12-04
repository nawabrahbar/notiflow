package com.notificationhandler.notification_handler

import android.app.Activity
import android.content.IntentSender
import android.util.Log
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/** Owns one Play manager and listener for the lifetime of the Flutter activity. */
class PlayAppUpdateBridge(
    private val activity: Activity,
    messenger: BinaryMessenger
) {
    companion object {
        private const val REQUEST_UPDATE = 9107
    }

    private val manager = AppUpdateManagerFactory.create(activity)
    private val methods = MethodChannel(messenger, "com.notificationhandler/app_updates")
    private val events = EventChannel(messenger, "com.notificationhandler/app_update_states")
    private var sink: EventChannel.EventSink? = null
    private var pendingFlow: MethodChannel.Result? = null
    private var disposed = false
    private val listener = InstallStateUpdatedListener { state ->
        sink?.success(state.installStatus())
    }

    init {
        manager.registerListener(listener)
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink?) {
                sink = eventSink
                manager.appUpdateInfo.addOnSuccessListener { info ->
                    if (!disposed) sink?.success(info.installStatus())
                }.addOnFailureListener { error ->
                    Log.w("NotiflowUpdate", "Could not read update progress", error)
                    if (!disposed) sink?.error("UPDATE_PROGRESS_FAILED", error.message, null)
                }
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
        methods.setMethodCallHandler { call, result ->
            when (call.method) {
                "checkForUpdate" -> manager.appUpdateInfo
                    .addOnSuccessListener { info ->
                        if (!disposed) result.success(mapOf(
                            "updateAvailability" to info.updateAvailability(),
                            "immediateAllowed" to info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE),
                            "flexibleAllowed" to info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE),
                            "availableVersionCode" to info.availableVersionCode(),
                            "installStatus" to info.installStatus(),
                            "packageName" to info.packageName(),
                            "clientVersionStalenessDays" to info.clientVersionStalenessDays(),
                            "updatePriority" to info.updatePriority()
                        ))
                    }
                    .addOnFailureListener { error ->
                        if (!disposed) result.error("UPDATE_CHECK_FAILED", error.message, null)
                    }
                "startFlexibleUpdate" -> startFlow(AppUpdateType.FLEXIBLE, result)
                "performImmediateUpdate" -> startFlow(AppUpdateType.IMMEDIATE, result)
                "completeFlexibleUpdate" -> manager.appUpdateInfo
                    .addOnSuccessListener { info ->
                        if (disposed) return@addOnSuccessListener
                        if (info.installStatus() != InstallStatus.DOWNLOADED) {
                            result.error("UPDATE_NOT_DOWNLOADED", "The update is not ready to install.", null)
                        } else {
                            manager.completeUpdate()
                                .addOnSuccessListener {
                                    if (!disposed) result.success(null)
                                }
                                .addOnFailureListener { error ->
                                    if (!disposed) result.error("UPDATE_INSTALL_FAILED", error.message, null)
                                }
                        }
                    }
                    .addOnFailureListener { error ->
                        if (!disposed) result.error("UPDATE_CHECK_FAILED", error.message, null)
                    }
                else -> result.notImplemented()
            }
        }
    }

    private fun startFlow(type: Int, result: MethodChannel.Result) {
        if (pendingFlow != null) {
            result.error("UPDATE_BUSY", "An update flow is already open.", null)
            return
        }
        pendingFlow = result
        manager.appUpdateInfo.addOnSuccessListener { info ->
            if (disposed) return@addOnSuccessListener
            val eligible = info.isUpdateTypeAllowed(type) && if (type == AppUpdateType.IMMEDIATE) {
                info.updateAvailability() == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS
            } else {
                info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE
            }
            if (!eligible) {
                finishFlow("UPDATE_NOT_ALLOWED", "This update flow is not available.")
                return@addOnSuccessListener
            }
            try {
                val started = manager.startUpdateFlowForResult(
                    info,
                    activity,
                    AppUpdateOptions.defaultOptions(type),
                    REQUEST_UPDATE
                )
                if (!started) finishFlow("IN_APP_UPDATE_FAILED", "Could not start the update.")
            } catch (error: IntentSender.SendIntentException) {
                finishFlow("IN_APP_UPDATE_FAILED", error.message)
            }
        }.addOnFailureListener { error ->
            if (!disposed) finishFlow("UPDATE_CHECK_FAILED", error.message)
        }
    }

    private fun finishFlow(code: String? = null, message: String? = null) {
        val result = pendingFlow ?: return
        pendingFlow = null
        if (code == null) result.success(null) else result.error(code, message, null)
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST_UPDATE) return false
        when (resultCode) {
            Activity.RESULT_OK -> finishFlow()
            Activity.RESULT_CANCELED -> finishFlow("USER_DENIED_UPDATE", "Update cancelled.")
            else -> finishFlow("IN_APP_UPDATE_FAILED", "The update could not start.")
        }
        return true
    }

    fun dispose() {
        disposed = true
        finishFlow("UPDATE_ACTIVITY_CLOSED", "The update activity closed.")
        manager.unregisterListener(listener)
        sink = null
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
    }
}
