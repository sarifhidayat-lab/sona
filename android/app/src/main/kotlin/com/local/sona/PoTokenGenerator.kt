package com.local.sona

import android.annotation.SuppressLint
import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * On-device YouTube Web BotGuard PO Token generator using a lightweight hidden
 * Android WebView.
 *
 * Lifecycle:
 * 1. Fetches an anonymous `visitorData` from InnerTube `/visitor_id`.
 * 2. Calls `Waa/Create` -> executes BotGuard VM in hidden WebView at
 *    `https://www.youtube.com/` -> calls `Waa/GenerateIT` to obtain a cached
 *    `integrityToken` + reusable in-WebView minter function.
 * 3. Subsequent `getPoToken(videoId)` calls mint `gvsPoToken` (visitorData) and
 *    `playerPoToken` (videoId) in <10 ms until TTL expiry or `invalidate()`.
 */
class PoTokenGenerator(private val activity: Activity) {
    companion object {
        private const val TAG = "SonaPoToken"
        private const val WAA_REQUEST_KEY = "O43z0dpjhgX20SCx4KAo"
        private const val WAA_API_KEY = "AIzaSyDyT5W0Jh49F30Pqqtyfdf7pDLFKLJoAnw"
        private const val WAA_CREATE_URL =
            "https://jnn-pa.googleapis.com/\$rpc/google.internal.waa.v1.Waa/Create"
        private const val WAA_GENERATE_IT_URL =
            "https://jnn-pa.googleapis.com/\$rpc/google.internal.waa.v1.Waa/GenerateIT"
        private const val VISITOR_ID_URL =
            "https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false"
        private const val WEB_UA =
            "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/133.0.0.0 Mobile Safari/537.36"
        private const val INIT_TIMEOUT_MS = 8500L
        private const val MINT_TIMEOUT_MS = 3000L
        private const val DEFAULT_TTL_SEC = 43200L
        private const val TTL_SAFETY_MARGIN_MS = 300_000L
    }

    private data class ChallengeData(
        val program: String,
        val globalName: String,
        val interpreterUrl: String?,
        val interpreterInlineJs: String?
    )

