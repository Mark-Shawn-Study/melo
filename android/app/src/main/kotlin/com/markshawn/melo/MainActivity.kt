package com.markshawn.melo

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.webkit.CookieManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private val overlay by lazy { DesktopLyricOverlay.getInstance(applicationContext) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "melo/webview_cookies"
        ).setMethodCallHandler { call, result ->
            if (call.method == "getCookies") {
                val url = call.argument<String>("url")
                if (url.isNullOrEmpty()) {
                    result.error("invalid_url", "url is empty", null)
                } else {
                    result.success(CookieManager.getInstance().getCookie(url))
                }
            } else {
                result.notImplemented()
            }
        }

        // 设置「设备」页：设备信息与播放路径能力。
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "melo/device_info"
        ).setMethodCallHandler { call, result ->
            if (call.method == "getSnapshot") {
                try {
                    result.success(DeviceInfoProvider.snapshot(this))
                } catch (error: Exception) {
                    result.error("device_info_failed", error.message, null)
                }
            } else {
                result.notImplemented()
            }
        }

        // 通知栏播放控件：Android 13+ 的运行时通知权限。
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "melo/notifications"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(hasNotificationPermission())
                "requestPermission" -> requestNotificationPermission(result)
                else -> result.notImplemented()
            }
        }

        // 桌面歌词：系统级悬浮窗，移植自 1/melo 的实现。
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "melo/desktop_lyric"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkOverlayPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                        !Settings.canDrawOverlays(this)
                    ) {
                        result.error("PERMISSION_DENIED", "Overlay permission not granted", null)
                    } else {
                        result.success(null)
                    }
                }
                "openOverlayPermissionActivity" -> {
                    try {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:$packageName")
                        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                    } catch (_: Exception) {
                        // 兜底：打开应用详情设置页。
                        try {
                            val fallback = Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName")
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(fallback)
                        } catch (_: Exception) {
                        }
                    }
                    result.success(null)
                }
                "show" -> {
                    overlay.show()
                    result.success(null)
                }
                "hide" -> {
                    overlay.hide()
                    result.success(null)
                }
                "updateLyric" -> {
                    val text = call.argument<String>("text") ?: ""
                    val translation = call.argument<String>("translation") ?: ""
                    overlay.updateLyric(text, translation)
                    result.success(null)
                }
                "setDraggable" -> {
                    val value = call.argument<Boolean>("value") ?: false
                    overlay.setDraggable(value)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private var notificationPermissionResult: MethodChannel.Result? = null

    private fun hasNotificationPermission(): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (hasNotificationPermission()) {
            result.success(true)
            return
        }
        // 同一时间只保留一个等待中的申请，避免结果错配。
        if (notificationPermissionResult != null) {
            result.success(false)
            return
        }
        notificationPermissionResult = result
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_PERMISSION_REQUEST_CODE
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != NOTIFICATION_PERMISSION_REQUEST_CODE) {
            return
        }
        val result = notificationPermissionResult ?: return
        notificationPermissionResult = null
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        result.success(granted)
    }

    private companion object {
        const val NOTIFICATION_PERMISSION_REQUEST_CODE = 4311
    }
}
