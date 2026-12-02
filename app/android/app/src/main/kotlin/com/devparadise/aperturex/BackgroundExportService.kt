package com.devparadise.aperturex

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Foreground service that keeps the ApertureX process alive while the
 * background export queue drains.
 *
 * A queued export can take minutes for a 100 MP photo. Without a foreground
 * service Android may suspend or kill the process while the app is
 * backgrounded, losing the export mid-flight. The service:
 *
 * - runs in the foreground with a determinate progress notification,
 * - holds a partial wake lock so the CPU keeps working with the screen off,
 * - is driven from Dart over the `aperturex/background_export` method channel
 *   (`start` / `update` / `stop`).
 */
class BackgroundExportService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_LOCK_TAG)
            .apply { setReferenceCounted(false) }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopSelf()
                return START_NOT_STICKY
            }
        }

        val title = intent?.getStringExtra(EXTRA_TITLE) ?: DEFAULT_TITLE
        val progress = intent?.getIntExtra(EXTRA_PROGRESS, -1) ?: -1
        startForeground(NOTIFICATION_ID, buildNotification(title, progress))

        try {
            wakeLock?.acquire(MAX_WAKE_LOCK_MS)
        } catch (t: Throwable) {
            NativeLog.record("background export wake lock acquire failed", t)
        }

        // The queue is persisted to disk, so a redelivered intent after a
        // process kill is safe: Dart restores the queue on the next launch.
        return START_REDELIVER_INTENT
    }

    override fun onDestroy() {
        val lock = wakeLock
        if (lock != null && lock.isHeld) {
            try {
                lock.release()
            } catch (t: Throwable) {
                NativeLog.record("background export wake lock release failed", t)
            }
        }
        wakeLock = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Background exports",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Progress of photos ApertureX is exporting in the background"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(title: String, progress: Int): Notification {
        val builder = Notification.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setSmallIcon(android.R.drawable.stat_sys_upload)
            .setOngoing(true)
            .setOnlyAlertOnce(true)

        if (progress in 0..100) {
            builder.setProgress(100, progress, false)
            builder.setContentText("$progress%")
        } else {
            builder.setProgress(0, 0, true)
        }
        return builder.build()
    }

    companion object {
        const val CHANNEL_ID = "aperturex.background_export"
        const val NOTIFICATION_ID = 0x4158
        const val ACTION_STOP = "com.devparadise.aperturex.STOP_BACKGROUND_EXPORT"
        const val EXTRA_TITLE = "title"
        const val EXTRA_PROGRESS = "progress"
        const val DEFAULT_TITLE = "Exporting photos"

        private const val WAKE_LOCK_TAG = "aperturex:background-export"
        private const val MAX_WAKE_LOCK_MS = 30 * 60 * 1000L
    }
}