    private data class PendingMint(
        val videoId: String,
        val includeCookies: Boolean,
        val callback: (Map<String, Any?>?) -> Unit,
        val timeoutRunnable: Runnable
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val disposed = AtomicBoolean(false)

    private var webView: WebView? = null
    private var isInitializing = false
    private var isReady = false
    private var visitorData: String? = null
    private var expiresAtMs: Long = 0L
    private var initGeneration: Int = 0
    private var initTimeoutRunnable: Runnable? = null

    private val waitingForInit = mutableListOf<() -> Unit>()
    private val pendingMints = ConcurrentHashMap<String, PendingMint>()

    fun prewarm() {
        if (disposed.get()) return
        mainHandler.post {
            if (disposed.get() || isReady || isInitializing) return@post
            if (activity.isFinishing || activity.isDestroyed) return@post
            startInitialization()
        }
    }

    fun getPoToken(
        videoId: String,
        includeCookies: Boolean,
        callback: (Map<String, Any?>?) -> Unit
    ) {
        if (disposed.get()) {
            callback(null)
            return
        }
        mainHandler.post {
            if (disposed.get() || activity.isFinishing || activity.isDestroyed) {
                callback(null)
                return@post
            }
            val now = System.currentTimeMillis()
            if (isReady && now < expiresAtMs && !visitorData.isNullOrEmpty()) {
                mintPair(videoId, includeCookies, callback)
                return@post
            }
            if (isReady && now >= expiresAtMs) {
                resetStateLocked()
            }

            waitingForInit.add {
                if (disposed.get() || !isReady || visitorData.isNullOrEmpty()) {
                    callback(null)
                } else {
                    mintPair(videoId, includeCookies, callback)
                }
            }
            if (!isInitializing) {
                startInitialization()
            }
        }
    }

    fun invalidate() {
        mainHandler.post {
            Log.d(TAG, "Invalidating cached PO Token minter")
            resetStateLocked()
        }
    }

    fun dispose() {
        if (!disposed.compareAndSet(false, true)) return
        mainHandler.post {
            resetStateLocked()
            destroyWebViewLocked()
        }
        ioExecutor.shutdownNow()
    }

    private fun resetStateLocked() {
        initGeneration++
        isInitializing = false
        isReady = false
        visitorData = null
        expiresAtMs = 0L
        initTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        initTimeoutRunnable = null

        val pending = waitingForInit.toList()
        waitingForInit.clear()
        pending.forEach { it() }

        val mints = pendingMints.values.toList()
        pendingMints.clear()
        mints.forEach {
            mainHandler.removeCallbacks(it.timeoutRunnable)
            it.callback(null)
        }
    }

    private fun startInitialization() {
        isInitializing = true
        isReady = false
        val gen = ++initGeneration

        initTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        val timeout = Runnable {
            if (gen != initGeneration || !isInitializing) return@Runnable
            Log.w(TAG, "BotGuard PO Token initialization timed out")
            failInitialization(gen)
        }
        initTimeoutRunnable = timeout
        mainHandler.postDelayed(timeout, INIT_TIMEOUT_MS)

        ioExecutor.execute {
            try {
                val vd = fetchVisitorData()
                if (vd.isNullOrEmpty()) {
                    throw IllegalStateException("Empty visitorData")
                }
                val challenge = fetchWaaChallenge()
                mainHandler.post {
                    if (disposed.get() || gen != initGeneration) return@post
                    visitorData = vd
                    runBotGuardInWebView(gen, challenge)
                }
            } catch (e: Exception) {
                Log.w(TAG, "BotGuard challenge fetch failed: ${e.message}")
                mainHandler.post { failInitialization(gen) }
            }
        }
    }

    private fun failInitialization(gen: Int) {
        if (gen != initGeneration) return
        isInitializing = false
        isReady = false
        initTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        initTimeoutRunnable = null
        val waiters = waitingForInit.toList()
        waitingForInit.clear()
        waiters.forEach { it() }
    }

    private fun fetchVisitorData(): String? {
        val body = JSONObject().apply {
            put(
                "context",
                JSONObject().apply {
                    put(
                        "client",
                        JSONObject().apply {
                            put("clientName", "MWEB")
                            put("clientVersion", "2.20250201.01.00")
                            put("hl", "en")
                            put("gl", "US")
                        }
                    )
                }
            )
        }.toString()

        val respText = httpPost(
            urlStr = VISITOR_ID_URL,
            body = body,
            headers = mapOf(
                "Content-Type" to "application/json",
                "User-Agent" to WEB_UA,
                "Origin" to "https://m.youtube.com",
                "Referer" to "https://m.youtube.com/"
            )
        )
        val json = JSONObject(respText)
        return json.optJSONObject("responseContext")?.optString("visitorData")
            ?.takeIf { it.isNotEmpty() }
    }

    private fun fetchWaaChallenge(): ChallengeData {
        val body = JSONArray().apply { put(WAA_REQUEST_KEY) }.toString()
        val respText = httpPost(
            urlStr = WAA_CREATE_URL,
            body = body,
            headers = mapOf(
                "Content-Type" to "application/json+protobuf",
                "X-Goog-Api-Key" to WAA_API_KEY,
                "X-User-Agent" to "grpc-web-javascript/0.1",
                "User-Agent" to WEB_UA,
                "Origin" to "https://www.youtube.com",
                "Referer" to "https://www.youtube.com/"
            )
        )
        return parseChallengeResponse(respText)
    }

    private fun parseChallengeResponse(respText: String): ChallengeData {
        val raw = JSONArray(respText)
        val data: JSONArray = if (raw.length() > 1 && raw.opt(1) is String) {
            val scrambled = raw.getString(1)
            val decoded = Base64.decode(scrambled, Base64.DEFAULT)
            val descrambled = ByteArray(decoded.size) { i ->
                ((decoded[i].toInt() + 97) and 0xFF).toByte()
            }
            JSONArray(String(descrambled, Charsets.UTF_8))
        } else {
            raw
        }

        val program = data.optString(4, "")
        val globalName = data.optString(5, "")
        if (program.isEmpty() || globalName.isEmpty()) {
            throw IllegalStateException("Missing BotGuard program or globalName")
        }

        var interpreterUrl: String? = null
        var inlineJs: String? = null
        val interp = data.optJSONArray(1)
        if (interp != null) {
            for (i in 0 until interp.length()) {
                val item = interp.optString(i, "")
                if (item.startsWith("http://") || item.startsWith("https://") || item.startsWith("//")) {
                    interpreterUrl = if (item.startsWith("//")) "https:$item" else item
                    break
                } else if (item.length > 200) {
                    inlineJs = item
                }
            }
        } else if (data.opt(1) is String) {
            val s = data.getString(1)
            if (s.startsWith("http") || s.startsWith("//")) {
                interpreterUrl = if (s.startsWith("//")) "https:$s" else s
            } else if (s.length > 200) {
                inlineJs = s
            }
        }

        if (interpreterUrl == null && inlineJs == null) {
            throw IllegalStateException("Missing BotGuard interpreter script")
        }

        return ChallengeData(
            program = program,
            globalName = globalName,
            interpreterUrl = interpreterUrl,
            interpreterInlineJs = inlineJs
        )
    }

    private fun exchangeIntegrityToken(botguardResponse: String): Pair<String, Long> {
        val body = JSONArray().apply {
            put(WAA_REQUEST_KEY)
            put(botguardResponse)
        }.toString()

        val respText = httpPost(
            urlStr = WAA_GENERATE_IT_URL,
            body = body,
            headers = mapOf(
                "Content-Type" to "application/json+protobuf",
                "X-Goog-Api-Key" to WAA_API_KEY,
                "X-User-Agent" to "grpc-web-javascript/0.1",
                "User-Agent" to WEB_UA,
                "Origin" to "https://www.youtube.com",
                "Referer" to "https://www.youtube.com/"
            )
        )
        val arr = JSONArray(respText)
        val token = arr.optString(0, "")
        if (token.isEmpty()) {
            throw IllegalStateException("Empty integrityToken from GenerateIT")
        }
        val ttlSec = arr.optLong(1, DEFAULT_TTL_SEC).coerceIn(600L, 86400L)
        return Pair(token, ttlSec)
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun ensureWebViewLocked(): WebView {
        webView?.let { return it }
        val wv = WebView(activity).apply {
            layoutParams = FrameLayout.LayoutParams(1, 1)
            visibility = View.INVISIBLE
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.userAgentString = WEB_UA
            settings.cacheMode = WebSettings.LOAD_DEFAULT
            webViewClient = WebViewClient()
            addJavascriptInterface(PoJsBridge(), "SonaPoBg")
        }
        val root = activity.findViewById<ViewGroup>(android.R.id.content)
        root?.addView(wv)
        webView = wv
        return wv
    }

    private fun destroyWebViewLocked() {
        webView?.let { wv ->
            (wv.parent as? ViewGroup)?.removeView(wv)
            wv.destroy()
        }
        webView = null
    }

    private fun runBotGuardInWebView(gen: Int, challenge: ChallengeData) {
        if (activity.isFinishing || activity.isDestroyed) {
            failInitialization(gen)
            return
        }
        val wv = ensureWebViewLocked()
        val scriptTag = if (challenge.interpreterUrl != null) {
            """<script src="${challenge.interpreterUrl}"></script>"""
        } else {
            """<script>${challenge.interpreterInlineJs}</script>"""
        }

        val progJson = JSONObject.quote(challenge.program)
        val globalJson = JSONObject.quote(challenge.globalName)

        val html = """
<!doctype html>
<html>
<head>
<meta charset="utf-8">
$scriptTag
</head>
<body>
<script>
(function() {
  var gen = $gen;
  var program = $progJson;
  var globalName = $globalJson;
  window.__sonaWebPoSignalOutput = [];
  window.__sonaMintFn = null;

  function b64ToU8(b64) {
    var norm = b64.replace(/-/g, '+').replace(/_/g, '/');
    while (norm.length % 4) norm += '=';
    var bin = atob(norm);
    var out = new Uint8Array(bin.length);
    for (var i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  }

  function u8ToB64Url(u8) {
    var s = '';
    for (var i = 0; i < u8.length; i++) s += String.fromCharCode(u8[i]);
    return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }

  window.__sonaInitMinter = function(itB64) {
    try {
      var fn = window.__sonaWebPoSignalOutput && window.__sonaWebPoSignalOutput[0];
      if (typeof fn !== 'function') {
        SonaPoBg.onMinterError(gen, 'Missing webPoSignalOutput minter');
        return;
      }
      var itBytes = b64ToU8(itB64);
      Promise.resolve(fn(itBytes)).then(function(minter) {
        if (typeof minter !== 'function') {
          SonaPoBg.onMinterError(gen, 'Invalid minter result');
          return;
        }
        window.__sonaMintFn = minter;
        SonaPoBg.onMinterReady(gen);
      }).catch(function(e) {
        SonaPoBg.onMinterError(gen, '' + e);
      });
    } catch (e) {
      SonaPoBg.onMinterError(gen, '' + e);
    }
  };

  window.__sonaMintPair = function(reqId, vd, vid) {
    try {
      if (typeof window.__sonaMintFn !== 'function') {
        SonaPoBg.onMintResult(reqId, '', '');
        return;
      }
      var enc = new TextEncoder();
      Promise.all([
        Promise.resolve(window.__sonaMintFn(enc.encode(vd))),
        Promise.resolve(window.__sonaMintFn(enc.encode(vid)))
      ]).then(function(res) {
        var gvs = res[0] ? u8ToB64Url(res[0]) : '';
        var player = res[1] ? u8ToB64Url(res[1]) : '';
        SonaPoBg.onMintResult(reqId, gvs, player);
      }).catch(function() {
        SonaPoBg.onMintResult(reqId, '', '');
      });
    } catch (e) {
      SonaPoBg.onMintResult(reqId, '', '');
    }
  };

  function runVm() {
    try {
      var bg = window[globalName];
      if (!bg || typeof bg.a !== 'function') {
        SonaPoBg.onSnapshotError(gen, 'BotGuard VM global not found: ' + globalName);
        return;
      }
      var vmResult = bg.a(
        program,
        function(asyncSnapshotFunction) {
          if (typeof asyncSnapshotFunction !== 'function') {
            SonaPoBg.onSnapshotError(gen, 'No asyncSnapshotFunction');
            return;
          }
          try {
            asyncSnapshotFunction(
              function(botguardResponse) {
                SonaPoBg.onSnapshot(gen, '' + botguardResponse);
              },
              [undefined, undefined, window.__sonaWebPoSignalOutput, undefined]
            );
          } catch (e) {
            SonaPoBg.onSnapshotError(gen, '' + e);
          }
        },
        true,
        undefined,
        function() {},
        [[], []]
      );
      if (vmResult && typeof vmResult.then === 'function') {
        vmResult.catch(function(e) { SonaPoBg.onSnapshotError(gen, '' + e); });
      }
    } catch (e) {
      SonaPoBg.onSnapshotError(gen, '' + e);
    }
  }

  if (document.readyState === 'complete') {
    runVm();
  } else {
    window.addEventListener('load', runVm, { once: true });
  }
})();
</script>
</body>
</html>
""".trimIndent()

        wv.loadDataWithBaseURL("https://www.youtube.com/", html, "text/html", "utf-8", null)
    }

    private fun mintPair(
        videoId: String,
        includeCookies: Boolean,
        callback: (Map<String, Any?>?) -> Unit
    ) {
        val wv = webView
        val vd = visitorData
        if (wv == null || vd.isNullOrEmpty() || !isReady) {
            callback(null)
            return
        }
        val reqId = UUID.randomUUID().toString()
        val timeout = Runnable {
            val removed = pendingMints.remove(reqId)
            removed?.callback?.invoke(null)
        }
        pendingMints[reqId] = PendingMint(videoId, includeCookies, callback, timeout)
        mainHandler.postDelayed(timeout, MINT_TIMEOUT_MS)

        val js = "window.__sonaMintPair(${JSONObject.quote(reqId)}, ${JSONObject.quote(vd)}, ${JSONObject.quote(videoId)});"
        wv.evaluateJavascript(js, null)
    }

    private inner class PoJsBridge {
        @JavascriptInterface
        fun onSnapshot(gen: Int, botguardResponse: String) {
            if (disposed.get()) return
            ioExecutor.execute {
                try {
                    val (itToken, ttlSec) = exchangeIntegrityToken(botguardResponse)
                    mainHandler.post {
                        if (disposed.get() || gen != initGeneration) return@post
                        expiresAtMs = System.currentTimeMillis() +
                            (ttlSec * 1000L) - TTL_SAFETY_MARGIN_MS
                        webView?.evaluateJavascript(
                            "window.__sonaInitMinter(${JSONObject.quote(itToken)});",
                            null
                        )
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "GenerateIT failed: ${e.message}")
                    mainHandler.post { failInitialization(gen) }
                }
            }
        }

        @JavascriptInterface
        fun onSnapshotError(gen: Int, error: String) {
            Log.w(TAG, "BotGuard snapshot error: $error")
            mainHandler.post { failInitialization(gen) }
        }

        @JavascriptInterface
        fun onMinterReady(gen: Int) {
            mainHandler.post {
                if (disposed.get() || gen != initGeneration) return@post
                isInitializing = false
                isReady = true
                initTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
                initTimeoutRunnable = null
                Log.d(TAG, "PO Token minter ready (TTL until $expiresAtMs)")
                val waiters = waitingForInit.toList()
                waitingForInit.clear()
                waiters.forEach { it() }
            }
        }

        @JavascriptInterface
        fun onMinterError(gen: Int, error: String) {
            Log.w(TAG, "PO Token minter init error: $error")
            mainHandler.post { failInitialization(gen) }
        }

        @JavascriptInterface
        fun onMintResult(reqId: String, gvsPoToken: String, playerPoToken: String) {
            mainHandler.post {
                val pending = pendingMints.remove(reqId) ?: return@post
                mainHandler.removeCallbacks(pending.timeoutRunnable)
                val vd = visitorData
                if (gvsPoToken.isEmpty() || playerPoToken.isEmpty() || vd.isNullOrEmpty()) {
                    pending.callback(null)
                    return@post
                }
                val cookie = if (pending.includeCookies) {
                    try {
                        CookieManager.getInstance().getCookie("https://www.youtube.com") ?: ""
                    } catch (_: Exception) {
                        ""
                    }
                } else {
                    ""
                }
                pending.callback(
                    mapOf(
                        "gvsPoToken" to gvsPoToken,
                        "playerPoToken" to playerPoToken,
                        "visitorData" to vd,
                        "cookie" to cookie
                    )
                )
            }
        }
    }

    private fun httpPost(
        urlStr: String,
        body: String,
        headers: Map<String, String>
    ): String {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 6000
            readTimeout = 6000
            doOutput = true
            headers.forEach { (k, v) -> setRequestProperty(k, v) }
        }
        return try {
            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
            if (code !in 200..299) {
                throw IllegalStateException("HTTP $code from $urlStr: ${text.take(180)}")
            }
            text
        } finally {
            conn.disconnect()
        }
    }
}
