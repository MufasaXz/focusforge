package dev.focusforge.focusforge.widgets

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Keeps a running focus or break timer alive in the foreground with the user's
 * ongoing countdown notification, without requesting battery-optimization
 * exemptions. Stops itself as soon as the timer pauses, finishes, or is
 * dismissed.
 */
class FocusTimerService : Service() {
    companion object {
        @Volatile
        var running = false
            private set

        fun start(context: Context): Boolean = try {
            val intent = Intent(context, FocusTimerService::class.java)
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
            else context.startService(intent)
            true
        } catch (_: RuntimeException) {
            false
        }

        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, FocusTimerService::class.java))
            } catch (_: RuntimeException) {
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = FocusLiveActivity.buildOngoingNotification(this)
        if (notification == null) {
            running = false
            if (Build.VERSION.SDK_INT >= 24) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(
                    FocusLiveActivity.NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                )
            } else {
                startForeground(FocusLiveActivity.NOTIFICATION_ID, notification)
            }
            running = true
            return START_STICKY
        } catch (_: RuntimeException) {
            running = false
            stopSelf()
            return START_NOT_STICKY
        }
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }
}
