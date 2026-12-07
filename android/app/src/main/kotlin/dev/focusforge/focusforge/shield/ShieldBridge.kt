package dev.focusforge.focusforge.shield

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.net.Uri
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The Dart side of the shield.
 *
 * Deliberately thin. Everything that has to keep working when the Flutter
 * engine is not running lives in [AppBlockingService] (whole apps) and
 * [FocusAccessibilityService] (YouTube surfaces); this class only carries config
 * down and events up. A method that needed a service to be alive would be a
 * method that stops working the moment the user swipes the app away — which is
 * precisely when blocking matters most.
 */
class ShieldBridge(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "dev.focusforge/shield"
        const val EVENT_CHANNEL = "dev.focusforge/shield_events"

        /**
         * Set by [MainActivity] when the service launched it from a block
         * screen, so the app can open on the rule the user just hit. Static
         * because the intent arrives before any engine exists to hand it to.
         */
        @Volatile
        private var launchExtras: Map<String, Any>? = null

        /**
         * Tokens minted for block screens and not yet spent.
         *
         * Small and self-trimming: a block screen that never reached
         * [MainActivity] leaves a token behind, and the oldest are dropped
         * rather than kept forever. Both block screens live in this process,
         * so the mint and the spend never have to cross a boundary.
         */
        private val launchTokens = java.util.Collections.synchronizedList(ArrayList<String>())

        /** A single-use token for the intent a block screen is about to send. */
        fun mintLaunchToken(): String =
            java.util.UUID.randomUUID().toString().also { token ->
                synchronized(launchTokens) {
                    while (launchTokens.size >= 8) launchTokens.removeAt(0)
                    launchTokens.add(token)
                }
            }

        /** True once, for a token this process minted. */
        private fun spendLaunchToken(token: String?): Boolean =
            token != null && synchronized(launchTokens) { launchTokens.remove(token) }

        fun recordLaunch(intent: Intent?) {
            val packageName = intent
                ?.getStringExtra(FocusAccessibilityService.EXTRA_BLOCKED_PACKAGE)
            // An ordinary launch clears the pending one rather than leaving it
            // to be delivered later: these extras describe the intent that
            // started *this* launch, and replaying an older one would open the
            // app on a block the user has long since dealt with.
            //
            // An unsigned launch clears it too. This activity is exported, so
            // the extras are only worth reading when they carry a token this
            // process minted for a block screen it actually drew.
            launchExtras = if (packageName == null ||
                !spendLaunchToken(
                    intent.getStringExtra(FocusAccessibilityService.EXTRA_LAUNCH_TOKEN),
                )
            ) {
                null
            } else {
                mapOf(
                    "package" to packageName,
                    "label" to (
                        intent.getStringExtra(FocusAccessibilityService.EXTRA_BLOCKED_LABEL)
                            ?: packageName
                        ),
                    "graceSeconds" to intent.getIntExtra(
                        FocusAccessibilityService.EXTRA_GRACE_SECONDS,
                        ShieldRules.DEFAULT_GRACE_SECONDS,
                    ).coerceIn(5, 600),
                )
            }
        }

        /** Reads and clears the pending launch, so it is delivered once. */
        private fun takeLaunch(): Map<String, Any>? {
            val extras = launchExtras
            launchExtras = null
            return extras
        }
    }

    private val channel = MethodChannel(messenger, METHOD_CHANNEL)
    private val events = EventChannel(messenger, EVENT_CHANNEL)
    private val main = Handler(Looper.getMainLooper())

    fun attach() {
        channel.setMethodCallHandler(this)
        events.setStreamHandler(this)
    }

    fun detach() {
        main.removeCallbacksAndMessages(null)
        runCatching { channel.setMethodCallHandler(null) }
        runCatching { events.setStreamHandler(null) }
        ShieldEvents.detach()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isServiceEnabled" -> result.success(
                FocusAccessibilityService.isEnabled(context),
            )

            "hasOverlayPermission" -> result.success(AppBlockingService.overlayAllowed(context))
            "isAppBlockingRunning" -> result.success(AppBlockingService.instance != null)
            "isAppBlockingPaused" -> result.success(AppBlockingService.isPaused(context))
            "resumeAppBlocking" -> result.success(AppBlockingService.resumeFromUser(context))
            "pauseAppBlocking" -> {
                AppBlockingService.pauseFromUser(context)
                result.success(true)
            }
            "openOverlaySettings" -> {
                try {
                    context.startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.parse("package:" + context.packageName)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    result.success(true)
                } catch (_: Exception) { result.success(false) }
            }

            "openAccessibilitySettings" -> {
                // Android has no runtime dialog for accessibility access — the
                // only way in is this settings page, so the app sends the user
                // there rather than pretending to ask.
                try {
                    context.startActivity(
                        Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            }

            "applyConfig" -> {
                val raw = call.argument<String>("config")
                val rules = ShieldRules.parse(raw)
                // Disk first, then the live service. If the process dies between
                // the two, the next service start reads the new rules anyway.
                ShieldStore.save(context, rules)
                FocusAccessibilityService.instance?.refresh()
                AppBlockingService.sync(context)
                result.success(true)
            }

            "grantTemporaryAccess" -> {
                val packageName = call.argument<String>("package")
                val seconds = call.argument<Int>("seconds")
                    ?: ShieldRules.DEFAULT_GRACE_SECONDS
                if (packageName.isNullOrBlank()) {
                    result.success(false)
                } else {
                    FocusAccessibilityService.instance?.grantGrace(packageName, seconds)
                    AppBlockingService.instance?.grantGrace(packageName, seconds)
                    result.success(true)
                }
            }

            "openApp" -> {
                // The other half of "open it anyway": once the pause is over,
                // the app the user asked for is the app they get. Reached
                // through the launcher intent rather than a raw package name,
                // so an app with no launcher activity is a no rather than a
                // crash.
                val target = call.argument<String>("package")
                val launch = if (target.isNullOrBlank()) {
                    null
                } else {
                    context.packageManager.getLaunchIntentForPackage(target)
                }
                if (launch == null) {
                    result.success(false)
                } else {
                    launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    result.success(
                        try {
                            context.startActivity(launch)
                            true
                        } catch (_: Exception) {
                            false
                        },
                    )
                }
            }

            "protectedPackages" -> result.success(
                FocusAccessibilityService.protectedPackages(context).toList(),
            )

            // The apps the user can actually open, which are the only apps a
            // block can ever fire on. Asked of the package manager with the
            // same launcher intent the manifest declares visibility for, so
            // the picker's list and the engine's reach are the same question.
            //
            // The screen used to narrow its list by `isSystemApp` instead.
            // That was right while the app held QUERY_ALL_PACKAGES and saw
            // every service and vendor stub on the device, and wrong the
            // moment it stopped: a preinstalled browser or video app is a
            // system app, and hiding those hid most of what a student wants
            // to close.
            "launchablePackages" -> result.success(
                try {
                    @Suppress("DEPRECATION")
                    context.packageManager.queryIntentActivities(
                        Intent(Intent.ACTION_MAIN)
                            .addCategory(Intent.CATEGORY_LAUNCHER),
                        0,
                    ).mapNotNull { it.activityInfo?.packageName }.distinct()
                } catch (_: Exception) {
                    // An empty answer means "could not tell", and the screen
                    // falls back to its old filter rather than showing nothing.
                    emptyList()
                },
            )

            "blockedApp" -> result.success(takeLaunch())

            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        // `attach` drains anything the service reported while no engine was
        // listening, then switches to live delivery.
        ShieldEvents.attach { event ->
            main.post { runCatching { sink.success(event) } }
        }
    }

    override fun onCancel(arguments: Any?) {
        ShieldEvents.detach()
    }
}
