package com.yui.yui_companion

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.provider.AlarmClock
import android.provider.CalendarContract
import java.util.TimeZone
import android.os.SystemClock
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Media keys reach whatever app is playing (Spotify, YouTube Music…) without extra permissions.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yui/media").setMethodCallHandler { call, result ->
            val key = when (call.argument<String>("aksi")) {
                "putar" -> KeyEvent.KEYCODE_MEDIA_PLAY
                "jeda" -> KeyEvent.KEYCODE_MEDIA_PAUSE
                "berikutnya" -> KeyEvent.KEYCODE_MEDIA_NEXT
                "sebelumnya" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
                else -> null
            }
            if (key == null) {
                result.error("aksi", "aksi tidak dikenal", null)
                return@setMethodCallHandler
            }
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val t = SystemClock.uptimeMillis()
            am.dispatchMediaKeyEvent(KeyEvent(t, t, KeyEvent.ACTION_DOWN, key, 0))
            am.dispatchMediaKeyEvent(KeyEvent(t, t, KeyEvent.ACTION_UP, key, 0))
            result.success(true)
        }
        // Alarms go to the phone's own Clock app (rings on the lock screen); SKIP_UI keeps it out of sight.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yui/alarm").setMethodCallHandler { call, result ->
            try {
                val i = Intent(AlarmClock.ACTION_SET_ALARM).apply {
                    putExtra(AlarmClock.EXTRA_HOUR, call.argument<Int>("hour")!!)
                    putExtra(AlarmClock.EXTRA_MINUTES, call.argument<Int>("minute")!!)
                    putExtra(AlarmClock.EXTRA_SKIP_UI, true)
                    call.argument<String>("label")?.takeIf { it.isNotEmpty() }?.let { putExtra(AlarmClock.EXTRA_MESSAGE, it) }
                    call.argument<List<Int>>("days")?.takeIf { it.isNotEmpty() }?.let { putExtra(AlarmClock.EXTRA_DAYS, ArrayList(it)) }
                }
                if (i.resolveActivity(packageManager) == null) throw Exception("tidak ada app Jam yang menerima alarm")
                // No NEW_TASK: the Clock's handler stacks on Sora's task and finishing it returns to Sora
                // (with NEW_TASK it joined the Clock's task and left the alarm list in front).
                startActivity(i)
                result.success(true)
            } catch (e: Exception) {
                result.error("alarm", e.message, null)
            }
        }
        // Calendar straight from Android's CalendarContract (covers Google Calendar accounts synced to the
        // phone); the device_calendar plugin no longer builds with current Gradle.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yui/calendar").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "events" -> result.success(events(call.argument<Long>("from")!!, call.argument<Long>("to")!!))
                    "add" -> result.success(
                        add(call.argument<String>("title")!!, call.argument<Long>("start")!!, call.argument<Long>("end")!!, call.argument<String>("location") ?: "",
                            call.argument<Int>("remindMinutes"))
                    )
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("calendar", e.message, null)
            }
        }
    }

    private fun events(from: Long, to: Long): List<Map<String, Any?>> {
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also {
            ContentUris.appendId(it, from)
            ContentUris.appendId(it, to)
        }.build()
        val cols = arrayOf(CalendarContract.Instances.TITLE, CalendarContract.Instances.BEGIN, CalendarContract.Instances.END,
            CalendarContract.Instances.EVENT_LOCATION, CalendarContract.Instances.ALL_DAY)
        val out = mutableListOf<Map<String, Any?>>()
        contentResolver.query(uri, cols, null, null, "${CalendarContract.Instances.BEGIN} ASC")?.use { c ->
            while (c.moveToNext()) {
                out.add(mapOf("title" to c.getString(0), "begin" to c.getLong(1), "end" to c.getLong(2),
                    "location" to c.getString(3), "allDay" to (c.getInt(4) == 1)))
            }
        }
        return out
    }

    /** Adds to the primary writable calendar, with a notification [remindMinutes] before when given; returns its name. */
    private fun add(title: String, start: Long, end: Long, location: String, remindMinutes: Int?): String {
        val cols = arrayOf(CalendarContract.Calendars._ID, CalendarContract.Calendars.CALENDAR_DISPLAY_NAME, CalendarContract.Calendars.IS_PRIMARY)
        val where = "${CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL} >= ${CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR}"
        var id = -1L
        var name = ""
        contentResolver.query(CalendarContract.Calendars.CONTENT_URI, cols, where, null, null)?.use { c ->
            while (c.moveToNext()) {
                if (id < 0 || c.getInt(2) == 1) {
                    id = c.getLong(0)
                    name = c.getString(1) ?: ""
                }
            }
        }
        if (id < 0) throw Exception("tidak ada kalender yang bisa ditulisi")
        val v = ContentValues().apply {
            put(CalendarContract.Events.CALENDAR_ID, id)
            put(CalendarContract.Events.TITLE, title)
            put(CalendarContract.Events.DTSTART, start)
            put(CalendarContract.Events.DTEND, end)
            put(CalendarContract.Events.EVENT_LOCATION, location)
            put(CalendarContract.Events.EVENT_TIMEZONE, TimeZone.getDefault().id)
        }
        val event = contentResolver.insert(CalendarContract.Events.CONTENT_URI, v) ?: throw Exception("gagal menyimpan acara")
        if (remindMinutes != null) {
            val r = ContentValues().apply {
                put(CalendarContract.Reminders.EVENT_ID, ContentUris.parseId(event))
                put(CalendarContract.Reminders.MINUTES, remindMinutes)
                put(CalendarContract.Reminders.METHOD, CalendarContract.Reminders.METHOD_ALERT)
            }
            contentResolver.insert(CalendarContract.Reminders.CONTENT_URI, r) ?: throw Exception("gagal memasang pengingat")
        }
        return name
    }
}
