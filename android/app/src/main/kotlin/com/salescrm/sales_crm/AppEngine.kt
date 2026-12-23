package com.salescrm.sales_crm

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import android.view.View
import android.view.WindowManager
import android.webkit.WebSettings
import androidx.core.content.FileProvider
import androidx.webkit.UserAgentMetadata
import androidx.webkit.WebSettingsCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi
import java.io.File

/** The one running copy of the app's code, with or without a screen. */
object AppEngine {
    private var engine: FlutterEngine? = null
    var channel: MethodChannel? = null
        private set

    @SuppressLint("StaticFieldLeak") // Cleared when the screen goes.
    var activity: MainActivity? = null
    var visible = false

    /** The alarm rang and the follow-ups have not been looked at yet. */
    var pending = false

    /** Chats exported from WhatsApp that the app has not taken yet. */
    val shared = mutableListOf<Map<String, String>>()

    val running get() = engine != null

    fun get(context: Context): FlutterEngine = engine ?: start(context.applicationContext)

    private fun start(app: Context): FlutterEngine {
        val made = FlutterEngine(app)
        engine = made
        channel = MethodChannel(made.dartExecutor.binaryMessenger, "sales_crm/native").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "call" -> withPermission(Manifest.permission.CALL_PHONE) { granted ->
                        // Without the permission the dialer opens on the number instead.
                        val action = if (granted) Intent.ACTION_CALL else Intent.ACTION_DIAL
                        try {
                            activity!!.startActivity(Intent(action, Uri.parse("tel:" + call.argument<String>("number"))))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "microphone" -> withPermission(Manifest.permission.RECORD_AUDIO) { result.success(it) }

                    "keepAwake" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        val window = activity?.window
                        if (call.arguments == true) window?.addFlags(flag) else window?.clearFlags(flag)
                        result.success(null)
                    }

                    "prepareWebView" -> try {
                        prepareWebView(
                            app,
                            made,
                            call.argument<Number>("id")!!.toLong(),
                            call.argument<String>("profile")!!,
                        )
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("webview", e.message, null)
                    }

                    "schedule" -> {
                        AutoAlarm.save(app, (call.arguments as List<*>).map { (it as Number).toLong() })
                        result.success(null)
                    }

                    "autoPending" -> {
                        result.success(pending)
                        pending = false
                    }

                    "autoDone" -> {
                        app.stopService(Intent(app, AutoService::class.java))
                        result.success(null)
                    }

                    "openFile" -> try {
                        val file = File(call.argument<String>("path")!!)
                        val uri = FileProvider.getUriForFile(app, app.packageName + ".files", file)
                        activity!!.startActivity(
                            Intent(Intent.ACTION_VIEW)
                                .setDataAndType(uri, call.argument<String>("mime") ?: "*/*")
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        // Nothing on this phone opens it.
                        result.success(false)
                    }

                    "watch" -> {
                        WatchService.keep(app, call.arguments == true)
                        result.success(null)
                    }

                    "takeShared" -> {
                        result.success(shared.toList())
                        shared.clear()
                    }

                    "hold" -> {
                        hold(app, call.arguments == true)
                        result.success(null)
                    }

                    "allowBackground" -> {
                        askToStayAwake(app)
                        result.success(null)
                    }

                    else -> result.notImplemented()
                }
            }
        }
        made.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        return made
    }

    private fun withPermission(permission: String, then: (Boolean) -> Unit) {
        activity?.withPermission(permission, then) ?: then(false)
    }

    private var held: PowerManager.WakeLock? = null

    /** Keeps the phone from falling asleep in the middle of the first load, for a while at most. */
    private fun hold(app: Context, on: Boolean) {
        val lock = held ?: app.getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "zbonak:load")
            .apply { setReferenceCounted(false) }
        held = lock
        if (on) lock.acquire(20 * 60_000L) else if (lock.isHeld) lock.release()
    }

    /** Phones put apps to sleep to save the battery, and the alarm's work with them. */
    @SuppressLint("BatteryLife")
    private fun askToStayAwake(app: Context) {
        val power = app.getSystemService(PowerManager::class.java)
        if (power.isIgnoringBatteryOptimizations(app.packageName)) return
        try {
            activity?.startActivity(
                Intent(
                    Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                    Uri.parse("package:" + app.packageName),
                ),
            )
        } catch (_: Exception) {
        }
    }

    /**
     * Gives the web view its own cookies and storage, so every sales account keeps a separate
     * WhatsApp session, and asks for the desktop site, the only one WhatsApp Web has.
     */
    private fun prepareWebView(app: Context, engine: FlutterEngine, id: Long, profile: String) {
        check(WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) { "outdated" }
        val view = checkNotNull(WebViewFlutterAndroidExternalApi.getWebView(engine, id)) { "missing" }
        WebViewCompat.setProfile(view, profile)
        // Without a screen nothing else gives the page a size.
        if (activity == null) {
            val screen = app.resources.displayMetrics
            view.measure(
                View.MeasureSpec.makeMeasureSpec(screen.widthPixels, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(screen.heightPixels, View.MeasureSpec.EXACTLY),
            )
            view.layout(0, 0, screen.widthPixels, screen.heightPixels)
        }

        val major = Regex("Chrome/(\\d+)").find(WebSettings.getDefaultUserAgent(app))?.groupValues?.get(1) ?: "140"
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
}
