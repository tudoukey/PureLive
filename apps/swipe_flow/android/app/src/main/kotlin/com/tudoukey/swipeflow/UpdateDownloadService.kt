package com.tudoukey.swipeflow

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

/**
 * Foreground lifetime of an in-app update download. The download itself
 * stays in Dart (FileDownloader, resumable .part file); this service only
 * keeps the process alive while the app is in the background and shows
 * the progress notification, so switching away no longer kills the
 * connection and forces a restart.
 */
class UpdateDownloadService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
            else -> {
                val title = intent?.getStringExtra(EXTRA_TITLE)?.take(120)?.ifEmpty { null } ?: "正在下载更新"
                val percent = intent?.getIntExtra(EXTRA_PERCENT, -1) ?: -1
                val notification = buildNotification(title, percent)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
                } else {
                    startForeground(NOTIFICATION_ID, notification)
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun buildNotification(title: String, percent: Int): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "更新下载", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "应用内更新包的下载进度"
                },
            )
        }
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        if (percent in 0..100) {
            builder.setContentText("$percent%")
            builder.setProgress(100, percent, false)
        } else {
            builder.setProgress(0, 0, true)
        }
        return builder.build()
    }

    companion object {
        private const val ACTION_START = "com.tudoukey.swipeflow.update_download.START"
        private const val ACTION_STOP = "com.tudoukey.swipeflow.update_download.STOP"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_PERCENT = "percent"
        private const val CHANNEL_ID = "swipe_flow_update_download"
        private const val NOTIFICATION_ID = 20260907

        fun start(context: Context, title: String, percent: Int) {
            val intent = Intent(context, UpdateDownloadService::class.java)
                .setAction(ACTION_START)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_PERCENT, percent)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.startService(
                Intent(context, UpdateDownloadService::class.java).setAction(ACTION_STOP),
            )
        }
    }
}

/** Dart side: `swipe_flow/update_download` start/progress/stop. */
internal class UpdateDownloadPlugin : FlutterPlugin {
    private var channel: MethodChannel? = null
    private var context: Context? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also { channel ->
            channel.setMethodCallHandler { call, result ->
                val ctx = context
                if (ctx == null) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "start", "progress" -> {
                        val title = call.argument<String>("title") ?: "正在下载更新"
                        val percent = call.argument<Number>("percent")?.toInt() ?: -1
                        try {
                            UpdateDownloadService.start(ctx, title, percent)
                        } catch (_: Exception) {
                            // Background-start restrictions must never break
                            // the download itself; Dart keeps downloading.
                        }
                        result.success(null)
                    }
                    "stop" -> {
                        try {
                            UpdateDownloadService.stop(ctx)
                        } catch (_: Exception) {
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    private companion object {
        const val CHANNEL = "swipe_flow/update_download"
    }
}
