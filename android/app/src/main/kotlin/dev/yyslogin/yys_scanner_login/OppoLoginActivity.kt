package dev.yyslogin.yys_scanner_login

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.ConsoleMessage
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.JsPromptResult
import android.webkit.PermissionRequest
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * OPPO 官方网页登录的 Android 宿主。
 *
 * 该 Activity 只负责 WebView / JSBridge / 二次验证子 WebView，并把最终
 * `loginResp` 原样返回 Flutter；OpenAccount 与 GameSDK 在 Dart 侧完成。
 * 所有 token 都不得写入日志。
 */
class OppoLoginActivity : Activity() {
    companion object {
        const val EXTRA_CONFIG = "oppo.config"
        const val EXTRA_LOGIN_RESP = "oppo.login_resp"
        const val EXTRA_ERROR_CODE = "oppo.error_code"
        const val EXTRA_ERROR_MESSAGE = "oppo.error_message"
        const val RESULT_ERROR = 2
        private const val TAG = "OppoLogin"
        private const val BRIDGE_NAME = "OppoNativeBridge"
        private const val CONSOLE_PREFIX = "__OPPO_NATIVE_INVOKE__::"
    }

    private lateinit var config: JSONObject
    private lateinit var mockScript: String
    private lateinit var root: FrameLayout
    private lateinit var mainWebView: WebView
    private lateinit var progress: ProgressBar
    private lateinit var statusLine: TextView

    /** 只保留最近若干条桥接事件，长按标题可复制，便于定位问题。 */
    private val diagnostics = ArrayDeque<String>()

    /** 高频轮询类方法不刷新底部状态栏，但仍会记录到诊断信息。 */
    private val noisyMethods = setOf(
        "vip.reportWebLog",
        "vip.statisticsDCS",
        "vip.getToken",
        "vip.getHeaderJson",
        "vip.setTitle",
        "vip.setClientTitle",
        "vip.operateVisitChain",
        "vip.getVisitSessionInfo"
    )

    private var popupOverlay: FrameLayout? = null
    private var popupWebView: WebView? = null
    private var pendingObservedCallback: PendingCallback? = null
    private var pendingCallExecutorPage: WebView? = null
    private var pendingCallExecutorCallbackId: String = ""
    private var pendingCallExecutorBusinessId: String = ""

    private val handler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private var finished = false

