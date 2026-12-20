package dev.focusforge.focusforge

import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import dev.focusforge.focusforge.assistant.PipNudges
import dev.focusforge.focusforge.shield.AppBlockingService
import dev.focusforge.focusforge.shield.FocusAccessibilityService
import dev.focusforge.focusforge.shield.ShieldBridge
import dev.focusforge.focusforge.shield.ShieldEvents
import dev.focusforge.focusforge.widgets.FocusLiveActivity
import dev.focusforge.focusforge.widgets.FocusWidget
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The app's single activity.
 *
 * Beyond hosting Flutter it registers the shield bridge, and it forwards the
 * intent the accessibility service sends when the user chooses to open a
 * blocked app anyway — that intent is what turns a block screen into a
 * conversation about the rule rather than a dead end.
 */
class MainActivity : FlutterFragmentActivity() {
    private var bridge: ShieldBridge? = null
    private var export: DataExport? = null
    private var pipChannel: MethodChannel? = null
    private var privacyChannel: MethodChannel? = null
    private var exportChannel: MethodChannel? = null
    private var widgetsChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)

        // Draw into the waterfall edges on Android 11+; enableEdgeToEdge() sets
        // SHORT_EDGES/DEFAULT on older levels and edge-to-edge system bar styles.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window?.attributes = window?.attributes?.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        bridge = ShieldBridge(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
        ).also { it.attach() }

        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.focusforge/pip").also { ch ->
            ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "shareApp" -> {
                    val share = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, "https://play.google.com/store/apps/details?id=$packageName")
                    }
                    try {
                        startActivity(Intent.createChooser(share, null))
                        result.success(null)
                    } catch (_: android.content.ActivityNotFoundException) {
                        result.error("unavailable", "No share sheet available", null)
                    }
                }
                "schedule" -> {
                    val items = call.argument<List<Map<String, Any?>>>("items")
                    val sound = call.argument<Boolean>("sound") ?: true
                    val reminders = items.orEmpty().mapNotNull { item ->
                        val id = (item["id"] as? Number)?.toInt()
                        val at = (item["at"] as? Number)?.toLong()
                        val title = item["title"] as? String
                        val body = item["body"] as? String
                        val stale = (item["stale"] as? Number)?.toLong() ?: 3 * 60 * 60 * 1000L
                        if (id == null || at == null || title.isNullOrBlank() || body.isNullOrBlank()) {
                            null
                        } else {
                            PipNudges.Reminder(id, at, title, body, stale)
                        }
                    }
                    PipNudges.schedule(applicationContext, reminders, soundEnabled = sound)
                    result.success(null)
                }
                "clear" -> {
                    PipNudges.clear(applicationContext)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
            }
        }

        val saver = DataExport(this).also { export = it }
        privacyChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.focusforge/privacy").also { ch ->
            ch.setMethodCallHandler { call, result ->
            val stores = listOf("focusforge_shield", "pip_nudges", "focusforge_live_activity")
            when (call.method) {
                "export" -> result.success(stores.associateWith { name ->
                    getSharedPreferences(name, MODE_PRIVATE).all
                })
                "erase" -> {
                    PipNudges.clear(applicationContext)
                    stopService(Intent(this, AppBlockingService::class.java))
                    ShieldEvents.clear()
                    Thread {
                        val outcome = runCatching {
                            for (name in stores) check(getSharedPreferences(name, MODE_PRIVATE).edit().clear().commit())
                            for (file in cacheDir.listFiles().orEmpty()) check(file.deleteRecursively())
                        }
                        runOnUiThread {
                            if (outcome.isSuccess) result.success(null)
                            else result.error("cleanup-failed", "Local cleanup could not finish. Please retry.", null)
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
            }
        }
        exportChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DataExport.CHANNEL).also { ch ->
            ch.setMethodCallHandler { call, result ->
                val name = call.argument<String>("name")
                val json = call.argument<String>("json")
                if (call.method == "save" && name != null && json != null) {
                    saver.save(name, json, result)
                } else {
                    result.notImplemented()
                }
            }
        }

        widgetsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "focusforge/widgets").also { ch ->
            ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "refresh" -> {
                    FocusWidget.refresh(applicationContext)
                    FocusLiveActivity.refresh(applicationContext)
                    result.success(null)
                }
                "takeFocusLaunch" -> {
                    val open = intent?.getBooleanExtra("open_focus", false) ?: false
                    intent?.removeExtra("open_focus")
                    result.success(open)
                }
                "takeDashboardLaunch" -> {
                    val open = intent?.getBooleanExtra("open_dashboard", false) ?: false
                    intent?.removeExtra("open_dashboard")
                    result.success(open)
                }
                "takeStrictLaunch" -> {
                    val open = intent?.getBooleanExtra(AppBlockingService.EXTRA_OPEN_STRICT_MODE, false) ?: false
                    intent?.removeExtra(AppBlockingService.EXTRA_OPEN_STRICT_MODE)
                    result.success(open)
                }
                else -> result.notImplemented()
            }
            }
        }

        // The intent that started us may already carry a blocked package, so
        // record it before the first frame asks for it.
        ShieldBridge.recordLaunch(intent)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        tearDownBridgeAndChannels()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // `singleTop` means a second interception reuses this instance, so the
        // new intent has to be adopted rather than ignored.
        setIntent(intent)
        ShieldBridge.recordLaunch(intent)
    }

    override fun onResume() {
        super.onResume()
        FocusAccessibilityService.instance?.dismissForOwnApp()
        AppBlockingService.activityVisible = true
        AppBlockingService.sync(applicationContext)
        // Includes returning from notification permission/settings changes.
        FocusLiveActivity.clearCompletion(applicationContext)
        FocusWidget.refresh(applicationContext)
        FocusLiveActivity.refresh(applicationContext)
    }

    override fun onPause() {
        AppBlockingService.activityVisible = false
        super.onPause()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        FocusWidget.refresh(applicationContext)
    }

    @Deprecated("Flutter's embedding still delivers picker results here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (export?.onActivityResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun tearDownBridgeAndChannels() {
        runCatching { pipChannel?.setMethodCallHandler(null) }
        pipChannel = null
        runCatching { privacyChannel?.setMethodCallHandler(null) }
        privacyChannel = null
        runCatching { exportChannel?.setMethodCallHandler(null) }
        exportChannel = null
        runCatching { widgetsChannel?.setMethodCallHandler(null) }
        widgetsChannel = null
        runCatching { bridge?.detach() }
        bridge = null
        runCatching { export?.dispose() }
        export = null
    }

    override fun onDestroy() {
        tearDownBridgeAndChannels()
        super.onDestroy()
    }
}
