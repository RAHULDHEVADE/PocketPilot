package dev.pocketpilot.pocketpilot

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.view.WindowManager
import android.Manifest.permission.POST_NOTIFICATIONS

class MainActivity : FlutterActivity() {
    private val channel = "pilot-status"
    private var permissionReply: MethodChannel.Result? = null

    private fun allowed() = Build.VERSION.SDK_INT < 33 ||
        checkSelfPermission(POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(channel, "Session updates", NotificationManager.IMPORTANCE_DEFAULT))
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "dev.pocketpilot/notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermission" -> {
                        if (allowed()) result.success(manager.areNotificationsEnabled())
                        else if (permissionReply != null) result.success(false)
                        else {
                            permissionReply = result
                            requestPermissions(arrayOf(POST_NOTIFICATIONS), 722)
                        }
                    }
                    "notify" -> {
                        if (!allowed() || !manager.areNotificationsEnabled()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val open = PendingIntent.getActivity(this, 0,
                            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                        @Suppress("DEPRECATION")
                        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channel)
                            else Notification.Builder(this)
                        val notice = builder.setSmallIcon(R.drawable.ic_notice)
                            .setContentTitle(call.argument<String>("title")?.take(50) ?: "PocketPilot")
                            .setContentText(call.argument<String>("body")?.take(100) ?: "Session updated")
                            .setVisibility(Notification.VISIBILITY_PRIVATE)
                            .setContentIntent(open).setAutoCancel(true).build()
                        try {
                            manager.notify(722, notice)
                            result.success(true)
                        } catch (_: SecurityException) { result.success(false) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == 722) {
            permissionReply?.success(allowed())
            permissionReply = null
        }
    }
}
