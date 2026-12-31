package com.salescrm.sales_crm

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/** Keeps the linked chats running without a screen, so that a customer's reply is heard of. */
class WatchService : Service() {
    private var awake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!show()) return START_NOT_STICKY
        if (!wanted(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        arm(this)
        if (intent?.action == LOOK) {
            // Long enough for a connection that was asleep to catch up.
            val lock = awake ?: getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "zbonak:watch")
                .apply { setReferenceCounted(false) }
            awake = lock
            lock.acquire(40_000)
        }
        // A new copy of the app starts looking by itself.
        if (AppEngine.running) AppEngine.channel?.invokeMethod("look", null) else AppEngine.get(this)
        return START_STICKY
    }

    private fun show(): Boolean {
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, tr("متابعة الردود", "Watching for replies"), NotificationManager.IMPORTANCE_MIN),
            )
        }
        val note = NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(tr("زبونك متابع ردود عملائك", "Zabonak is watching for customer replies"))
            .setContentIntent(
                PendingIntent.getActivity(
                    this, 0, packageManager.getLaunchIntentForPackage(packageName), PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setOngoing(true)
            .build()
        return try {
            ServiceCompat.startForeground(
                this, 7002, note,
                if (Build.VERSION.SDK_INT >= 34) ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING else 0,
            )
            true
        } catch (e: Exception) {
            // The phone does not allow it just now; the alarm tries again.
            Log.w("WatchService", e)
            stopSelf()
            false
        }
    }

    override fun onDestroy() {
        awake?.release()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "watching"
        const val LOOK = "com.salescrm.sales_crm.LOOK"

        private fun store(context: Context) = context.getSharedPreferences("watch", Context.MODE_PRIVATE)

        fun wanted(context: Context) = store(context).getBoolean("on", false)

        fun keep(context: Context, on: Boolean) {
            store(context).edit().putBoolean("on", on).apply()
            if (on) return start(context, null)
            context.getSystemService(AlarmManager::class.java).cancel(alarm(context))
            context.stopService(Intent(context, WatchService::class.java))
        }

        fun start(context: Context, action: String?) {
            try {
                ContextCompat.startForegroundService(
                    context, Intent(context, WatchService::class.java).setAction(action),
                )
            } catch (e: Exception) {
                Log.w("WatchService", e)
            }
        }

        private fun alarm(context: Context) = PendingIntent.getBroadcast(
            context, 1, Intent(context, WatchAlarm::class.java).setAction(LOOK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        /** Looks again before long even when the phone is fast asleep. */
        fun arm(context: Context) = context.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP, System.currentTimeMillis() + 15 * 60_000L, alarm(context),
        )
    }
}

/** Also brings the service back after a restart of the phone or an update. */
class WatchAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!WatchService.wanted(context)) return
        WatchService.arm(context)
        WatchService.start(context, WatchService.LOOK)
    }
}
