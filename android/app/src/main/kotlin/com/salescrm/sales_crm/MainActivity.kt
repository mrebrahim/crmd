package com.salescrm.sales_crm

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.view.WindowManager
import android.webkit.WebSettings
import androidx.webkit.UserAgentMetadata
import androidx.webkit.WebSettingsCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

class MainActivity : FlutterActivity() {
    private var nextRequest = 100
    private val waiting = mutableMapOf<Int, (Boolean) -> Unit>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sales_crm/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "call" -> withPermission(Manifest.permission.CALL_PHONE) { granted ->
                        // Without the permission the dialer opens on the number instead.
                        val action = if (granted) Intent.ACTION_CALL else Intent.ACTION_DIAL
                        try {
                            startActivity(Intent(action, Uri.parse("tel:" + call.argument<String>("number"))))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "microphone" -> withPermission(Manifest.permission.RECORD_AUDIO) { result.success(it) }

                    "keepAwake" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                        result.success(null)
                    }

                    "prepareWebView" -> try {
                        prepareWebView(
                            flutterEngine,
                            call.argument<Number>("id")!!.toLong(),
                            call.argument<String>("profile")!!,
                        )
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("webview", e.message, null)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Gives the web view its own cookies and storage, so every sales account keeps a separate
     * WhatsApp session, and asks for the desktop site, the only one WhatsApp Web has.
     */
    private fun prepareWebView(engine: FlutterEngine, id: Long, profile: String) {
        check(WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) { "outdated" }
        val view = checkNotNull(WebViewFlutterAndroidExternalApi.getWebView(engine, id)) { "missing" }
        WebViewCompat.setProfile(view, profile)

        val major = Regex("Chrome/(\\d+)").find(WebSettings.getDefaultUserAgent(this))?.groupValues?.get(1) ?: "140"
        view.settings.userAgentString =
            "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/$major.0.0.0 Safari/537.36"
        if (WebViewFeature.isFeatureSupported(WebViewFeature.USER_AGENT_METADATA)) {
            val brand = UserAgentMetadata.BrandVersion.Builder()
                .setBrand("Chromium").setMajorVersion(major).setFullVersion("$major.0.0.0").build()
            WebSettingsCompat.setUserAgentMetadata(
                view.settings,
                UserAgentMetadata.Builder()
                    .setBrandVersionList(listOf(brand))
                    .setFullVersion("$major.0.0.0")
                    .setPlatform("Linux").setPlatformVersion("").setArchitecture("x86").setModel("")
                    .setMobile(false)
                    .build(),
            )
        }
    }

    private fun withPermission(permission: String, then: (Boolean) -> Unit) {
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) return then(true)
        val code = nextRequest++
        waiting[code] = then
        requestPermissions(arrayOf(permission), code)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        val then = waiting.remove(code)
            ?: return super.onRequestPermissionsResult(code, permissions, results)
        then(results.firstOrNull() == PackageManager.PERMISSION_GRANTED)
    }
}
