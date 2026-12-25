// WassalniFgsService.kt — foreground service for driver mode.
// APPLY: copy into each PC project's MainActivity package folder:
//   dev:     app/src/main/kotlin/com/wassalni/client/dev/
//   release: app-release/src/main/kotlin/com/wassalni/client/
// Set the package line to the project's own package. See README.md.
package com.wassalni.wassalni_v2_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/// Keeps the driver app at foreground priority while he is online, so
/// Android does not throttle the GPS stream / WebSocket when the app
/// leaves the foreground. The service itself does no location work -
/// the Dart side keeps publishing; this only holds the process up,
/// behind the persistent notification Android requires.
class WassalniFgsService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm?.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "وضع السائق",
                    NotificationManager.IMPORTANCE_LOW
                )
            )
        }
        val launch = packageManager.getLaunchIntentForPackage(packageName)
        val pi = PendingIntent.getActivity(
            this, 0, launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder: Notification.Builder =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                Notification.Builder(this, CHANNEL_ID)
            else
                @Suppress("DEPRECATION") Notification.Builder(this)
        val notif: Notification = builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("وصلني58 — أنت متصل")
            .setContentText("تستقبل طلبات الرحلات")
            .setContentIntent(pi)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        } else {
            startForeground(NOTIF_ID, notif)
        }
        return START_STICKY
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION") stopForeground(true)
        }
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_ID = "wassalni_driver"
        private const val NOTIF_ID = 58
    }
}
