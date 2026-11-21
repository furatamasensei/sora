package com.yui.yui_companion

import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.provider.AlarmClock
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
    }
}
