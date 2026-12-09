package dev.yyslogin.yys_scanner_login

import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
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
                else -> result.notImplemented()
            }
        }
    }
}
