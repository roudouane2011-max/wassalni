package com.wassalni.wassalni_v2_app

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.ContextCompat
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var pendingAudioResult: MethodChannel.Result? = null

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 5810) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == android.content.pm.PackageManager.PERMISSION_GRANTED
            pendingAudioResult?.success(granted)
            pendingAudioResult = null
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // FCM channels with the Wassalni tones (owner, 2026-11-22):
        // offers / arrival / general, each with its own bundled
        // sound. Channels are immutable once created, so the
        // general channel is deleted and recreated to pick up its
        // sound on installs that predate the tones.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val attrs = android.media.AudioAttributes.Builder()
                .setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            fun toneUri(resName: String): android.net.Uri {
                val resId = resources.getIdentifier(resName, "raw", packageName)
                return android.net.Uri.parse("android.resource://$packageName/$resId")
            }
            fun ensureChannel(id: String, name: String, importance: Int, tone: String, recreate: Boolean) {
                if (recreate) mgr.deleteNotificationChannel(id)
                if (mgr.getNotificationChannel(id) == null) {
                    val ch = NotificationChannel(id, name, importance)
                    ch.setSound(toneUri(tone), attrs)
                    mgr.createNotificationChannel(ch)
                }
            }
            ensureChannel("wassalni_general", "تنبيهات وصلني", NotificationManager.IMPORTANCE_DEFAULT, "tone_general", true)
            ensureChannel("wassalni_offers", "طلبات الرحلات", NotificationManager.IMPORTANCE_HIGH, "tone_offer", false)
            ensureChannel("wassalni_arrival", "وصول السائق", NotificationManager.IMPORTANCE_HIGH, "tone_arrival", false)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Force-update gate support (2026-11-21): the Dart side reads
        // its own version code + package name through this channel -
        // no package_info plugin needed.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wassalni/appinfo")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "versionCode" -> {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
                            info.longVersionCode
                        else
                            @Suppress("DEPRECATION") info.versionCode.toLong()
                        result.success(code.toInt())
                    }
                    "versionName" -> {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        result.success(info.versionName)
                    }
                    "packageName" -> result.success(packageName)
                    "lowRam" -> {
                        val am = getSystemService(android.content.Context.ACTIVITY_SERVICE)
                            as android.app.ActivityManager
                        result.success(am.isLowRamDevice)
                    }
                    else -> result.notImplemented()
                }
            }
        // In-app alert tones (owner, 2026-11-22): the Dart side
        // plays the same bundled tones for foreground events.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wassalni/sound")
            .setMethodCallHandler { call, result ->
                if (call.method == "play") {
                    try {
                        val tone = call.argument<String>("tone") ?: "general"
                        val resId = resources.getIdentifier("tone_$tone", "raw", packageName)
                        if (resId != 0) {
                            val mp = android.media.MediaPlayer.create(this, resId)
                            mp.setOnCompletionListener { it.release() }
                            mp.start()
                        }
                    } catch (_: Exception) {
                    }
                    result.success(null)
                } else if (call.method == "ringerMode") {
                    // Splash sting gate (owner, 2026-11-30): the
                    // Dart side plays the splash signature only
                    // when the phone is in NORMAL ringer mode
                    // (0 = silent, 1 = vibrate, 2 = normal).
                    try {
                        val am = getSystemService(Context.AUDIO_SERVICE)
                            as android.media.AudioManager
                        result.success(am.ringerMode)
                    } catch (e: Exception) {
                        result.error("RINGER_MODE_FAILED", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wassalni/fgs")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                requestPermissions(
                                    arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
                                    5801
                                )
                            }
                            ContextCompat.startForegroundService(
                                this, Intent(this, WassalniFgsService::class.java)
                            )
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("FGS_START_FAILED", e.message, null)
                        }
                    }
                    "stop" -> {
                        try {
                            stopService(Intent(this, WassalniFgsService::class.java))
                        } catch (_: Exception) {
                        }
                        result.success(null)
                    }
                    "batteryIsExempt" -> {
                        val pm = getSystemService(PowerManager::class.java)
                        result.success(pm?.isIgnoringBatteryOptimizations(packageName) ?: false)
                    }
                    "batteryRequest" -> {
                        try {
                            val intent =
                                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                                    .setData(Uri.parse("package:$packageName"))
                            startActivity(intent)
                        } catch (_: Exception) {
                            try {
                                startActivity(
                                    Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                                )
                            } catch (_: Exception) {
                            }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // Audio-file permission for the MP3 folder picker (owner bug
        // report 2026-11-30): without READ_MEDIA_AUDIO (API 33+) /
        // READ_EXTERNAL_STORAGE (<=32), scoped storage makes the
        // Dart Directory listing of a picked folder throw, and the
        // folder falsely reads as "no audio files".
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wassalni/perms")
            .setMethodCallHandler { call, result ->
                val perm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
                    android.Manifest.permission.READ_MEDIA_AUDIO
                else
                    android.Manifest.permission.READ_EXTERNAL_STORAGE
                val grantedNow = ContextCompat.checkSelfPermission(this, perm) ==
                    android.content.pm.PackageManager.PERMISSION_GRANTED
                when (call.method) {
                    "audioGranted" -> result.success(grantedNow)
                    "requestAudio" -> {
                        if (grantedNow) {
                            result.success(true)
                        } else {
                            pendingAudioResult = result
                            requestPermissions(arrayOf(perm), 5810)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
