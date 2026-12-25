package com.local.sona

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.media.audiofx.Visualizer
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.pow

/**
 * Opt-in real-time Android FFT visualizer bridge.
 * Only requests `RECORD_AUDIO` and attaches `android.media.audiofx.Visualizer`
 * when the user enables Real-time Audio FFT in Settings.
 */
class AudioVisualizerBridge(private val activity: Activity) : EventChannel.StreamHandler {
    companion object {
        private const val TAG = "SonaVisualizer"
        const val PERMISSION_REQUEST_CODE = 44091
        private const val BAND_COUNT = 32
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var visualizer: Visualizer? = null
    private var eventSink: EventChannel.EventSink? = null
    private var pendingPermResult: MethodChannel.Result? = null
    private var enabled = false

    fun hasPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
    }

    fun requestPermission(result: MethodChannel.Result) {
        if (hasPermission()) {
            result.success(true)
            return
        }
        pendingPermResult?.success(false)
        pendingPermResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.RECORD_AUDIO),
            PERMISSION_REQUEST_CODE
        )
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        grantResults: IntArray
    ): Boolean {
        if (requestCode != PERMISSION_REQUEST_CODE) return false
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        val res = pendingPermResult
        pendingPermResult = null
        res?.success(granted)
        if (granted && enabled && eventSink != null) {
            startVisualizerLocked()
        }
        return true
    }

    fun setEnabled(enable: Boolean): Boolean {
        enabled = enable
        if (!enable) {
            stopVisualizerLocked()
            return true
        }
        if (!hasPermission()) return false
        if (eventSink != null) {
            return startVisualizerLocked()
        }
        return true
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        if (enabled && hasPermission()) {
            startVisualizerLocked()
        }
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        stopVisualizerLocked()
    }

    private fun startVisualizerLocked(): Boolean {
        if (visualizer != null) return true
        return try {
            val range = Visualizer.getCaptureSizeRange()
            val captureSize = range[1].coerceAtMost(1024).coerceAtLeast(range[0])
            val viz = Visualizer(0).apply {
                this.captureSize = captureSize
                setDataCaptureListener(
                    object : Visualizer.OnDataCaptureListener {
                        override fun onWaveFormDataCapture(
                            v: Visualizer?,
                            waveform: ByteArray?,
                            samplingRate: Int
                        ) = Unit

                        override fun onFftDataCapture(
                            v: Visualizer?,
                            fft: ByteArray?,
                            samplingRate: Int
                        ) {
                            if (fft == null || fft.size < 4) return
                            val bands = computeBands(fft)
                            mainHandler.post {
                                eventSink?.success(bands)
                            }
                        }
                    },
                    (Visualizer.getMaxCaptureRate() / 2).coerceAtLeast(10000),
                    false,
                    true
                )
                this.enabled = true
            }
            visualizer = viz
            Log.d(TAG, "Started real-time FFT Visualizer (captureSize=$captureSize)")
            true
        } catch (e: Exception) {
            Log.w(TAG, "Real-time FFT Visualizer unavailable: ${e.message}")
            stopVisualizerLocked()
            false
        }
    }

    private fun stopVisualizerLocked() {
        try {
            visualizer?.enabled = false
            visualizer?.release()
        } catch (_: Exception) {
        }
        visualizer = null
    }

    private fun computeBands(fft: ByteArray): DoubleArray {
        val bins = fft.size / 2
        val out = DoubleArray(BAND_COUNT)
        if (bins <= 2) return out

        val maxBin = (bins - 1).coerceAtLeast(2)
        for (band in 0 until BAND_COUNT) {
            val f0 = band.toDouble() / BAND_COUNT
            val f1 = (band + 1).toDouble() / BAND_COUNT
            val start = (maxBin.toDouble().pow(f0)).toInt().coerceIn(1, maxBin - 1)
            val end = (maxBin.toDouble().pow(f1)).toInt().coerceIn(start + 1, maxBin)

            var peakMag = 0.0
            for (k in start until end) {
                val re = fft[2 * k].toDouble()
                val im = fft[2 * k + 1].toDouble()
                val mag = hypot(re, im)
                if (mag > peakMag) peakMag = mag
            }
            // Log compression normalized into [0.0, 1.0].
            val db = if (peakMag > 0.5) ln(1.0 + peakMag) / ln(1.0 + 128.0) else 0.0
            out[band] = db.coerceIn(0.0, 1.0)
        }
        return out
    }

    fun dispose() {
        enabled = false
        eventSink = null
        pendingPermResult?.success(false)
        pendingPermResult = null
        stopVisualizerLocked()
    }
}
