package com.salescrm.sales_crm

import android.content.Context
import android.content.pm.PackageManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var nextRequest = 100
    private val waiting = mutableMapOf<Int, (Boolean) -> Unit>()

    // The engine outlives this screen, so that follow-ups can go out without it.
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        val running = AppEngine.running
        val engine = AppEngine.get(context)
        // A notification may have opened this screen on an app that was running already.
        if (running) AppEngine.channel?.invokeMethod("opened", null)
        return engine
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        AppEngine.activity = this
        super.onCreate(savedInstanceState)
    }

    override fun onStart() {
        super.onStart()
        AppEngine.visible = true
    }

    override fun onStop() {
        AppEngine.visible = false
        super.onStop()
    }

    override fun onDestroy() {
        if (AppEngine.activity === this) AppEngine.activity = null
        super.onDestroy()
    }

    fun withPermission(permission: String, then: (Boolean) -> Unit) {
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
