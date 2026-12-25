package com.local.sona

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Dialog
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

/**
 * Single-WebView dual-iframe YouTube engine for Android:
 * - Hosts a local synthetic shell at `https://m.youtube.com/__sona_shell__`
 *   (same-origin with `m.youtube.com`, which allows `X-Frame-Options: SAMEORIGIN`).
 * - Mounts `iframe#sona-player` for audible playback (seek/pause/skip freely).
 * - Mounts `iframe#sona-recorder` for silent background recording routed to a
 *   dummy AudioContext destination (MediaStreamAudioDestinationNode -> MediaRecorder).
 * - Both iframes share ONE WebView / ONE Android AudioFocusDelegate, so playback
 *   and background recording run simultaneously without ever pausing each other!
 */
class YouTubeWebViewExtractor(
    private val activity: Activity,
    private val channel: MethodChannel
) {
    companion object {
        private const val TAG = "SonaYTPlayer"
        private const val SHELL_URL = "https://m.youtube.com/__sona_shell__"
        private const val MOBILE_UA =
            "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/133.0.0.0 Mobile Safari/537.36"

        private val AD_URL_PATTERNS = listOf(
            "doubleclick.net",
            "googlesyndication.com",
            "googleadservices.com",
            "adservice.google.",
            "/pagead/",
            "/get_midroll_info",
            "/api/stats/ads",
            "/youtubei/v1/ad_break",
            "/ptracking"
        )

        private const val MSE_HOOK_JS = """
          (function() {
            if (window.__sonaMseHooked) return;
            window.__sonaMseHooked = true;
            window.__sonaAudioChunks = 0;
            window.__sonaAudioBytes = 0;
            window.__sonaAudioMime = '';
            window.__sonaAudioSb = null;
            window.__sonaRecDone = false;
            window.__sonaWroteInit = false;
            window.__sonaLastClusterTc = -1;
            window.__sonaDropCluster = false;

            function readVintLen(b) {
              if (!b) return 1;
              var mask = 0x80, len = 1;
              while (len <= 8 && (b & mask) === 0) { mask >>= 1; len++; }
              return len;
            }

            function findSeq(u8, b0, b1, b2, b3, from) {
              var end = u8.length - 4;
              for (var i = from; i <= end; i++) {
                if (u8[i] === b0 && u8[i + 1] === b1 && u8[i + 2] === b2 && u8[i + 3] === b3) {
                  return i;
                }
              }
              return -1;
            }

            function readWebmClusterTc(u8, offset) {
              if (offset + 6 >= u8.length) return -1;
              var sizeLen = readVintLen(u8[offset + 4]);
              var p = offset + 4 + sizeLen;
              if (p + 2 >= u8.length || u8[p] !== 0xE7) return -1;
              var tcLen = u8[p + 1] & 0x7F;
              if (tcLen <= 0 || tcLen > 6 || p + 2 + tcLen > u8.length) return -1;
              var tc = 0;
              for (var i = 0; i < tcLen; i++) tc = tc * 256 + u8[p + 2 + i];
              return tc;
            }

            function filterWebmChunk(u8) {
              var isEbml = u8.length >= 4 && u8[0] === 0x1A && u8[1] === 0x45 && u8[2] === 0xDF && u8[3] === 0xA3;
              if (isEbml) {
                if (!window.__sonaWroteInit) {
                  window.__sonaWroteInit = true;
                  window.__sonaDropCluster = false;
                  var cIdx = findSeq(u8, 0x1F, 0x43, 0xB6, 0x75, 4);
                  if (cIdx > 0) {
                    var tc0 = readWebmClusterTc(u8, cIdx);
                    if (tc0 >= 0) window.__sonaLastClusterTc = tc0;
                  }
                  return u8;
                }
                // Duplicate EBML init segment mid-stream: skip header, keep only new Cluster if present.
                var nextC = findSeq(u8, 0x1F, 0x43, 0xB6, 0x75, 4);
                if (nextC < 0) {
                  window.__sonaDropCluster = true;
                  return null;
                }
                u8 = u8.subarray(nextC);
              }
              var isCluster = u8.length >= 4 && u8[0] === 0x1F && u8[1] === 0x43 && u8[2] === 0xB6 && u8[3] === 0x75;
              if (isCluster) {
                if (!window.__sonaWroteInit) return null;
                var tc = readWebmClusterTc(u8, 0);
                if (tc >= 0 && tc <= window.__sonaLastClusterTc) {
                  window.__sonaDropCluster = true;
                  return null;
                }
                if (tc >= 0) window.__sonaLastClusterTc = tc;
                window.__sonaDropCluster = false;
                return u8;
              }
              // Continuation bytes of the previous chunk
              return window.__sonaDropCluster ? null : u8;
            }

            function toB64(u8) {
              var CHUNK = 0x8000;
              var parts = [];
              for (var i = 0; i < u8.length; i += CHUNK) {
                parts.push(String.fromCharCode.apply(null, u8.subarray(i, i + CHUNK)));
              }
              return btoa(parts.join(''));
            }

            function isAdNow() {
              var p = document.querySelector('.html5-video-player');
              if (p && (p.classList.contains('ad-showing') || p.classList.contains('ad-interrupting'))) return true;
              if (document.querySelector('.ytp-ad-player-overlay, .ytp-ad-player-overlay-layout')) return true;
              return false;
            }

            var MS = window.MediaSource || window.ManagedMediaSource;
            if (MS && MS.prototype && MS.prototype.addSourceBuffer) {
              var origAdd = MS.prototype.addSourceBuffer;
              MS.prototype.addSourceBuffer = function(mime) {
                var sb = origAdd.call(this, mime);
                try {
                  var m = ('' + mime).toLowerCase();
                  if (m.indexOf('audio/') === 0) {
                    var origAppend = sb.appendBuffer;
                    sb.__sonaMime = m;
                    sb.appendBuffer = function(data) {
                      try {
                        if (!window.__sonaRecDone && !isAdNow()) {
                          var u8 = data instanceof ArrayBuffer
                            ? new Uint8Array(data)
                            : (ArrayBuffer.isView(data) ? new Uint8Array(data.buffer, data.byteOffset, data.byteLength) : null);
                          if (u8 && u8.byteLength > 0) {
                            var recId = (window.parent && window.parent.__sonaActiveRecId) || '';
                            if (recId && window.parent && window.parent.SonaYTInlineRec) {
                              if (window.__sonaAudioSb !== sb) {
                                window.__sonaAudioSb = sb;
                                window.__sonaAudioMime = m;
                                window.__sonaAudioChunks = 0;
                                window.__sonaAudioBytes = 0;
                                window.__sonaWroteInit = false;
                                window.__sonaLastClusterTc = -1;
                                window.__sonaDropCluster = false;
                                window.parent.SonaYTInlineRec.onReset(recId, m);
                              }
                              var emitU8 = (m.indexOf('webm') >= 0) ? filterWebmChunk(u8) : u8;
                              if (emitU8 && emitU8.byteLength > 0) {
                                window.__sonaAudioChunks++;
                                window.__sonaAudioBytes += emitU8.byteLength;
                                var v = document.querySelector('video');
                                var dur = (v && isFinite(v.duration) && v.duration > 0) ? v.duration : 0;
                                var bufEnd = 0;
                                try {
                                  if (sb.buffered && sb.buffered.length > 0) {
                                    bufEnd = sb.buffered.end(sb.buffered.length - 1);
                                  }
                                } catch (e) {}
                                var prog = dur > 0 ? Math.min(0.99, Math.max(0, bufEnd / dur)) : 0;
                                window.parent.SonaYTInlineRec.onChunk(recId, toB64(emitU8), prog);
                              }
                            }
                          }
                        }
                      } catch (e) {}
                      return origAppend.call(this, data);
                    };
                  }
                } catch (e) {}
                return sb;
              };
            }
          })();
        """

        private const val AD_HELPER_JS = """
          function sonaIsAd(doc) {
            if (!doc) return false;
            var p = doc.querySelector('.html5-video-player');
            if (p && (p.classList.contains('ad-showing') || p.classList.contains('ad-interrupting'))) return true;
            if (doc.querySelector('.ytp-ad-player-overlay, .ytp-ad-player-overlay-layout, .ytp-ad-module .ytp-ad-text')) return true;
            return false;
          }
          function sonaSkipAd(doc, v) {
            if (!doc || !v) return;
            v.muted = true;
            var skip = doc.querySelector('.ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern, button[class*="skip-ad"]');
            if (skip) skip.click();
            try {
              if (isFinite(v.duration) && v.duration > 0 && v.currentTime < v.duration - 0.1) {
                v.currentTime = v.duration;
              }
              v.playbackRate = 16;
            } catch (e) {}
            if (v.paused) v.play().catch(function(){});
          }
        """
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var hiddenWebView: WebView? = null
    private var shellReady = false
    private val pendingShellTasks = mutableListOf<() -> Unit>()

    // Player iframe state
    private var activeVideoId: String? = null
    private var desiredVolume: Double = 1.0
    private var desiredRate: Double = 1.0
    private var desiredPlay: Boolean = true
    private var pollRunnable: Runnable? = null

    // Recorder iframe state (independent from player!)
    private var activeRecId: String? = null
    private var recOutputPath: String? = null
    private var recChannel: MethodChannel? = null
    private var recOut: FileOutputStream? = null
    private var recBytes: Long = 0
    private var recHasChunk = false
    private var recTimeout: Runnable? = null

    fun isSignedIn(): Boolean {
        val cookies = CookieManager.getInstance().getCookie("https://www.youtube.com") ?: ""
        return cookies.contains("SAPISID=") || cookies.contains("__Secure-3PAPISID=")
    }

    fun signOut(result: MethodChannel.Result) {
        mainHandler.post {
            val cm = CookieManager.getInstance()
            cm.removeAllCookies {
                cm.flush()
                result.success(true)
            }
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    fun openSignIn(result: MethodChannel.Result) {
        mainHandler.post {
            val dialog = Dialog(activity, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
            val root = LinearLayout(activity).apply {
                orientation = LinearLayout.VERTICAL
                layoutParams = ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
                )
            }

            val bar = LinearLayout(activity).apply {
                orientation = LinearLayout.HORIZONTAL
                setBackgroundColor(Color.parseColor("#111317"))
                setPadding(32, 24, 24, 24)
                gravity = Gravity.CENTER_VERTICAL
            }
            val title = TextView(activity).apply {
                text = "Sign in to YouTube"
                setTextColor(Color.WHITE)
                textSize = 16f
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            }
            val doneBtn = Button(activity).apply {
                text = "Done"
                setOnClickListener { dialog.dismiss() }
            }
            bar.addView(title)
            bar.addView(doneBtn)

            val webView = WebView(activity).apply {
                layoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    0,
                    1f
                )
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.userAgentString = MOBILE_UA
                CookieManager.getInstance().setAcceptCookie(true)
                CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
                webViewClient = object : WebViewClient() {
                    override fun onPageFinished(view: WebView?, url: String?) {
                        super.onPageFinished(view, url)
                        CookieManager.getInstance().flush()
                        if (url != null &&
                            (url.startsWith("https://m.youtube.com") ||
                                url.startsWith("https://music.youtube.com")) &&
                            isSignedIn()
                        ) {
                            dialog.dismiss()
                        }
                    }
                }
            }
            root.addView(bar)
            root.addView(webView)
            dialog.setContentView(root)
            dialog.setOnDismissListener {
                CookieManager.getInstance().flush()
                webView.destroy()
                result.success(isSignedIn())
            }
            dialog.show()
            webView.loadUrl(
                "https://accounts.google.com/ServiceLogin?service=youtube&continue=https://m.youtube.com"
            )
        }
    }

    // ---- Player iframe controls ----

    fun load(
        videoId: String,
        play: Boolean,
        volume: Double,
        rate: Double,
        result: MethodChannel.Result
    ) {
        mainHandler.post {
            activeVideoId = videoId
            desiredPlay = play
            desiredVolume = volume.coerceIn(0.0, 1.0)
            desiredRate = rate.coerceIn(0.25, 2.0)

            withShellReady { wv ->
                val safeVid = videoId.replace("'", "")
                Log.d(TAG, "Loading YT player iframe $safeVid (play=$play)")
                wv.evaluateJavascript(
                    """
                    (function() {
                      var old = document.getElementById('sona-player');
                      if (old) old.remove();
                      var f = document.createElement('iframe');
                      f.id = 'sona-player';
                      f.allow = 'autoplay; encrypted-media';
                      f.style.cssText = 'width:1px;height:1px;border:0;position:fixed;left:-10px;top:-10px;';
                      f.onload = function() {
                        try {
                          $AD_HELPER_JS
                          var doc = f.contentDocument;
                          if (!doc) return;
                          var v = doc.querySelector('video');
                          if (v) {
                            if (sonaIsAd(doc)) {
                              sonaSkipAd(doc, v);
                              return;
                            }
                            v.muted = (${desiredVolume <= 0.001});
                            v.volume = $desiredVolume;
                            v.playbackRate = $desiredRate;
                            if ($desiredPlay) v.play().catch(function(){});
                          }
                          if ($desiredPlay) {
                            var btn = doc.querySelector('.ytp-large-play-button, button[aria-label*="Play"]');
                            if (btn) btn.click();
                          }
                        } catch (e) {}
                      };
                      f.src = 'https://m.youtube.com/watch?v=$safeVid';
                      document.body.appendChild(f);
                    })();
                    """.trimIndent(),
                    null
                )
                startStatePolling()
            }
            result.success(true)
        }
    }

    fun play(result: MethodChannel.Result) {
        mainHandler.post {
            desiredPlay = true
            evalPlayerVideoJs("v.muted = (${desiredVolume <= 0.001}); v.volume = $desiredVolume; v.playbackRate = $desiredRate; v.play().catch(function(){});")
            result.success(true)
        }
    }

    fun pause(result: MethodChannel.Result) {
        mainHandler.post {
            desiredPlay = false
            evalPlayerVideoJs("v.pause();")
            result.success(true)
        }
    }

    fun stop(result: MethodChannel.Result) {
        mainHandler.post {
            activeVideoId = null
            desiredPlay = false
            stopStatePolling()
            hiddenWebView?.evaluateJavascript(
                "(function(){ var f = document.getElementById('sona-player'); if (f) f.remove(); })();",
                null
            )
            result.success(true)
        }
    }

    fun seek(positionMs: Long, result: MethodChannel.Result) {
        mainHandler.post {
            val sec = positionMs / 1000.0
            evalPlayerVideoJs("if (isFinite(v.duration)) { v.currentTime = $sec; }")
            result.success(true)
        }
    }

    fun setVolume(volume: Double, result: MethodChannel.Result) {
        mainHandler.post {
            desiredVolume = volume.coerceIn(0.0, 1.0)
            evalPlayerVideoJs("v.muted = (${desiredVolume <= 0.001}); v.volume = $desiredVolume;")
            result.success(true)
        }
    }

    fun setRate(rate: Double, result: MethodChannel.Result) {
        mainHandler.post {
            desiredRate = rate.coerceIn(0.25, 2.0)
            evalPlayerVideoJs("v.playbackRate = $desiredRate;")
            result.success(true)
        }
    }

    private fun evalPlayerVideoJs(body: String) {
        val wv = hiddenWebView ?: return
        wv.evaluateJavascript(
            "(function(){ try { var f = document.getElementById('sona-player'); var v = f && f.contentDocument && f.contentDocument.querySelector('video'); if (v) { $body } } catch(e){} })();",
            null
        )
    }

    // ---- Silent background recorder iframe controls ----

    fun startRecording(
        recId: String,
        videoId: String,
        outputPath: String,
        channelForRec: MethodChannel,
        result: MethodChannel.Result
    ) {
        mainHandler.post {
            stopRecordingInternal(emitError = null)
            try {
                val outFile = File(outputPath)
                outFile.parentFile?.mkdirs()
                recOut = FileOutputStream(outFile, false)
            } catch (e: Exception) {
                result.error("IO_ERROR", e.message, null)
                return@post
            }

            activeRecId = recId
            recOutputPath = outputPath
            recChannel = channelForRec
            recBytes = 0
            recHasChunk = false

            recTimeout = Runnable {
                if (activeRecId == recId && !recHasChunk) {
                    Log.w(TAG, "Silent iframe recording $recId timed out")
                    stopRecordingInternal(emitError = "Timed out starting YouTube capture")
                }
            }.also { mainHandler.postDelayed(it, 25_000L) }

            withShellReady { wv ->
                val safeId = recId.replace("'", "")
                val safeVid = videoId.replace("'", "")
                Log.d(TAG, "Starting silent MSE iframe recorder $safeId for $safeVid")
                wv.evaluateJavascript(
                    """
                    (function() {
                      if (window.__sonaRecWatchdog) {
                        clearInterval(window.__sonaRecWatchdog);
                        window.__sonaRecWatchdog = null;
                      }
                      var old = document.getElementById('sona-recorder');
                      if (old) old.remove();
                      window.__sonaActiveRecId = '$safeId';
                      window.__sonaRecStartedId = null;
                      window.__sonaRecCtrl = null;

                      var f = document.createElement('iframe');
                      f.id = 'sona-recorder';
                      f.allow = 'autoplay; encrypted-media';
                      f.style.cssText = 'width:16px;height:16px;border:0;position:fixed;left:0;top:0;opacity:0.01;pointer-events:none;';

                      var userPaused = false;
                      var finished = false;
                      var tailTimer = null;

                      function finishNow() {
                        if (finished) return;
                        finished = true;
                        if (tailTimer) { clearTimeout(tailTimer); tailTimer = null; }
                        if (window.__sonaRecWatchdog) {
                          clearInterval(window.__sonaRecWatchdog);
                          window.__sonaRecWatchdog = null;
                        }
                        try {
                          if (f.contentWindow) f.contentWindow.__sonaRecDone = true;
                          var v = f.contentDocument && f.contentDocument.querySelector('video');
                          if (v) v.pause();
                        } catch (e) {}
                        SonaYTInlineRec.onComplete('$safeId');
                      }

                      window.__sonaRecCtrl = {
                        pause: function() {
                          try {
                            userPaused = true;
                            var v = f.contentDocument && f.contentDocument.querySelector('video');
                            if (v) v.pause();
                          } catch (e) {}
                        },
                        resume: function() {
                          try {
                            userPaused = false;
                            var v = f.contentDocument && f.contentDocument.querySelector('video');
                            if (v) { v.muted = true; v.play().catch(function(){}); }
                          } catch (e) {}
                        },
                        cancel: function() {
                          try {
                            userPaused = true;
                            finished = true;
                            if (tailTimer) { clearTimeout(tailTimer); tailTimer = null; }
                            if (window.__sonaRecWatchdog) {
                              clearInterval(window.__sonaRecWatchdog);
                              window.__sonaRecWatchdog = null;
                            }
                            if (f.contentWindow) f.contentWindow.__sonaRecDone = true;
                            var v = f.contentDocument && f.contentDocument.querySelector('video');
                            if (v) v.pause();
                          } catch (e) {}
                        }
                      };

                      window.__sonaRecWatchdog = setInterval(function() {
                        if (window.__sonaActiveRecId !== '$safeId' || finished) {
                          clearInterval(window.__sonaRecWatchdog);
                          window.__sonaRecWatchdog = null;
                          return;
                        }
                        $AD_HELPER_JS
                        var doc = null;
                        var win = null;
                        try {
                          doc = f.contentDocument;
                          win = f.contentWindow;
                        } catch (e) { return; }
                        if (!doc || !win) return;
                        var v = doc.querySelector('video');
                        if (!v) return;

                        v.muted = true;
                        v.volume = 0;

                        if (sonaIsAd(doc)) {
                          sonaSkipAd(doc, v);
                          return;
                        }

                        if (!userPaused && v.paused && !v.ended) {
                          v.play().catch(function(){});
                          var btn = doc.querySelector('.ytp-large-play-button, button[aria-label*="Play"]');
                          if (btn) btn.click();
                        }

                        var dur = isFinite(v.duration) && v.duration > 0 ? v.duration : 0;
                        var sb = win.__sonaAudioSb;
                        var bufEnd = 0;
                        try {
                          if (sb && sb.buffered && sb.buffered.length > 0) {
                            bufEnd = sb.buffered.end(sb.buffered.length - 1);
                          } else if (v.buffered && v.buffered.length > 0) {
                            bufEnd = v.buffered.end(v.buffered.length - 1);
                          }
                        } catch (e) {}

                        if (dur > 0) {
                          var prog = Math.min(0.99, Math.max(0, bufEnd / dur));
                          SonaYTInlineRec.onProgress('$safeId', prog);

                          if (win.__sonaAudioBytes > 8192 && (bufEnd >= dur - 1.2 || v.ended)) {
                            if (!tailTimer) {
                              tailTimer = setTimeout(finishNow, 900);
                            }
                            return;
                          }

                          if (!userPaused && bufEnd > 6.0 && (bufEnd - v.currentTime) > 6.0) {
                            try {
                              v.currentTime = Math.max(v.currentTime, bufEnd - 1.5);
                            } catch (e) {}
                          }
                        }
                      }, 400);

                      f.src = 'https://m.youtube.com/watch?v=$safeVid&__sona_rec=1';
                      document.body.appendChild(f);
                    })();
                    """.trimIndent(),
                    null
                )
            }
            result.success(true)
        }
    }

    fun pauseRecording(recId: String, result: MethodChannel.Result) {
        mainHandler.post {
            if (activeRecId == recId) {
                hiddenWebView?.evaluateJavascript(
                    "if(window.__sonaRecCtrl){ window.__sonaRecCtrl.pause(); }",
                    null
                )
            }
            result.success(true)
        }
    }

    fun resumeRecording(recId: String, result: MethodChannel.Result) {
        mainHandler.post {
            if (activeRecId == recId) {
                hiddenWebView?.evaluateJavascript(
                    "if(window.__sonaRecCtrl){ window.__sonaRecCtrl.resume(); }",
                    null
                )
            }
            result.success(true)
        }
    }

    fun cancelRecording(recId: String, result: MethodChannel.Result) {
        mainHandler.post {
            if (activeRecId == recId) {
                hiddenWebView?.evaluateJavascript(
                    "(function(){ if(window.__sonaRecCtrl){ window.__sonaRecCtrl.cancel(); } var f = document.getElementById('sona-recorder'); if (f) f.remove(); })();",
                    null
                )
                stopRecordingInternal(emitError = null)
            }
            result.success(true)
        }
    }

    private fun stopRecordingInternal(emitError: String?) {
        recTimeout?.let { mainHandler.removeCallbacks(it) }
        recTimeout = null
        val prevId = activeRecId
        val ch = recChannel
        val bytes = recBytes
        activeRecId = null
        recChannel = null
        try {
            recOut?.flush()
            recOut?.close()
        } catch (_: Exception) {}
        recOut = null
        hiddenWebView?.evaluateJavascript(
            "(function(){ window.__sonaActiveRecId = null; window.__sonaRecStartedId = null; var f = document.getElementById('sona-recorder'); if (f) f.remove(); })();",
            null
        )
        if (emitError != null && prevId != null && ch != null) {
            ch.invokeMethod(
                "onYtRecordComplete",
                mapOf("recId" to prevId, "ok" to false, "bytes" to bytes, "error" to emitError)
            )
        }
    }

    // ---- Shell & Polling ----

    private fun startStatePolling() {
        stopStatePolling()
        val task = object : Runnable {
            override fun run() {
                if (activeVideoId == null) return
                val wv = hiddenWebView ?: return
                val vol = desiredVolume
                val rate = desiredRate
                val wantPlay = desiredPlay
                wv.evaluateJavascript(
                    """
                    (function() {
                      try {
                        $AD_HELPER_JS
                        var f = document.getElementById('sona-player');
                        var doc = f && f.contentDocument;
                        var v = doc && doc.querySelector('video');
                        if (!v) return;
                        if (sonaIsAd(doc)) {
                          sonaSkipAd(doc, v);
                          SonaYTBridge.onState(false, true, 0, 0, false);
                          return;
                        }
                        if (Math.abs(v.volume - $vol) > 0.02) v.volume = $vol;
                        if (v.muted && $vol > 0.001) v.muted = false;
                        if (Math.abs(v.playbackRate - $rate) > 0.02) v.playbackRate = $rate;
                        if ($wantPlay && v.paused && !v.ended && v.readyState >= 2) {
                          v.play().catch(function(){});
                        }
                        var dur = isFinite(v.duration) ? Math.round(v.duration * 1000) : 0;
                        var pos = isFinite(v.currentTime) ? Math.round(v.currentTime * 1000) : 0;
                        var playing = $wantPlay && !v.paused && !v.ended && v.readyState >= 2;
                        var buffering = v.readyState < 3 && !v.ended;
                        SonaYTBridge.onState(playing, buffering, pos, dur, !!v.ended);
                      } catch (e) {}
                    })();
                    """.trimIndent(),
                    null
                )
                mainHandler.postDelayed(this, 400L)
            }
        }
        pollRunnable = task
        mainHandler.postDelayed(task, 500L)
    }

    private fun stopStatePolling() {
        pollRunnable?.let { mainHandler.removeCallbacks(it) }
        pollRunnable = null
    }

    private fun withShellReady(action: (WebView) -> Unit) {
        val wv = ensureHiddenWebView()
        if (shellReady) {
            action(wv)
        } else {
            pendingShellTasks.add { action(wv) }
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun ensureHiddenWebView(): WebView {
        hiddenWebView?.let { return it }

        val webView = WebView(activity).apply {
            visibility = View.INVISIBLE
            layoutParams = FrameLayout.LayoutParams(1, 1)
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.mediaPlaybackRequiresUserGesture = false
            settings.cacheMode = WebSettings.LOAD_DEFAULT
            settings.userAgentString = MOBILE_UA
            CookieManager.getInstance().setAcceptCookie(true)
            CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
            addJavascriptInterface(JsBridge(), "SonaYTBridge")
            addJavascriptInterface(RecJsBridge(), "SonaYTInlineRec")
            webChromeClient = WebChromeClient()
            webViewClient = object : WebViewClient() {
                override fun shouldInterceptRequest(
                    view: WebView?,
                    request: WebResourceRequest?
                ): WebResourceResponse? {
                    val reqUrl = request?.url?.toString() ?: return null
                    if (reqUrl == SHELL_URL) {
                        val html = "<!doctype html><html><body></body></html>"
                        return WebResourceResponse(
                            "text/html",
                            "utf-8",
                            ByteArrayInputStream(html.toByteArray(Charsets.UTF_8))
                        )
                    }
                    if (reqUrl.startsWith("https://m.youtube.com/watch") &&
                        reqUrl.contains("__sona_rec=1")
                    ) {
                        try {
                            val conn = URL(reqUrl).openConnection() as HttpURLConnection
                            conn.connectTimeout = 15_000
                            conn.readTimeout = 15_000
                            conn.setRequestProperty("User-Agent", MOBILE_UA)
                            conn.setRequestProperty(
                                "Accept",
                                "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
                            )
                            conn.setRequestProperty("Accept-Language", "en-US,en;q=0.9")
                            CookieManager.getInstance().getCookie(reqUrl)?.let {
                                conn.setRequestProperty("Cookie", it)
                            }
                            val html = conn.inputStream.bufferedReader(Charsets.UTF_8).use {
                                it.readText()
                            }
                            conn.disconnect()
                            val inject = "<script>$MSE_HOOK_JS</script>"
                            val headMatch = Regex("<head[^>]*>", RegexOption.IGNORE_CASE).find(html)
                            val patched = if (headMatch != null) {
                                val insertAt = headMatch.range.last + 1
                                html.substring(0, insertAt) + inject + html.substring(insertAt)
                            } else {
                                "$inject$html"
                            }
                            return WebResourceResponse(
                                "text/html",
                                "utf-8",
                                ByteArrayInputStream(patched.toByteArray(Charsets.UTF_8))
                            )
                        } catch (e: Exception) {
                            Log.e(TAG, "MSE hook HTML intercept failed: ${e.message}")
                        }
                    }
                    val lower = reqUrl.lowercase()
                    if (AD_URL_PATTERNS.any { lower.contains(it) }) {
                        return WebResourceResponse(
                            "text/plain",
                            "utf-8",
                            ByteArrayInputStream(ByteArray(0))
                        )
                    }
                    return super.shouldInterceptRequest(view, request)
                }

                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    if (url == SHELL_URL && !shellReady) {
                        shellReady = true
                        val tasks = pendingShellTasks.toList()
                        pendingShellTasks.clear()
                        tasks.forEach { it() }
                    }
                }
            }
        }

        val contentView = activity.findViewById<ViewGroup>(android.R.id.content)
        contentView.addView(webView)
        hiddenWebView = webView
        webView.loadUrl(SHELL_URL)
        return webView
    }

    private inner class JsBridge {
        @JavascriptInterface
        fun onState(
            playing: Boolean,
            buffering: Boolean,
            positionMs: Long,
            durationMs: Long,
            ended: Boolean
        ) {
            val vid = activeVideoId ?: return
            mainHandler.post {
                if (activeVideoId != vid) return@post
                channel.invokeMethod(
                    "onYtState",
                    mapOf(
                        "videoId" to vid,
                        "playing" to playing,
                        "buffering" to buffering,
                        "positionMs" to positionMs,
                        "durationMs" to durationMs,
                        "ended" to ended
                    )
                )
            }
        }
    }

    private inner class RecJsBridge {
        @JavascriptInterface
        fun onReset(recId: String, mime: String) {
            mainHandler.post {
                if (activeRecId != recId) return@post
                val path = recOutputPath ?: return@post
                try {
                    recOut?.close()
                    recOut = FileOutputStream(File(path), false)
                    recBytes = 0
                    Log.d(TAG, "MSE audio SourceBuffer attached ($mime) for $recId")
                } catch (e: Exception) {
                    Log.e(TAG, "MSE reset file error: ${e.message}")
                }
            }
        }

        @JavascriptInterface
        fun onProgress(recId: String, progress: Double) {
            mainHandler.post {
                if (activeRecId != recId) return@post
                val ch = recChannel ?: return@post
                ch.invokeMethod(
                    "onYtRecordProgress",
                    mapOf("recId" to recId, "bytes" to recBytes, "progress" to progress)
                )
            }
        }

        @JavascriptInterface
        fun onChunk(recId: String, base64: String, progress: Double) {
            mainHandler.post {
                if (activeRecId != recId) return@post
                val os = recOut ?: return@post
                val ch = recChannel ?: return@post
                try {
                    val bytes = Base64.decode(base64, Base64.DEFAULT)
                    os.write(bytes)
                    recBytes += bytes.size
                    if (!recHasChunk) {
                        recHasChunk = true
                        recTimeout?.let { mainHandler.removeCallbacks(it) }
                        recTimeout = null
                        Log.d(TAG, "Receiving silent iframe Opus chunks for $recId")
                    }
                    ch.invokeMethod(
                        "onYtRecordProgress",
                        mapOf("recId" to recId, "bytes" to recBytes, "progress" to progress)
                    )
                } catch (e: Exception) {
                    Log.e(TAG, "Iframe chunk write error: ${e.message}")
                }
            }
        }

        @JavascriptInterface
        fun onComplete(recId: String) {
            mainHandler.post {
                if (activeRecId != recId) return@post
                val ch = recChannel
                val bytes = recBytes
                stopRecordingInternal(emitError = null)
                Log.d(TAG, "Completed silent iframe recording $recId ($bytes bytes)")
                ch?.invokeMethod(
                    "onYtRecordComplete",
                    mapOf(
                        "recId" to recId,
                        "ok" to (bytes > 0),
                        "bytes" to bytes,
                        "error" to if (bytes > 0) null else "Empty recording"
                    )
                )
            }
        }

        @JavascriptInterface
        fun onError(recId: String, message: String) {
            mainHandler.post {
                if (activeRecId != recId) return@post
                Log.e(TAG, "Silent iframe recording error $recId: $message")
                stopRecordingInternal(emitError = message)
            }
        }
    }

    fun dispose() {
        mainHandler.post {
            stopRecordingInternal(emitError = null)
            stopStatePolling()
            activeVideoId = null
            shellReady = false
            pendingShellTasks.clear()
            hiddenWebView?.let { wv ->
                (wv.parent as? ViewGroup)?.removeView(wv)
                wv.destroy()
            }
            hiddenWebView = null
        }
    }
}
