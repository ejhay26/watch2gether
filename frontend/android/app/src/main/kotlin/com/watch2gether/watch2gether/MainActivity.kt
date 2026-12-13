package com.watch2gether.watch2gether

import android.app.AppOpsManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.graphics.Rect
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Process
import android.provider.Settings
import android.util.Rational
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val ACTION_PIP_PLAY_PAUSE = "com.watch2gether.watch2gether.ACTION_PIP_PLAY_PAUSE"

        init {
            try {
                System.loadLibrary("go_backend")
            } catch (e: UnsatisfiedLinkError) {
                // Fallback gracefully if libgo_backend.so is not bundled
            }
        }
    }

    private var pipChannel: MethodChannel? = null
    private var autoPipEnabled: Boolean = false
    private var isPlayingState: Boolean = true
    private var sourceRectHint: Rect? = null
    private var pipReceiverRegistered: Boolean = false

    private val pipActionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == ACTION_PIP_PLAY_PAUSE) {
                pipChannel?.invokeMethod("onPipPlayPause", null)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                splashScreen.setOnExitAnimationListener { splashView ->
                    splashView.remove()
                }
            } catch (_: Exception) {
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val filter = IntentFilter(ACTION_PIP_PLAY_PAUSE)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(pipActionReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                registerReceiver(pipActionReceiver, filter)
            }
            pipReceiverRegistered = true
        }
    }

    override fun onDestroy() {
        if (pipReceiverRegistered) {
            try {
                unregisterReceiver(pipActionReceiver)
            } catch (_: Exception) {
            }
            pipReceiverRegistered = false
        }
        super.onDestroy()
    }

    private fun hasPipPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val appOps = getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_PICTURE_IN_PICTURE,
                Process.myUid(),
                packageName
            )
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(
                AppOpsManager.OPSTR_PICTURE_IN_PICTURE,
                Process.myUid(),
                packageName
            )
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    private fun buildPipParams(enableAutoEnter: Boolean): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val iconRes = if (isPlayingState) {
            android.R.drawable.ic_media_pause
        } else {
            android.R.drawable.ic_media_play
        }
        val label = if (isPlayingState) "Pause" else "Play"
        val toggleIntent = Intent(ACTION_PIP_PLAY_PAUSE).setPackage(packageName)
        val pendingIntent = PendingIntent.getBroadcast(
            this,
            1001,
            toggleIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val playPauseAction = RemoteAction(
            Icon.createWithResource(this, iconRes),
            label,
            label,
            pendingIntent
        )

        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(16, 9))
            .setActions(listOf(playPauseAction))

        sourceRectHint?.let { rect ->
            if (rect.width() > 0 && rect.height() > 0) {
                builder.setSourceRectHint(rect)
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(enableAutoEnter && hasPipPermission())
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun syncPlatformPipParams() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val params = buildPipParams(autoPipEnabled) ?: return
                setPictureInPictureParams(params)
            } catch (_: Exception) {
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "watch2gether/pip")
        pipChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "checkPipPermission" -> {
                    result.success(hasPipPermission())
                }
                "openPipSettings" -> {
                    try {
                        val intent = Intent(
                            "android.settings.PICTURE_IN_PICTURE_SETTINGS",
                            Uri.parse("package:$packageName")
                        )
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        val fallback = Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:$packageName")
                        )
                        fallback.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(fallback)
                        result.success(true)
                    }
                }
                "setAutoPipEnabled" -> {
                    autoPipEnabled = call.argument<Boolean>("enabled") ?: false
                    syncPlatformPipParams()
                    result.success(true)
                }
                "setPlaybackState" -> {
                    isPlayingState = call.argument<Boolean>("isPlaying") ?: false
                    syncPlatformPipParams()
                    result.success(true)
                }
                "setPipSourceRect" -> {
                    val left = call.argument<Int>("left")
                    val top = call.argument<Int>("top")
                    val right = call.argument<Int>("right")
                    val bottom = call.argument<Int>("bottom")
                    sourceRectHint = if (
                        left != null && top != null && right != null && bottom != null &&
                        right > left && bottom > top
                    ) {
                        Rect(left, top, right, bottom)
                    } else {
                        null
                    }
                    syncPlatformPipParams()
                    result.success(true)
                }
                "enterPip" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val params = buildPipParams(autoPipEnabled)
                        if (params != null) {
                            val entered = enterPictureInPictureMode(params)
                            result.success(entered)
                        } else {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "watch2gether/updater")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDownloadDir" -> {
                        val dir = File(cacheDir, "updates").apply { mkdirs() }
                        result.success(dir.absolutePath)
                    }
                    "getOfflineDownloadsDir" -> {
                        val base = getExternalFilesDir(Environment.DIRECTORY_MOVIES) ?: filesDir
                        val dir = File(base, "TomoDownloads").apply { mkdirs() }
                        result.success(dir.absolutePath)
                    }
                    "canRequestPackageInstalls" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            result.success(packageManager.canRequestPackageInstalls())
                        } else {
                            result.success(true)
                        }
                    }
                    "openUnknownSourcesSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                )
                                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message, null)
                        }
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_PATH", "APK path is empty", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val apkFile = File(path)
                            if (!apkFile.exists()) {
                                result.error("FILE_NOT_FOUND", "APK file not found at $path", null)
                                return@setMethodCallHandler
                            }
                            val apkUri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                apkFile
                            )
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(apkUri, "application/vnd.android.package-archive")
                                clipData = android.content.ClipData.newRawUri("", apkUri)
                                addFlags(
                                    Intent.FLAG_ACTIVITY_NEW_TASK or
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_ACTIVITY_CLEAR_TOP
                                )
                            }
                            startActivity(installIntent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (autoPipEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            if (hasPipPermission()) {
                val params = buildPipParams(true)
                if (params != null) {
                    try {
                        enterPictureInPictureMode(params)
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("onPipModeChanged", isInPictureInPictureMode)
    }
}