    private data class PendingCallback(val page: WebView, val callbackId: String)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val rawConfig = intent.getStringExtra(EXTRA_CONFIG).orEmpty()
        if (rawConfig.isBlank()) {
            finishWithError("CONFIG", "缺少 OPPO 登录配置")
            return
        }
        config = runCatching { JSONObject(rawConfig) }.getOrElse {
            finishWithError("CONFIG", "OPPO 登录配置格式错误")
            return
        }
        mockScript = runCatching {
            assets.open("oppo_mock.js").bufferedReader(Charsets.UTF_8).use { it.readText() }
        }.getOrElse {
            finishWithError("MOCK", "无法加载 OPPO JSBridge")
            return
        }
        buildLayout()
        setupWebView(mainWebView, popup = false)
        CookieManager.getInstance().setAcceptCookie(true)
        CookieManager.getInstance().removeAllCookies(null)
        CookieManager.getInstance().flush()
        mainWebView.loadUrl(config.optString("startUrl"))
    }

    private fun buildLayout() {
        root = FrameLayout(this)
        root.setBackgroundColor(Color.WHITE)

        val outer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.WHITE)
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), 0, dp(8), 0)
            setBackgroundColor(Color.rgb(245, 247, 246))
        }
        bar.addView(
            TextView(this).apply {
                text = "OPPO 账号登录"
                textSize = 17f
                setTextColor(Color.rgb(28, 32, 30))
                setOnLongClickListener {
                    copyDiagnostics()
                    true
                }
            },
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        )
        bar.addView(
            Button(this).apply {
                text = "关闭"
                setOnClickListener { cancelLogin() }
            },
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )
        outer.addView(
            bar,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(56)
            )
        )

        progress = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100
            progress = 0
        }
        outer.addView(
            progress,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(3)
            )
        )

        mainWebView = WebView(this)
        outer.addView(
            mainWebView,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        )
        root.addView(
            outer,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )

        statusLine = TextView(this).apply {
            textSize = 11f
            setTextColor(Color.rgb(110, 118, 112))
            setPadding(dp(12), dp(2), dp(12), dp(4))
            setBackgroundColor(Color.argb(235, 245, 247, 246))
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
            text = "正在加载 OPPO 登录页…"
        }
        outer.addView(
            statusLine,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )
        setContentView(root)

        val debuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (debuggable) WebView.setWebContentsDebuggingEnabled(true)
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun setupWebView(webView: WebView, popup: Boolean) {
        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            setSupportMultipleWindows(false)
            javaScriptCanOpenWindowsAutomatically = false
            mediaPlaybackRequiresUserGesture = true
            setGeolocationEnabled(false)
            userAgentString = config.optString("ua")
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, true)
        webView.addJavascriptInterface(OppoJsBridge(webView), BRIDGE_NAME)

        val fullScript = buildInjectedScript()
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            runCatching {
                WebViewCompat.addDocumentStartJavaScript(webView, fullScript, setOf("*"))
            }
        }

        webView.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView, url: String?, favicon: android.graphics.Bitmap?) {
                super.onPageStarted(view, url, favicon)
                runCatching { view.evaluateJavascript(fullScript, null) }
            }

            override fun onPageFinished(view: WebView, url: String?) {
                super.onPageFinished(view, url)
                runCatching { view.evaluateJavascript(fullScript, null) }
            }

            override fun onReceivedError(
                view: WebView,
                request: WebResourceRequest,
                error: WebResourceError
            ) {
                super.onReceivedError(view, request, error)
                if (error.errorCode == -3 ||
                    error.errorCode == WebViewClient.ERROR_UNKNOWN
                ) return
                if (!popup && request.isForMainFrame) {
                    finishWithError("NETWORK", error.description?.toString() ?: "OPPO 页面加载失败")
                }
            }

            override fun onReceivedHttpError(
                view: WebView,
                request: WebResourceRequest,
                errorResponse: android.webkit.WebResourceResponse
            ) {
                super.onReceivedHttpError(view, request, errorResponse)
                if (!popup && request.isForMainFrame && errorResponse.statusCode >= 400) {
                    finishWithError(
                        "HTTP",
                        "OPPO 登录页返回 HTTP ${errorResponse.statusCode}"
                    )
                }
            }

            override fun shouldOverrideUrlLoading(
                view: WebView,
                request: WebResourceRequest
            ): Boolean {
                val uri = request.url
                if (uri.scheme == "http" || uri.scheme == "https") return false
                return runCatching {
                    startActivity(Intent(Intent.ACTION_VIEW, uri))
                    true
                }.getOrDefault(true)
            }

            override fun onRenderProcessGone(
                view: WebView,
                detail: RenderProcessGoneDetail
            ): Boolean {
                finishWithError("WEBVIEW", "OPPO 登录页进程异常退出，请重试")
                return true
            }
        }

        webView.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView, newProgress: Int) {
                if (!popup) progress.progress = newProgress
            }

            override fun onConsoleMessage(consoleMessage: ConsoleMessage): Boolean {
                val message = consoleMessage.message().orEmpty()
                if (message.startsWith(CONSOLE_PREFIX)) {
                    onBridgeMessage(view = webView, message = message.substring(CONSOLE_PREFIX.length))
                    return true
                }
                if (consoleMessage.messageLevel() == ConsoleMessage.MessageLevel.ERROR) {
                    pushDiagnostic("console.error " + message.take(160))
                }
                return false
            }

            override fun onJsPrompt(
                view: WebView,
                url: String?,
                message: String?,
                defaultValue: String?,
                result: JsPromptResult
            ): Boolean {
                if (message?.startsWith("rainbow://") == true) {
                    result.confirm("")
                    handleRainbowCall(view, message)
                    return true
                }
                return super.onJsPrompt(view, url, message, defaultValue, result)
            }

            override fun onPermissionRequest(request: PermissionRequest) {
                // 普通登录不需要摄像头/麦克风；人脸核验等场景由页面给出明确错误。
                request.deny()
            }
        }
        webView.setDownloadListener { url, _, _, _, _ ->
            Toast.makeText(this, "OPPO 页面尝试下载：$url", Toast.LENGTH_SHORT).show()
        }
    }

    private inner class OppoJsBridge(private val page: WebView) {
        @JavascriptInterface
        fun postMessage(message: String) {
            handler.post {
                if (!finished) onBridgeMessage(page, message)
            }
        }
    }

    private fun onBridgeMessage(view: WebView, message: String) {
        val data = runCatching { JSONObject(message) }.getOrNull() ?: return
        val method = data.optString("method")
        val callbackId = if (data.isNull("callbackid")) "" else data.opt("callbackid")?.toString().orEmpty()
        val param = toJsonObject(data.opt("param"))
        recordEvent(method, param)
        when (method) {
            "vip.makeToast", "common.toast" -> {
                // 页面自己的提示（例如「系统异常，请稍后重试」）必须让用户看见，
                // 否则流程失败时只会表现为「点了没反应」。
                val content = toastText(param)
                if (content.isNotEmpty()) {
                    Toast.makeText(this, content, Toast.LENGTH_LONG).show()
                    statusLine.text = "页面提示：$content"
                }
            }
            "vip.openAndObserveWebview" -> {
                val content = param?.optString("content").orEmpty()
                if (content.isEmpty()) {
                    emitCallback(view, callbackId, errorPayload("apiObject param content is null or empty"))
                    return
                }
                pendingObservedCallback = PendingCallback(view, callbackId)
                openPopup(content)
            }
            "account.CallMethodExecutor" -> {
                if (param == null) {
                    Log.w(TAG, "CallMethodExecutor without params")
                    return
                }
                pendingCallExecutorPage = view
                pendingCallExecutorCallbackId = callbackId
                pendingCallExecutorBusinessId = param.optString("businessId")
                buildVerificationUrl(param)
            }
            "vip.onFinish" -> {
                if (view === popupWebView) {
                    handlePopupFinish(param)
                } else {
                    captureLoginResp(param)
                }
            }
            "accountExternalSdk.setToken" -> captureLoginResp(param)
            "rainbow.callCommonMethod" -> {
                handleRainbowCall(view, data.optString("url"))
            }
            "common.close" -> {
                Log.d(TAG, "bridge common.close")
                // 子页面主动关闭 = 用户取消验证，必须给主页面一个明确结果，
                // 否则主页面会一直等回调，表现为点完没反应。
                if (view === popupWebView) {
                    emitPopupFailure("已取消安全验证")
                    closePopup(notify = false)
                }
            }
            else -> Log.d(TAG, "unhandled bridge method: $method")
        }
    }

    private fun toastText(param: JSONObject?): String {
        if (param == null) return ""
        for (key in listOf("content", "message", "text", "msg", "toast")) {
            val value = param.optString(key)
            if (value.isNotEmpty()) return value.take(120)
        }
        return ""
    }

    /** 记录桥接事件：方法名 + 参数键，敏感字段只保留键名。 */
    private fun recordEvent(method: String, param: JSONObject?) {
        if (method.isEmpty()) return
        val detail = param?.let { describeParam(it) }.orEmpty()
        val line = if (detail.isEmpty()) method else "$method $detail"
        pushDiagnostic(line)
        if (method !in noisyMethods && ::statusLine.isInitialized) {
            statusLine.text = "桥接：$method"
        }
    }

    private fun pushDiagnostic(line: String) {
        val stamp = java.text.SimpleDateFormat("HH:mm:ss", java.util.Locale.US)
            .format(java.util.Date())
        diagnostics.addLast("$stamp $line")
        while (diagnostics.size > 200) diagnostics.removeFirst()
    }

    private val sensitiveKeys = listOf(
        "token", "ssoid", "password", "passwd", "pwd", "ticket",
        "secret", "cookie", "sign", "captcha"
    )

    private fun describeParam(param: JSONObject): String {
        val parts = mutableListOf<String>()
        for (key in param.keys()) {
            val lower = key.lowercase()
            val value = param.opt(key)
            parts.add(
                if (sensitiveKeys.any { lower.contains(it) } || value is JSONObject || value is JSONArray) {
                    "$key=*"
                } else {
                    "$key=${value.toString().take(60)}"
                }
            )
            if (parts.size >= 6) break
        }
        return if (parts.isEmpty()) "" else parts.joinToString(",", prefix = "{", postfix = "}")
    }

    private fun copyDiagnostics() {
        val text = buildString {
            appendLine("OPPO 登录桥接诊断")
            appendLine("UA: " + config.optString("ua").take(80))
            if (diagnostics.isEmpty()) appendLine("(无事件)")
            for (line in diagnostics) appendLine(line)
        }
        runCatching {
            val manager = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            manager.setPrimaryClip(ClipData.newPlainText("OPPO 登录诊断", text))
            Toast.makeText(this, "诊断信息已复制到剪贴板", Toast.LENGTH_SHORT).show()
        }
    }

    private fun toJsonObject(value: Any?): JSONObject? = when (value) {
        null -> null
        is JSONObject -> value
        is String -> runCatching { JSONObject(value) }.getOrNull()
        else -> null
    }

    private fun captureLoginResp(param: JSONObject?) {
        if (param == null) return
        val loginResp = param.optJSONObject("loginResp") ?: param
        if (loginResp.length() == 0) return
        finishWithOk(loginResp.toString())
    }

    private fun handlePopupFinish(param: JSONObject?) {
        val payload = param ?: JSONObject()
        val data = payload.optJSONObject("data") ?: JSONObject()
        val ticket = data.optString("ticket")
            .ifEmpty { data.optString("ticketNo") }
            .ifEmpty { payload.optString("ticket") }

        // 1) account.CallMethodExecutor：验证子页面结束后要把结果交还给主页面，
        // 除了 ticket 之外还要透传 processToken / action 等字段。
        if (pendingCallExecutorCallbackId.isNotEmpty()) {
            val page = pendingCallExecutorPage ?: mainWebView
            val callbackId = pendingCallExecutorCallbackId
            val success = ticket.isNotEmpty() ||
                data.optBoolean("success") ||
                payload.optString("code") == "200"

            val result = JSONObject()
                .put("businessId", pendingCallExecutorBusinessId)
                .put(
                    "code",
                    if (success) "VERIFY_RESULT_CODE_SUCCESS" else "VERIFY_RESULT_CODE_FAIL"
                )
                .put(
                    "msg",
                    if (success) "success" else payload.optString("msg").ifEmpty { "cancelled" }
                )
                .put("requestCode", "")
                .put("ticket", ticket)
            for (key in data.keys()) {
                if (!result.has(key)) result.put(key, data.opt(key))
            }

            emitCallback(
                page,
                callbackId,
                JSONObject()
                    .put("code", 0)
                    .put("msg", "success!")
                    .put("data", result)
            )
            clearCallExecutorPending()
            closePopup(notify = false)
            refreshMainPage()
            return
        }

        // 2) vip.openAndObserveWebview：把子页面结果整体透传。
        val observed = pendingObservedCallback
        if (observed != null) {
            emitCallback(
                observed.page,
                observed.callbackId,
                JSONObject()
                    .put("code", 0)
                    .put("msg", "success!")
                    .put("data", payload)
            )
            pendingObservedCallback = null
            closePopup(notify = false)
            refreshMainPage()
            return
        }

        // 3) 没有等待方：直接关闭并让主页面刷新，避免一直卡住。
        closePopup(notify = false)
        refreshMainPage()
    }

    private fun openPopup(url: String) {
        if (finished) return
        if (url.isBlank()) {
            Log.w(TAG, "openPopup: empty verification url")
            emitPopupFailure("验证地址为空")
            return
        }
        runCatching {
            val parsed = Uri.parse(url)
            Log.d(TAG, "popup url host=${parsed.host} path=${parsed.path}")
        }
        closePopup(notify = false, clearPending = false)

        val overlay = FrameLayout(this).apply {
            setBackgroundColor(Color.argb(150, 0, 0, 0))
        }
        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.WHITE)
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), 0, dp(8), 0)
            setBackgroundColor(Color.rgb(245, 247, 246))
        }
        bar.addView(
            TextView(this).apply {
                text = "OPPO 安全验证"
                textSize = 16f
                setTextColor(Color.rgb(28, 32, 30))
            },
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        )
        bar.addView(
            Button(this).apply {
                text = "关闭"
                setOnClickListener {
                    emitPopupFailure("已取消安全验证")
                    closePopup(notify = false)
                }
            },
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )
        panel.addView(
            bar,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(52)
            )
        )
        val web = WebView(this)
        panel.addView(
            web,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        )
        overlay.addView(
            panel,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            ).apply {
                setMargins(dp(12), dp(24), dp(12), dp(24))
            }
        )
        root.addView(
            overlay,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )
        popupOverlay = overlay
        popupWebView = web
        setupWebView(web, popup = true)
        web.loadUrl(url)
    }

    private fun closePopup(notify: Boolean, clearPending: Boolean = true) {
        val overlay = popupOverlay
        val web = popupWebView
        popupOverlay = null
        popupWebView = null
        if (overlay != null) {
            runCatching { root.removeView(overlay) }
        }
        if (web != null) {
            runCatching { web.removeJavascriptInterface(BRIDGE_NAME) }
            runCatching { web.stopLoading() }
            runCatching { web.destroy() }
        }
        if (notify) {
            val observed = pendingObservedCallback
            if (observed != null) {
                emitCallback(
                    observed.page,
                    observed.callbackId,
                    JSONObject().put("code", 0).put("msg", "success!").put("data", JSONObject())
                )
                pendingObservedCallback = null
            } else {
                refreshMainPage()
            }
        }
        if (clearPending) clearCallExecutorPending()
    }

    private fun clearCallExecutorPending() {
        pendingCallExecutorPage = null
        pendingCallExecutorCallbackId = ""
        pendingCallExecutorBusinessId = ""
    }

    private fun emitCallback(page: WebView, callbackId: String, payload: JSONObject) {
        if (callbackId.isEmpty()) return
        val script = "window.HeytapJsApi && window.HeytapJsApi.callback(" +
            "${JSONObject.quote(callbackId)}, ${JSONObject.quote(payload.toString())});"
        runCatching { page.evaluateJavascript(script, null) }
    }

    private fun errorPayload(message: String): JSONObject = JSONObject()
        .put("code", 5999)
        .put("msg", message)
        .put("data", JSONObject())

    /** 验证子页面无法打开时，必须给主页面一个失败结果，避免无限等待。 */
    private fun emitPopupFailure(message: String) {
        val observed = pendingObservedCallback
        if (observed != null) {
            emitCallback(observed.page, observed.callbackId, errorPayload(message))
            pendingObservedCallback = null
        }
        if (pendingCallExecutorCallbackId.isNotEmpty()) {
            emitCallback(
                pendingCallExecutorPage ?: mainWebView,
                pendingCallExecutorCallbackId,
                JSONObject()
                    .put("code", 0)
                    .put("msg", "success!")
                    .put(
                        "data",
                        JSONObject()
                            .put("businessId", pendingCallExecutorBusinessId)
                            .put("code", "VERIFY_RESULT_CODE_FAIL")
                            .put("msg", message)
                            .put("requestCode", "")
                    )
            )
            clearCallExecutorPending()
        }
        if (::statusLine.isInitialized) statusLine.text = "无法完成安全验证：$message"
        refreshMainPage()
    }

    private fun refreshMainPage() {
        handler.postDelayed({
            runCatching {
                mainWebView.evaluateJavascript(
                    "if(window.onRefresh){onRefresh()}",
                    null
                )
            }
        }, 50L)
    }

    private fun buildInjectedScript(): String = """
(function () {
  window.android = window.android || {};
  if (!window.android.callCommonMethod) {
    window.android.callCommonMethod = function (url) {
      try {
        if (window.OppoNativeBridge && typeof window.OppoNativeBridge.postMessage === 'function') {
          window.OppoNativeBridge.postMessage(JSON.stringify({
            method: 'rainbow.callCommonMethod',
            url: url
          }));
          return true;
        }
      } catch (e) {}
      return false;
    };
  }
  window.__OPPO_CFG__ = $config;
  $mockScript
})();
""".trimIndent()

    private data class RainbowCall(
        val module: String,
        val callId: String,
        val method: String,
        val query: String
    )

    private fun parseRainbow(url: String): RainbowCall? {
        val prefix = "rainbow://"
        if (!url.startsWith(prefix)) return null
        val rest = url.substring(prefix.length)
        val slash = rest.indexOf('/')
        if (slash <= 0) return null
        val head = rest.substring(0, slash)
        val tail = rest.substring(slash + 1)
        val method = tail.substringBefore('?')
        val query = Uri.decode(tail.substringAfter('?', ""))
        val callId = head.substringAfter(':', "")
        if (callId.isEmpty()) return null
        return RainbowCall(
            module = head.substringBefore(':'),
            callId = callId,
            method = method,
            query = query
        )
    }

    private fun handleRainbowCall(view: WebView, url: String) {
        val call = parseRainbow(url) ?: return
        val param = runCatching { JSONObject(call.query) }.getOrNull() ?: JSONObject()
        val data = JSONObject()
        when (call.method) {
            "getClientContext" -> data.put(
                "data",
                config.optJSONObject("clientContext") ?: JSONObject()
            )
            "getHeaderJson" -> data.put(
                "data",
                config.optJSONObject("vipHeaders")?.toString() ?: "{}"
            )
            "getToken" -> data.put(
                "data",
                JSONObject()
                    .put("ssoid", config.optString("ssoid"))
                    .put("token", config.optString("token"))
                    .put("accountName", "")
                    .put("country", "")
            )
            "getSDKConfig" -> data.put(
                "data",
                config.optJSONObject("sdkConfig") ?: JSONObject()
            )
            "getSupportThirdLoginTypes" -> data.put(
                "data",
                JSONObject().put("loginTypes", JSONArray())
            )
            "isOpLogin" -> data.put(
                "data",
                JSONObject().put("isOpLogin", false)
            )
            "makeToast" -> {
                val content = param.optString("content")
                    .ifEmpty { param.optString("message") }
                if (content.isNotEmpty()) {
                    Toast.makeText(this, content, Toast.LENGTH_SHORT).show()
                }
                data.put("data", JSONObject())
            }
            "openBrowser", "openNewWebView", "openAndObserveWebview" -> {
                val target = param.optString("url")
                    .ifEmpty { param.optString("content") }
                if (target.isNotEmpty()) {
                    runCatching {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(target)))
                    }
                }
                data.put("data", JSONObject())
            }
            "onFinish" -> {
                if (view === popupWebView) {
                    handlePopupFinish(param)
                } else {
                    captureLoginResp(param)
                }
                data.put("data", JSONObject())
            }
            "accountCallMethodExecutor" -> {
                // 旧 Rainbow 页面理论上也可能触发二次验证；复用同一套 URL 构建。
                pendingCallExecutorPage = view
                pendingCallExecutorCallbackId = call.callId
                pendingCallExecutorBusinessId = param.optString("businessId")
                buildVerificationUrl(param)
                data.put("data", JSONObject())
            }
            else -> {
                Log.d(TAG, "rainbow method: ${call.module}.${call.method}")
                data.put("data", JSONObject())
            }
        }
        val response = JSONObject()
            .put("status", JSONObject().put("code", 0).put("msg", "success"))
            .put("data", data.opt("data") ?: JSONObject())
        val script = "window.RainbowBridge && window.RainbowBridge.onComplete(" +
            "${JSONObject.quote(call.callId)}, ${JSONObject.quote(response.toString())});"
        runCatching { view.evaluateJavascript(script, null) }
    }

    private fun buildVerificationUrl(param: JSONObject) {
        executor.execute {
            try {
                val url = doBuildVerificationUrl(param)
                handler.post { openPopup(url) }
            } catch (error: Exception) {
                Log.w(TAG, "verification url failed: ${error.javaClass.simpleName}")
                handler.post {
                    finishWithError("VERIFY_URL", error.message ?: "OPPO 二次验证初始化失败")
                }
            }
        }
    }

    private fun doBuildVerificationUrl(param: JSONObject): String {
        val payload = JSONObject()
            .put("mspBizK", param.optString("bizk"))
            .put("mspBizSec", param.optString("bizs"))
            .put("appId", param.optString("appId").ifEmpty { "3574817" })
            .put("ssoId", "")
            .put("businessId", param.optString("businessId"))
            .put("deviceId", "")
            .put("userToken", "")
            .put("processToken", param.optString("processToken"))
            .put("captchaCode", "")
            .put("envParam", buildEnvParam())
            .put("isBiometricClear", true)
            .put("isLockScreenClear", false)
            .put("validateSdkVersion", "2.2.1")
            .put("duid", config.optString("guid"))
            .put("source", "app")
            .put("bizk", config.optString("bizk"))
            .put("timestamp", System.currentTimeMillis())
        payload.put("sign", signRequest(payload))

        val headers = JSONObject()
        val vip = config.optJSONObject("vipHeaders")
        if (vip != null) {
            for (key in vip.keys()) headers.put(key, vip.opt(key))
        }
        headers.remove("X-Key")
        headers.remove("X-I-V")
        headers.remove("X-Security")
        headers.remove("X-Safety")
        headers.remove("X-Protocol")
        headers.remove("X-Session-Ticket")
        headers.put("Accept", "application/json")
        headers.put("X-Protocol-Ver", "3.0")
        headers.put("X-Protocol-Version", "3.0")
        headers.put("Content-Type", "application/json; charset=UTF-8")
        headers.put("X-Sys-TalkBackState", "false")
        headers.put("X-BusinessSystem", "other")
        headers.put("X-Client-package", "com.heytap.htms")
        headers.put("Ext-Mobile", "///1/CN")
        headers.put("X-Client-DUID", config.optString("guid"))

        val response = postJson(
            "https://client-uc.heytapmobi.com/api/v2/business/authentication/auth",
            payload.toString(),
            headers
        )
        val data = response.optJSONObject("data") ?: response.optJSONObject("result")
        val verificationUrl = data?.optString("verificationUrl").orEmpty()
        if (verificationUrl.isEmpty()) {
            throw IllegalStateException("OPPO 未返回 verificationUrl")
        }
        return verificationUrl
    }

    private fun buildEnvParam(): String {
        val env = JSONObject(config.getJSONObject("envParam").toString())
        val sys = env.optJSONObject("SysInfo") ?: JSONObject()
        val uptime = SystemClock.elapsedRealtime()
        sys.put("curTime", System.currentTimeMillis())
        sys.put("upTime", uptime)
        sys.put("activeTime", uptime)
        return Uri.encode(env.toString())
    }

    private fun postJson(url: String, body: String, headers: JSONObject): JSONObject {
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 15000
            readTimeout = 15000
            doOutput = true
        }
        try {
            for (key in headers.keys()) {
                connection.setRequestProperty(key, headers.opt(key)?.toString().orEmpty())
            }
            connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            val code = connection.responseCode
            val stream = if (code in 200..299) connection.inputStream else connection.errorStream
            val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            if (code !in 200..299) {
                throw IllegalStateException("HTTP $code")
            }
            return JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    private fun signRequest(obj: JSONObject): String {
        val parts = mutableListOf<String>()
        for (key in obj.keys()) {
            if (key == "sign") continue
            val value = obj.opt(key) ?: continue
            if (value == JSONObject.NULL) continue
            if (value is String && value.trim().isEmpty()) continue
            if (value is JSONObject && value.length() == 0) continue
            if (value is JSONArray && value.length() == 0) continue
            parts.add("$key=${javaValue(value)}&")
        }
        parts.sortBy { it.lowercase() }
        val source = parts.joinToString("")
        val digest = MessageDigest.getInstance("MD5")
            .digest("${source}key=6CyfIPKEDKF0RIR3fdtFsQ==".toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }

    private fun javaValue(value: Any?): String = when (value) {
        null, JSONObject.NULL -> "null"
        is Boolean -> if (value) "true" else "false"
        is JSONObject -> {
            val keys = value.keys().asSequence().toList().sorted()
            keys.joinToString(prefix = "{", postfix = "}") { key ->
                "${javaValue(key)}=${javaValue(value.opt(key))}"
            }
        }
        is JSONArray -> (0 until value.length()).joinToString(prefix = "[", postfix = "]") {
            javaValue(value.opt(it))
        }
        else -> value.toString()
    }

    private fun finishWithOk(loginResp: String) {
        if (finished) return
        finished = true
        setResult(
            RESULT_OK,
            Intent().putExtra(EXTRA_LOGIN_RESP, loginResp)
        )
        finish()
    }

    private fun finishWithError(code: String, message: String) {
        if (finished) return
        finished = true
        setResult(
            RESULT_ERROR,
            Intent()
                .putExtra(EXTRA_ERROR_CODE, code)
                .putExtra(EXTRA_ERROR_MESSAGE, message)
        )
        finish()
    }

    private fun cancelLogin() {
        if (finished) return
        finished = true
        setResult(RESULT_CANCELED)
        finish()
    }

    @Deprecated("Android back")
    override fun onBackPressed() {
        if (popupWebView != null) {
            emitPopupFailure("已取消安全验证")
            closePopup(notify = false)
            return
        }
        if (mainWebView.canGoBack()) {
            mainWebView.goBack()
            return
        }
        cancelLogin()
    }

    override fun onDestroy() {
        finished = true
        executor.shutdownNow()
        closePopup(notify = false)
        runCatching { mainWebView.removeJavascriptInterface(BRIDGE_NAME) }
        runCatching { mainWebView.stopLoading() }
        runCatching { mainWebView.destroy() }
        CookieManager.getInstance().removeAllCookies(null)
        CookieManager.getInstance().flush()
        super.onDestroy()
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density + 0.5f).toInt()
}
