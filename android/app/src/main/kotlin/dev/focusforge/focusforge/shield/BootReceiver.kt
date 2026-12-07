package dev.focusforge.focusforge.shield

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import dev.focusforge.focusforge.assistant.PipNudges
import dev.focusforge.focusforge.widgets.FocusLiveActivity

/**
 * Restores app boundaries the user already chose after a reboot or app update,
 * Pip's pending reminders, and any running focus timer alarm/countdown.
 *
 * Both broadcasts come only from the system, and neither enables anything: no
 * rules, a missing grant or the notification's Stop latch all leave it stopped.
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        when (intent?.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                val app = context.applicationContext
                AppBlockingService.syncAfterRestart(app)
                PipNudges.rearm(app)
                FocusLiveActivity.refresh(app)
            }
        }
    }
}
