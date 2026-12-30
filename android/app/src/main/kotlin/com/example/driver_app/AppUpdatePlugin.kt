// android/app/src/main/kotlin/com/example/driver_app/AppUpdatePlugin.kt
package com.example.driver_app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class AppUpdatePlugin(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        fun registerWith(flutterEngine: FlutterEngine, context: Context) {
            val channel = MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                "com.transitoo.driver/app_update"
            )
            channel.setMethodCallHandler(AppUpdatePlugin(context.applicationContext))
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // ── NEW: reinstall-proof secondary device identity ──
            "getAndroidId" -> {
                val id = Settings.Secure.getString(
                    context.contentResolver, Settings.Secure.ANDROID_ID
                ) ?: ""
                result.success(id)
            }

            "canRequestInstalls" -> {
                val can = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                    context.packageManager.canRequestPackageInstalls()
                else true
                result.success(can)
            }

            "openInstallSettings" -> {
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:" + context.packageName)
                        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        context.startActivity(intent)
                    } else {
                        context.startActivity(
                            Intent(Settings.ACTION_SECURITY_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                    }
                    result.success(true)
                } catch (e: Exception) {
                    result.error("SETTINGS_FAILED", e.message, null)
                }
            }

            "installApk" -> {
                val path = call.argument<String>("path")
                if (path == null) {
                    result.error("NO_PATH", "Missing APK path", null); return
                }
                val file = File(path)
                if (!file.exists()) {
                    result.error("NO_FILE", "APK not found", null); return
                }
                try {
                    val uri = FileProvider.getUriForFile(
                        context, context.packageName + ".updateprovider", file
                    )
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_ACTIVITY_NEW_TASK
                        )
                    }
                    context.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("INSTALL_FAILED", e.message, null)
                }
            }

            else -> result.notImplemented()
        }
    }
}