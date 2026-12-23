package com.salescrm.sales_crm

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.core.content.ContextCompat

/** Rings shortly before a follow-up that sends itself, also after a restart of the phone. */
class AutoAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val now = System.currentTimeMillis()
        if (intent.action != RING) return arm(context, now - LATE)
        val next = times(context).firstOrNull { it > now - LATE }
        when {
            next == null -> return
            // Open on screen, the app keeps the time by itself.
            AppEngine.visible -> {}
            else -> try {
                ContextCompat.startForegroundService(context, Intent(context, AutoService::class.java))
            } catch (e: Exception) {
                Log.w("AutoAlarm", e)
            }
        }
        // Once more on the minute, should the app have been closed by then; then the ones after.
        if (next!! > now + 30_000) set(context, next) else arm(context, now + 30_000)
    }

    companion object {
        private const val RING = "com.salescrm.sales_crm.RING"

        /** WhatsApp needs this long to open. */
        private const val EARLY = 3 * 60_000L
        private const val LATE = 2 * 3_600_000L

        private fun store(context: Context) = context.getSharedPreferences("auto", Context.MODE_PRIVATE)

        private fun times(context: Context) = store(context).getString("times", "")!!
            .split(',').mapNotNull { it.toLongOrNull() }.sorted()

        fun save(context: Context, times: List<Long>) {
            store(context).edit().putString("times", times.joinToString(",")).apply()
            arm(context, System.currentTimeMillis())
        }

        /** Sets the alarm for the first one after [from]. */
        private fun arm(context: Context, from: Long) {
            val next = times(context).firstOrNull { it > from }
            if (next == null) context.getSystemService(AlarmManager::class.java).cancel(ring(context))
            else set(context, maxOf(next - EARLY, System.currentTimeMillis() + 20_000))
        }

        private fun ring(context: Context) = PendingIntent.getBroadcast(
            context, 0, Intent(context, AutoAlarm::class.java).setAction(RING),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        private fun set(context: Context, at: Long) {
            val alarms = context.getSystemService(AlarmManager::class.java)
            try {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, ring(context))
            } catch (e: SecurityException) {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, ring(context))
            }
        }
    }
}
