package com.laine.app

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

/**
 * Offline local reminders (AlarmManager + NotificationManager). Dart sends the full list of
 * reminders with their final, already-neutral title and body; this object stores them in
 * app-private preferences so they can be rescheduled after a reboot without opening the vault.
 *
 * Each item: {"id": Int, "title": String, "body": String, "hour": Int, "minute": Int,
 *             "daily": Boolean, "atMillis": Long (one-shot only)}
 */
object Reminders {
    private const val PREFS = "laine_reminders"
    private const val KEY = "items"
    private const val PARTNER_KEY = "partner_items"
    const val CHANNEL = "reminders"
    private val IDS = listOf(1, 2, 3, 4)

    fun replaceAll(context: Context, json: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, json).apply()
        rescheduleAll(context)
    }

    fun rescheduleAll(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        for (id in IDS) alarms.cancel(pending(context, id))
        val items = load(context)
        for (i in 0 until items.length()) schedule(context, alarms, items.getJSONObject(i))
    }

    /** The partner view's own reminder (id 4), kept apart so vault reminders never overwrite it. */
    fun replacePartner(context: Context, json: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(PARTNER_KEY, json).apply()
        rescheduleAll(context)
    }

    /** Clears every scheduled alarm (including Partner id 4), prefs, and posted notifications. */
    fun clearAll(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        if (alarms != null) {
            for (id in IDS) alarms.cancel(pending(context, id))
        }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
        NotificationManagerCompat.from(context).cancelAll()
    }

    private fun read(context: Context, key: String): JSONArray =
        try {
            JSONArray(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(key, "[]"))
        } catch (e: Exception) {
            JSONArray()
        }

    fun load(context: Context): JSONArray {
        val all = read(context, KEY)
        val partner = read(context, PARTNER_KEY)
        for (i in 0 until partner.length()) all.put(partner.getJSONObject(i))
        return all
    }

    fun find(context: Context, id: Int): JSONObject? {
        val items = load(context)
        for (i in 0 until items.length()) if (items.getJSONObject(i).optInt("id") == id) return items.getJSONObject(i)
        return null
    }

    private fun pending(context: Context, id: Int): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            id,
            Intent(context, ReminderReceiver::class.java).putExtra("id", id),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    fun nextTrigger(item: JSONObject, now: Long = System.currentTimeMillis()): Long? {
        if (!item.optBoolean("daily")) {
            val at = item.optLong("atMillis", 0)
            return if (at > now) at else null
        }
        val cal = Calendar.getInstance().apply {
            timeInMillis = now
            set(Calendar.HOUR_OF_DAY, item.optInt("hour"))
            set(Calendar.MINUTE, item.optInt("minute"))
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        if (cal.timeInMillis <= now) cal.add(Calendar.DAY_OF_YEAR, 1)
        return cal.timeInMillis
    }

    fun schedule(context: Context, alarms: AlarmManager, item: JSONObject) {
        val at = nextTrigger(item) ?: return
        // Inexact but battery-friendly; needs no exact-alarm permission.
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending(context, item.optInt("id")))
    }

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = context.getSystemService(NotificationManager::class.java) ?: return
            if (nm.getNotificationChannel(CHANNEL) == null) {
                nm.createNotificationChannel(NotificationChannel(CHANNEL, "Reminders", NotificationManager.IMPORTANCE_DEFAULT))
            }
        }
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra("id", -1)
        val item = Reminders.find(context, id) ?: return
        val allowed = Build.VERSION.SDK_INT < 33 ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        if (allowed) {
            Reminders.ensureChannel(context)
            val open = PendingIntent.getActivity(
                context,
                100 + id,
                Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            // The lock screen always shows the neutral version, whatever the in-app setting.
            val neutralPublic = NotificationCompat.Builder(context, Reminders.CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_reminder)
                .setContentTitle("Reminder")
                .setContentText("Check your notes")
                .build()
            val n = NotificationCompat.Builder(context, Reminders.CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_reminder)
                .setContentTitle(item.optString("title", "Reminder"))
                .setContentText(item.optString("body", "Check your notes"))
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .setPublicVersion(neutralPublic)
                .setContentIntent(open)
                .setAutoCancel(true)
                .build()
            try {
                NotificationManagerCompat.from(context).notify(id, n)
            } catch (e: SecurityException) {
                // Permission revoked between the check and the post; nothing to show.
            }
        }
        if (item.optBoolean("daily")) {
            context.getSystemService(AlarmManager::class.java)?.let { Reminders.schedule(context, it, item) }
        }
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            Reminders.rescheduleAll(context)
        }
    }
}
