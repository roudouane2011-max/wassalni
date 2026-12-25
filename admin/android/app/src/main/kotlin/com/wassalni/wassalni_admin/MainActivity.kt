package com.wassalni.wassalni_admin

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // FCM channel for admin alerts (owner, 2026-11-22): driver
        // registrations, topup requests, subscription offers and
        // new subscribers reach the admin's phone as push. The
        // channel carries the bundled general Wassalni tone; it is
        // deleted and recreated so installs that predate the tone
        // pick the sound up.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            val resId = resources.getIdentifier("tone_general", "raw", packageName)
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            nm.deleteNotificationChannel("wassalni_general")
            val ch = NotificationChannel(
                "wassalni_general", "تنبيهات وصلني", NotificationManager.IMPORTANCE_DEFAULT)
            if (resId != 0) {
                ch.setSound(
                    Uri.parse("android.resource://$packageName/$resId"), attrs)
            }
            nm.createNotificationChannel(ch)
        }
    }
}
