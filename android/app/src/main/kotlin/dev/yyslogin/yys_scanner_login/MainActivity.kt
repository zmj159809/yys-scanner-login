package dev.yyslogin.yys_scanner_login

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.DisplayMetrics
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingOppoResult: MethodChannel.Result? = null
    private val oppoRequestCode = 0x4f50

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "yys/device"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                // ANDROID_ID：免权限可读，按「设备 + 用户 + 签名密钥」派生，
                // 卸载重装（签名不变）不会改变，适合做固定 udid。
                // 注意：IMEI / Build.SERIAL 在 Android 10+ 需系统级
                // READ_PRIVILEGED_PHONE_STATE，普通应用读不到，故不使用。
                "androidId" -> result.success(
                    Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID)
                )
                "deviceInfo" -> result.success(
                    mapOf(
                        "androidId" to Settings.Secure.getString(
                            contentResolver,
                            Settings.Secure.ANDROID_ID
                        ),
                        "deviceModel" to Build.MODEL,
                        "osVer" to Build.VERSION.RELEASE,
                        "buildId" to Build.ID,
                        "resolution" to readScreenResolution(),
                    )
                )
                "launchUri" -> {
                    val uriText = call.argument<String>("uri")
                    if (uriText.isNullOrEmpty()) {
                        result.error("ARG", "missing uri", null)
                        return@setMethodCallHandler
                    }
                    val parsed = Uri.parse(uriText)
                    if (parsed.scheme != "neteaseglauthlogin") {
                        result.error("ARG", "unsupported uri scheme", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val intent = Intent(Intent.ACTION_VIEW, parsed).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: ActivityNotFoundException) {
                        result.success(false)
                    } catch (_: SecurityException) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "yys/oppo"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "login" -> {
                    if (pendingOppoResult != null) {
                        result.error("BUSY", "OPPO 登录已在进行中", null)
                        return@setMethodCallHandler
                    }
                    val config = call.argument<String>("config")
                    if (config.isNullOrBlank()) {
                        result.error("ARG", "missing config", null)
                        return@setMethodCallHandler
                    }
                    pendingOppoResult = result
                    try {
                        startActivityForResult(
                            Intent(this, OppoLoginActivity::class.java)
                                .putExtra(OppoLoginActivity.EXTRA_CONFIG, config),
                            oppoRequestCode
                        )
                    } catch (e: Exception) {
                        pendingOppoResult = null
                        result.error("LAUNCH", e.message ?: "无法打开 OPPO 登录页", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == oppoRequestCode) {
            val pending = pendingOppoResult
            pendingOppoResult = null
            if (pending == null) return
            when (resultCode) {
                Activity.RESULT_OK -> pending.success(
                    mapOf(
                        "status" to "ok",
                        "loginResp" to data?.getStringExtra(OppoLoginActivity.EXTRA_LOGIN_RESP).orEmpty()
                    )
                )
                Activity.RESULT_CANCELED -> pending.success(mapOf("status" to "cancelled"))
                else -> pending.success(
                    mapOf(
                        "status" to "error",
                        "code" to data?.getStringExtra(OppoLoginActivity.EXTRA_ERROR_CODE),
                        "message" to data?.getStringExtra(OppoLoginActivity.EXTRA_ERROR_MESSAGE)
                    )
                )
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun readScreenResolution(): String? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bounds = windowManager.maximumWindowMetrics.bounds
                val w = bounds.width()
                val h = bounds.height()
                if (w > 0 && h > 0) "${w}*${h}" else null
            } else {
                val metrics = DisplayMetrics()
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay?.getRealMetrics(metrics)
                if (metrics.widthPixels > 0 && metrics.heightPixels > 0) {
                    "${metrics.widthPixels}*${metrics.heightPixels}"
                } else {
                    null
                }
            }
        } catch (_: Exception) {
            null
        }
    }
}
