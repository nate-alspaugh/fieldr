package com.fieldnote.field_note_capture

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.IBinder

class RecordingService : Service() {
    companion object {
        private const val CHANNEL_ID = "recording"
        private const val NOTIFICATION_ID = 7
        private const val ACTION_SHOW = "show"
        private const val ACTION_STOP_TAPPED = "stop_tapped"
        private const val EXTRA_PAUSED = "paused"
        private const val EXTRA_ELAPSED_MS = "elapsed_ms"

        var onStopTapped: (() -> Unit)? = null
        private var running: RecordingService? = null

        fun show(context: Context, paused: Boolean, elapsedMs: Long) {
            running?.let {
                it.getSystemService(NotificationManager::class.java)
                    .notify(NOTIFICATION_ID, it.notification(paused, elapsedMs))
                return
            }
            val intent = Intent(context, RecordingService::class.java)
                .setAction(ACTION_SHOW)
                .putExtra(EXTRA_PAUSED, paused)
                .putExtra(EXTRA_ELAPSED_MS, elapsedMs)
            context.startForegroundService(intent)
        }

        fun hide(context: Context) {
            context.stopService(Intent(context, RecordingService::class.java))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP_TAPPED) {
            onStopTapped?.invoke()
            return START_NOT_STICKY
        }
        val paused = intent?.getBooleanExtra(EXTRA_PAUSED, false) ?: false
        val elapsedMs = intent?.getLongExtra(EXTRA_ELAPSED_MS, 0L) ?: 0L
        startForeground(
            NOTIFICATION_ID,
            notification(paused, elapsedMs),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
        )
        running = this
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    private fun notification(paused: Boolean, elapsedMs: Long): Notification {
        ensureChannel()
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java)
                .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = PendingIntent.getService(
            this,
            1,
            Intent(this, RecordingService::class.java).setAction(ACTION_STOP_TAPPED),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_recording)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_STOPWATCH)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(
                Notification.Action.Builder(
                    Icon.createWithResource(this, R.drawable.ic_stat_stop),
                    "Stop",
                    stop,
                ).build()
            )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return if (paused) {
            builder
                .setContentTitle("Paused for a call")
                .setContentText("Picks up the same note when the call ends")
                .setShowWhen(false)
                .setUsesChronometer(false)
                .build()
        } else {
            builder
                .setContentTitle("Recording")
                .setContentText("Tap Stop when the visit is done")
                .setWhen(System.currentTimeMillis() - elapsedMs)
                .setShowWhen(true)
                .setUsesChronometer(true)
                .build()
        }
    }

    private fun ensureChannel() {
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Recording",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "Timer and Stop while a note is recording"
            setSound(null, null)
            enableVibration(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }
}
