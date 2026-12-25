package com.local.sona

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

class MainActivity : AudioServiceActivity() {
    private val mediaStoreChannelName = "com.local.sona/media_store"
    private val homeWidgetChannelName = "com.local.sona/home_widget"
    private val ytExtractorChannelName = "com.local.sona/yt_extractor"
    private val ytRecorderChannelName = "com.local.sona/yt_recorder"
    private val visualizerChannelName = "com.local.sona/visualizer"
    private val visualizerFftChannelName = "com.local.sona/visualizer_fft"
    private var homeWidgetChannel: MethodChannel? = null
    private var ytExtractor: YouTubeWebViewExtractor? = null
    private var poTokenGenerator: PoTokenGenerator? = null
    private var audioVisualizerBridge: AudioVisualizerBridge? = null
    private var pendingWidgetAction: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractWidgetAction(intent)?.let { pendingWidgetAction = it }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = extractWidgetAction(intent) ?: return
        val channel = homeWidgetChannel
        if (channel != null) {
            channel.invokeMethod("onWidgetAction", action)
        } else {
            pendingWidgetAction = action
        }
    }

    private fun extractWidgetAction(intent: Intent?): String? {
        if (intent == null) return null
        val extra = intent.getStringExtra(SonaMusicWidgetProvider.EXTRA_WIDGET_ACTION)
        if (!extra.isNullOrEmpty()) return extra
        val data = intent.data
        if (data?.scheme == "sona" && !data.host.isNullOrEmpty()) {
            return data.host
        }
        return null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaStoreChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveAudioFile" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val displayName = call.argument<String>("displayName")
                        val mimeType = call.argument<String>("mimeType") ?: "audio/mp4"
                        if (sourcePath == null || displayName == null) {
                            result.error("INVALID_ARGS", "Missing sourcePath or displayName", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val savedUri = saveToMediaStore(sourcePath, displayName, mimeType)
                            result.success(savedUri.toString())
                        } catch (e: Exception) {
                            result.error("MEDIA_STORE_ERROR", e.message, null)
                        }
                    }

                    "delete" -> {
                        val uriStr = call.argument<String>("uri")
                        if (uriStr != null) {
                            try {
                                contentResolver.delete(Uri.parse(uriStr), null, null)
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        homeWidgetChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            homeWidgetChannelName
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateWidget" -> {
                        val prefs = getSharedPreferences(
                            SonaMusicWidgetProvider.PREFS_NAME,
                            Context.MODE_PRIVATE
                        )
                        prefs.edit()
                            .putString("title", call.argument<String>("title") ?: "Sona")
                            .putString("artist", call.argument<String>("artist") ?: "Tap to play")
                            .putString("source", call.argument<String>("source") ?: "")
                            .putString("quality", call.argument<String>("quality") ?: "")
                            .putBoolean("isPlaying", call.argument<Boolean>("isPlaying") ?: false)
                            .putString("artworkPath", call.argument<String>("artworkPath") ?: "")
                            .apply()
                        SonaMusicWidgetProvider.requestUpdate(this)
                        result.success(null)
                    }

                    "getInitialAction" -> {
                        val action = pendingWidgetAction
                        pendingWidgetAction = null
                        result.success(action)
                    }

                    else -> result.notImplemented()
                }
            }
        }

        val ytChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            ytExtractorChannelName
        )
        ytExtractor = YouTubeWebViewExtractor(this, ytChannel)
        poTokenGenerator = PoTokenGenerator(this)
        ytChannel.setMethodCallHandler { call, result ->
            val extractor = ytExtractor
            if (extractor == null) {
                result.success(null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "prewarmPoToken" -> {
                    poTokenGenerator?.prewarm()
                    result.success(true)
                }
                "getPoToken" -> {
                    val videoId = call.argument<String>("videoId") ?: ""
                    val includeCookies = call.argument<Boolean>("includeCookies") ?: false
                    val gen = poTokenGenerator
                    if (videoId.isEmpty() || gen == null) {
                        result.success(null)
                    } else {
                        gen.getPoToken(videoId, includeCookies) { bundle ->
                            result.success(bundle)
                        }
                    }
                }
                "invalidatePoToken" -> {
                    poTokenGenerator?.invalidate()
                    result.success(true)
                }
                "ytLoad" -> {
                    val videoId = call.argument<String>("videoId") ?: ""
                    val play = call.argument<Boolean>("play") ?: true
                    val volume = call.argument<Double>("volume") ?: 1.0
                    val rate = call.argument<Double>("rate") ?: 1.0
                    if (videoId.isEmpty()) {
                        result.success(false)
                    } else {
                        extractor.load(videoId, play, volume, rate, result)
                    }
                }
                "ytPlay" -> extractor.play(result)
                "ytPause" -> extractor.pause(result)
                "ytStop" -> extractor.stop(result)
                "ytSeek" -> {
                    val posMs = (call.argument<Number>("positionMs"))?.toLong() ?: 0L
                    extractor.seek(posMs, result)
                }
                "ytSetVolume" -> {
                    val vol = (call.argument<Number>("volume"))?.toDouble() ?: 1.0
                    extractor.setVolume(vol, result)
                }
                "ytSetRate" -> {
                    val rate = (call.argument<Number>("rate"))?.toDouble() ?: 1.0
                    extractor.setRate(rate, result)
                }
                "openSignIn" -> {
                    poTokenGenerator?.invalidate()
                    extractor.openSignIn(result)
                }
                "isSignedIn" -> result.success(extractor.isSignedIn())
                "signOut" -> {
                    poTokenGenerator?.invalidate()
                    extractor.signOut(result)
                }
                else -> result.notImplemented()
            }
        }

        val recChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            ytRecorderChannelName
        )
        recChannel.setMethodCallHandler { call, result ->
            val extractor = ytExtractor
            if (extractor == null) {
                result.success(false)
                return@setMethodCallHandler
            }
            when (call.method) {
                "start" -> {
                    val recId = call.argument<String>("recId") ?: ""
                    val videoId = call.argument<String>("videoId") ?: ""
                    val outputPath = call.argument<String>("outputPath") ?: ""
                    if (recId.isEmpty() || videoId.isEmpty() || outputPath.isEmpty()) {
                        result.error("INVALID_ARGS", "Missing recorder arguments", null)
                    } else {
                        // Runs inside iframe#sona-recorder inside the SAME WebView
                        // as iframe#sona-player -> zero AudioFocus conflict and
                        // completely independent seek/pause/skip!
                        extractor.startRecording(recId, videoId, outputPath, recChannel, result)
                    }
                }
                "pause" -> extractor.pauseRecording(call.argument<String>("recId") ?: "", result)
                "resume" -> extractor.resumeRecording(call.argument<String>("recId") ?: "", result)
                "cancel" -> extractor.cancelRecording(call.argument<String>("recId") ?: "", result)
                else -> result.notImplemented()
            }
        }

        val vizBridge = AudioVisualizerBridge(this)
        audioVisualizerBridge = vizBridge
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, visualizerFftChannelName)
            .setStreamHandler(vizBridge)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, visualizerChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(vizBridge.hasPermission())
                    "requestPermission" -> vizBridge.requestPermission(result)
                    "setEnabled" -> {
                        val enable = call.argument<Boolean>("enabled") ?: false
                        result.success(vizBridge.setEnabled(enable))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (audioVisualizerBridge?.onRequestPermissionsResult(requestCode, grantResults) == true) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onDestroy() {
        audioVisualizerBridge?.dispose()
        audioVisualizerBridge = null
        poTokenGenerator?.dispose()
        poTokenGenerator = null
        ytExtractor?.dispose()
        ytExtractor = null
        super.onDestroy()
    }

    private fun saveToMediaStore(sourcePath: String, displayName: String, mimeType: String): Uri {
        val safeMime = if (mimeType == "audio/webm") "audio/x-matroska" else mimeType
        val safeName = if (mimeType == "audio/webm" && displayName.endsWith(".webm", ignoreCase = true)) {
            displayName.substring(0, displayName.length - 5) + ".mka"
        } else {
            displayName
        }

        fun insertAudio(name: String, mime: String): Uri? {
            val values = ContentValues().apply {
                put(MediaStore.Audio.Media.DISPLAY_NAME, name)
                put(MediaStore.Audio.Media.MIME_TYPE, mime)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(
                        MediaStore.Audio.Media.RELATIVE_PATH,
                        "${Environment.DIRECTORY_MUSIC}/Sona"
                    )
                    put(MediaStore.Audio.Media.IS_PENDING, 1)
                }
            }
            return contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
        }

        val uri = try {
            insertAudio(safeName, safeMime)
        } catch (e: IllegalArgumentException) {
            val fallbackName = safeName.substringBeforeLast('.') + ".opus"
            insertAudio(fallbackName, "audio/ogg")
        } ?: throw IllegalStateException("Failed to create MediaStore entry")

        FileInputStream(File(sourcePath)).use { input ->
            contentResolver.openOutputStream(uri)?.use { output ->
                input.copyTo(output)
            } ?: throw IllegalStateException("Failed to open MediaStore output stream")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val done = ContentValues().apply {
                put(MediaStore.Audio.Media.IS_PENDING, 0)
            }
            contentResolver.update(uri, done, null, null)
        }
        return uri
    }
}
