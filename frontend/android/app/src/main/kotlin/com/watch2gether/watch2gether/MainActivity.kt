package com.watch2gether.watch2gether

import android.app.AppOpsManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Rect
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.media.audiofx.BassBoost
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.audiofx.Virtualizer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Process
import android.provider.Settings
import android.util.Rational
import android.view.KeyEvent
import android.view.Surface
import android.view.WindowManager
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
    private var volumeChannel: MethodChannel? = null
    private var audioFxChannel: MethodChannel? = null
    private var fxEqualizer: Equalizer? = null
    private var fxBassBoost: BassBoost? = null
    private var fxVirtualizer: Virtualizer? = null
    private var fxLoudness: LoudnessEnhancer? = null
    private var volumeTakeoverEnabled: Boolean = true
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

    private fun readNormalizedMusicVolume(): Double {
        return try {
            val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val cur = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
            val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
            if (max > 0) (cur.toDouble() / max.toDouble()).coerceIn(0.0, 1.0) else 0.5
        } catch (_: Exception) {
            0.5
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val inPip = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && isInPictureInPictureMode
        if (volumeTakeoverEnabled && !inPip &&
            (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP || event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            if (event.action == KeyEvent.ACTION_DOWN) {
                try {
                    val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    val dir = if (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP) {
                        AudioManager.ADJUST_RAISE
                    } else {
                        AudioManager.ADJUST_LOWER
                    }
                    // Flags = 0 suppresses the system volume overlay on Android / HyperOS.
                    audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, dir, 0)
                    val normalized = readNormalizedMusicVolume()
                    volumeChannel?.invokeMethod(
                        "onHardwareVolumeKey",
                        mapOf(
                            "volume" to normalized,
                            "delta" to if (dir == AudioManager.ADJUST_RAISE) 1 else -1,
                            "repeatCount" to event.repeatCount
                        )
                    )
                } catch (_: Exception) {
                }
                return true
            } else if (event.action == KeyEvent.ACTION_UP) {
                volumeChannel?.invokeMethod("onHardwareVolumeKeyUp", null)
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    private fun enableHighRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val activeDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            } ?: return
            val currentMode = activeDisplay.mode
            val bestMode = activeDisplay.supportedModes
                .filter {
                    it.physicalWidth == currentMode.physicalWidth &&
                        it.physicalHeight == currentMode.physicalHeight
                }
                .maxByOrNull { it.refreshRate }
                ?: return
            if (bestMode.modeId != currentMode.modeId) {
                val attrs = window.attributes
                attrs.preferredDisplayModeId = bestMode.modeId
                window.attributes = attrs
            }
        } catch (_: Exception) {
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        volumeControlStream = AudioManager.STREAM_MUSIC
        enableHighRefreshRate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                val attrs = window.attributes
                attrs.layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                attrs.rotationAnimation = WindowManager.LayoutParams.ROTATION_ANIMATION_JUMPCUT
                window.attributes = attrs
            } catch (_: Exception) {
            }
        }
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
        releaseAudioEffects()
        if (pipReceiverRegistered) {
            try {
                unregisterReceiver(pipActionReceiver)
            } catch (_: Exception) {
            }
            pipReceiverRegistered = false
        }
        super.onDestroy()
    }

    private fun ensureAudioEffects(sessionId: Int = 0) {
        if (fxEqualizer == null) {
            try {
                fxEqualizer = Equalizer(0, sessionId)
            } catch (_: Throwable) {
            }
        }
        if (fxBassBoost == null) {
            try {
                fxBassBoost = BassBoost(0, sessionId)
            } catch (_: Throwable) {
            }
        }
        if (fxVirtualizer == null) {
            try {
                fxVirtualizer = Virtualizer(0, sessionId)
            } catch (_: Throwable) {
            }
        }
        if (fxLoudness == null) {
            try {
                fxLoudness = LoudnessEnhancer(sessionId)
            } catch (_: Throwable) {
            }
        }
    }

    private fun releaseAudioEffects() {
        try { fxEqualizer?.release() } catch (_: Throwable) {}
        fxEqualizer = null
        try { fxBassBoost?.release() } catch (_: Throwable) {}
        fxBassBoost = null
        try { fxVirtualizer?.release() } catch (_: Throwable) {}
        fxVirtualizer = null
        try { fxLoudness?.release() } catch (_: Throwable) {}
        fxLoudness = null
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
                "getDisplayRotation" -> {
                    val rot = try {
                        val activeDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            display
                        } else {
                            @Suppress("DEPRECATION")
                            windowManager.defaultDisplay
                        }
                        when (activeDisplay?.rotation) {
                            Surface.ROTATION_90 -> 90
                            Surface.ROTATION_180 -> 180
                            Surface.ROTATION_270 -> 270
                            else -> 0
                        }
                    } catch (_: Exception) {
                        0
                    }
                    result.success(rot)
                }
                "setRotationAnimation" -> {
                    val mode = call.argument<String>("mode") ?: "default"
                    runOnUiThread {
                        try {
                            val attrs = window.attributes
                            attrs.rotationAnimation = when (mode) {
                                "jumpcut" -> WindowManager.LayoutParams.ROTATION_ANIMATION_JUMPCUT
                                "seamless" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    WindowManager.LayoutParams.ROTATION_ANIMATION_SEAMLESS
                                } else {
                                    WindowManager.LayoutParams.ROTATION_ANIMATION_JUMPCUT
                                }
                                else -> WindowManager.LayoutParams.ROTATION_ANIMATION_ROTATE
                            }
                            window.attributes = attrs
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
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
                                putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
                                addFlags(
                                    Intent.FLAG_ACTIVITY_NEW_TASK or
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_ACTIVITY_CLEAR_TOP
                                )
                            }
                            try {
                                val resolved = packageManager.queryIntentActivities(
                                    installIntent,
                                    PackageManager.MATCH_DEFAULT_ONLY
                                )
                                for (ri in resolved) {
                                    grantUriPermission(
                                        ri.activityInfo.packageName,
                                        apkUri,
                                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                                    )
                                }
                            } catch (_: Exception) {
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

        volumeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "watch2gether/volume")
        volumeChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getVolume" -> {
                    result.success(readNormalizedMusicVolume())
                }
                "setVolume" -> {
                    try {
                        val vol = (call.argument<Double>("volume") ?: 0.5).coerceIn(0.0, 1.0)
                        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val maxVol = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        if (maxVol > 0) {
                            val target = Math.round((vol * maxVol).toFloat()).coerceIn(0, maxVol)
                            audio.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                        }
                        result.success(readNormalizedMusicVolume())
                    } catch (_: Exception) {
                        result.success(readNormalizedMusicVolume())
                    }
                }
                "setTakeoverEnabled" -> {
                    volumeTakeoverEnabled = call.argument<Boolean>("enabled") ?: true
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        audioFxChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "watch2gether/audio_fx")
        audioFxChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getCapabilities" -> {
                    try {
                        ensureAudioEffects(0)
                        val eq = fxEqualizer
                        if (eq == null) {
                            result.success(mapOf("supported" to false))
                        } else {
                            val numBands = eq.numberOfBands.toInt()
                            val range = eq.bandLevelRange
                            val minMb = range.getOrNull(0)?.toInt() ?: -1500
                            val maxMb = range.getOrNull(1)?.toInt() ?: 1500
                            val freqs = (0 until numBands).map { idx ->
                                (eq.getCenterFreq(idx.toShort()) / 1000).coerceAtLeast(1)
                            }
                            result.success(
                                mapOf(
                                    "supported" to true,
                                    "minLevelMb" to minMb,
                                    "maxLevelMb" to maxMb,
                                    "centerFreqsHz" to freqs
                                )
                            )
                        }
                    } catch (_: Throwable) {
                        result.success(mapOf("supported" to false))
                    }
                }
                "applyEffects" -> {
                    try {
                        ensureAudioEffects(0)
                        val eqEnabled = call.argument<Boolean>("eqEnabled") ?: false
                        val levels = call.argument<List<Int>>("bandLevelsMb") ?: emptyList()
                        val bassStrength = (call.argument<Int>("bassStrength") ?: 0).coerceIn(0, 1000)
                        val virtualizerStrength = (call.argument<Int>("virtualizerStrength") ?: 0).coerceIn(0, 1000)
                        val loudnessGainMb = (call.argument<Int>("loudnessGainMb") ?: 0).coerceIn(0, 1800)

                        fxEqualizer?.let { eq ->
                            val hasNonZeroTone = levels.any { kotlin.math.abs(it) >= 20 }
                            val shouldEnable = eqEnabled || hasNonZeroTone
                            eq.enabled = shouldEnable
                            if (shouldEnable) {
                                val range = eq.bandLevelRange
                                val minMb = range.getOrNull(0)?.toInt() ?: -1500
                                val maxMb = range.getOrNull(1)?.toInt() ?: 1500
                                val count = minOf(eq.numberOfBands.toInt(), levels.size)
                                for (i in 0 until count) {
                                    eq.setBandLevel(i.toShort(), levels[i].coerceIn(minMb, maxMb).toShort())
                                }
                            }
                        }
                        fxBassBoost?.let { bass ->
                            if (bass.strengthSupported) {
                                bass.enabled = bassStrength > 0
                                if (bassStrength > 0) {
                                    bass.setStrength(bassStrength.toShort())
                                }
                            }
                        }
                        fxVirtualizer?.let { virt ->
                            if (virt.strengthSupported) {
                                virt.enabled = virtualizerStrength > 0
                                if (virtualizerStrength > 0) {
                                    virt.setStrength(virtualizerStrength.toShort())
                                }
                            }
                        }
                        fxLoudness?.let { loud ->
                            loud.enabled = loudnessGainMb > 0
                            if (loudnessGainMb > 0) {
                                loud.setTargetGain(loudnessGainMb)
                            }
                        }
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "release" -> {
                    releaseAudioEffects()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (autoPipEnabled &&
            !isFinishing &&
            !isChangingConfigurations &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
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
