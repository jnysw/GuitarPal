package com.guitarpal.guitar_pal

import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Bundle
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingSharedText: String? = null
    private var pendingReminderPlanId: String? = null
    private var shareChannel: MethodChannel? = null
    private var reminderNavigationChannel: MethodChannel? = null
    private var playbackDisplayChannel: MethodChannel? = null
    private var localVideoImportPlugin: LocalVideoImportPlugin? = null
    private var practiceReminderPlugin: PracticeReminderPlugin? = null
    private var appSettingsPlugin: AppSettingsPlugin? = null
    private var practiceAudioRecordingPlugin: PracticeAudioRecordingPlugin? = null
    private var algorithmAudioImportPlugin: AlgorithmAudioImportPlugin? = null
    private var algorithmStemPlugin: AlgorithmStemPlugin? = null
    private var performanceExportPlugin: PerformanceExportPlugin? = null
    private var algorithmMixPlugin: AlgorithmMixPlugin? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        pendingSharedText = extractSharedText(intent)
        pendingReminderPlanId = takeReminderPlanId(intent)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            LOCAL_VIDEO_PLAYER_VIEW_TYPE,
            LocalVideoPlayerFactory(flutterEngine.dartExecutor.binaryMessenger),
        )
        playbackDisplayChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PLAYBACK_DISPLAY_CHANNEL,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "setFullscreen") {
                    setPlaybackFullscreen(call.arguments == true)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        }
        shareChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SHARE_CHANNEL,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialSharedText" -> {
                        result.success(pendingSharedText)
                        pendingSharedText = null
                    }

                    "shareText" -> {
                        val arguments = call.arguments as? Map<*, *>
                        val subject = (arguments?.get("subject") as? String)?.trim().orEmpty()
                        val text = (arguments?.get("text") as? String)?.trim().orEmpty()
                        if (text.isEmpty()) {
                            result.error("invalid_share_text", "分享内容不能为空", null)
                            return@setMethodCallHandler
                        }

                        val sendIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            if (subject.isNotEmpty()) {
                                putExtra(Intent.EXTRA_SUBJECT, subject)
                            }
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        try {
                            startActivity(Intent.createChooser(sendIntent, "导出练习笔记"))
                            result.success(true)
                        } catch (_: ActivityNotFoundException) {
                            result.success(false)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
        }
        reminderNavigationChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            REMINDER_NAVIGATION_CHANNEL,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "takePendingPlanId") {
                    result.success(pendingReminderPlanId)
                    pendingReminderPlanId = null
                } else {
                    result.notImplemented()
                }
            }
        }
        localVideoImportPlugin = LocalVideoImportPlugin(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        practiceReminderPlugin = PracticeReminderPlugin(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        appSettingsPlugin = AppSettingsPlugin(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        practiceAudioRecordingPlugin = PracticeAudioRecordingPlugin(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        algorithmAudioImportPlugin = AlgorithmAudioImportPlugin(this, flutterEngine.dartExecutor.binaryMessenger)
        algorithmStemPlugin = AlgorithmStemPlugin(this, flutterEngine.dartExecutor.binaryMessenger)
        algorithmMixPlugin = AlgorithmMixPlugin(this, flutterEngine.dartExecutor.binaryMessenger)
        performanceExportPlugin = PerformanceExportPlugin(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        takeReminderPlanId(intent)?.let { planId ->
            pendingReminderPlanId = planId
            reminderNavigationChannel?.invokeMethod("reminderOpened", null)
        }
        val sharedText = extractSharedText(intent) ?: return
        val channel = shareChannel
        if (channel == null) {
            pendingSharedText = sharedText
        } else {
            channel.invokeMethod("sharedText", sharedText)
        }
    }

    @Deprecated("Deprecated in Android")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (performanceExportPlugin?.onActivityResult(requestCode, resultCode, data) == true) return
        if (algorithmAudioImportPlugin?.onActivityResult(requestCode, resultCode, data) == true) return
        if (localVideoImportPlugin?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (
            practiceReminderPlugin?.onRequestPermissionsResult(
                requestCode,
                permissions,
                grantResults,
            ) == true
        ) {
            return
        }
        if (
            practiceAudioRecordingPlugin?.onRequestPermissionsResult(
                requestCode,
                permissions,
                grantResults,
            ) == true
        ) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onStop() {
        performanceExportPlugin?.onHostStop()
        algorithmMixPlugin?.onHostStop()
        algorithmStemPlugin?.stop()
        practiceAudioRecordingPlugin?.onHostStop()
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        playbackDisplayChannel?.setMethodCallHandler(null)
        playbackDisplayChannel = null
        shareChannel?.setMethodCallHandler(null)
        shareChannel = null
        reminderNavigationChannel?.setMethodCallHandler(null)
        reminderNavigationChannel = null
        localVideoImportPlugin?.dispose()
        localVideoImportPlugin = null
        practiceReminderPlugin?.dispose()
        practiceReminderPlugin = null
        appSettingsPlugin?.dispose()
        appSettingsPlugin = null
        practiceAudioRecordingPlugin?.dispose()
        practiceAudioRecordingPlugin = null
        algorithmAudioImportPlugin?.dispose()
        algorithmAudioImportPlugin = null
        algorithmStemPlugin?.dispose()
        algorithmStemPlugin = null
        performanceExportPlugin?.dispose()
        performanceExportPlugin = null
        algorithmMixPlugin?.dispose()
        algorithmMixPlugin = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun setPlaybackFullscreen(fullscreen: Boolean) {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val bars = WindowInsetsCompat.Type.statusBars() or WindowInsetsCompat.Type.navigationBars()
        if (fullscreen) {
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(bars)
        } else {
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
            controller.show(bars)
        }
    }

    private fun extractSharedText(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_SEND || intent.type != "text/plain") {
            return null
        }
        return intent.getCharSequenceExtra(Intent.EXTRA_TEXT)
            ?.toString()
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
    }

    private fun takeReminderPlanId(intent: Intent?): String? {
        val planId = intent?.getStringExtra("practicePlanId") ?: return null
        intent.removeExtra("practicePlanId")
        return planId.takeIf { it.isNotBlank() }
    }

    companion object {
        private const val PLAYBACK_DISPLAY_CHANNEL = "com.guitarpal/playback_display"
        private const val SHARE_CHANNEL = "com.guitarpal/share"
        private const val REMINDER_NAVIGATION_CHANNEL = "com.guitarpal/practice_reminder_navigation"
        private const val LOCAL_VIDEO_PLAYER_VIEW_TYPE = "com.guitarpal/local_video_player"
    }
}
