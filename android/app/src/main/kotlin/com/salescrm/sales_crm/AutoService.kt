package com.salescrm.sales_crm

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/** Keeps the phone and the app awake for the minutes it takes to send a follow-up. */
class AutoService : Service() {
    private var awake: PowerManager.WakeLock? = null
    private val handler = Handler(Looper.getMainLooper())

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, tr("إرسال المتابعات", "Sending follow-ups"), NotificationManager.IMPORTANCE_LOW),
            )
        }
        val note = NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(tr("زبونك بيبعت متابعة", "Zabonak is sending a follow-up"))
            .setOngoing(true)
            .build()
        ServiceCompat.startForeground(
            this, 7001, note,
            if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0,
        )
        if (awake == null) {
            awake = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "zbonak:auto")
                .apply { setReferenceCounted(false) }
        }
        awake!!.acquire(LONGEST)
        handler.removeCallbacksAndMessages(null)
        handler.postDelayed({ stopSelf() }, LONGEST)

        if (AppEngine.running) {
            AppEngine.channel?.invokeMethod("auto", null)
        } else {
            // Asked for by the app once it is up.
            AppEngine.pending = true
            AppEngine.get(this)
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        awake?.release()
        super.onDestroy()
    }

    private companion object {
        const val CHANNEL = "auto_sending"
        const val LONGEST = 15 * 60_000L
    }
}
