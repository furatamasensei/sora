package org.atomiklabs.sora

import android.app.role.RoleManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.media.AudioManager
import android.provider.AlarmClock
import android.os.SystemClock
import android.service.voice.VoiceInteractionSession
import android.util.Log
import android.view.KeyEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterSurfaceView
import android.view.Surface
import android.view.SurfaceHolder
import android.view.View
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        /** The running Sora (Flutter + Rust): the assistant card talks to it, so there is one brain. */
        var engine: FlutterEngine? = null
    }

    /**
     * One engine for the app's whole life, not the activity's: swiping Sora out of Recents destroyed the engine while
     * the process lived on (foreground service), leaving Sora half-dead and the assistant card with nothing to talk to.
     */
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        engine ?: FlutterEngine(context.applicationContext).also { engine = it }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        warnIfUnusualDevice()
        preferFastestRefresh()
    }

    /**
     * Flutter draws into one SurfaceView, and Android 15+ runs a SurfaceView at its "normal" frame rate category (60 Hz
     * here) whatever the panel does: profiled at 16.3 ms frames on a 120 Hz screen in every feature. The view asks for
     * the high category and its surface votes for the panel's fastest rate; an idle Flutter draws nothing, so the vote
     * costs only while something moves.
     */
    override fun onFlutterSurfaceViewCreated(flutterSurfaceView: FlutterSurfaceView) {
        super.onFlutterSurfaceViewCreated(flutterSurfaceView)
        if (Build.VERSION.SDK_INT >= 35) flutterSurfaceView.setRequestedFrameRate(View.REQUESTED_FRAME_RATE_CATEGORY_HIGH)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        flutterSurfaceView.holder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) = vote(holder)
            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) = vote(holder)
            override fun surfaceDestroyed(holder: SurfaceHolder) {}
            private fun vote(holder: SurfaceHolder) {
                val fastest = display?.supportedModes?.maxOfOrNull { it.refreshRate } ?: return
                if (holder.surface.isValid) holder.surface.setFrameRate(fastest, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT)
            }
        })
    }

    /**
     * The screen's fastest refresh at its current resolution: without asking, the phone ran Sora at 60 Hz on its
     * 120 Hz panel (profiled: frames every 16.3 ms), so scrolling and the orb moved at half the screen's smoothness.
     */
    private fun preferFastestRefresh() {
        @Suppress("DEPRECATION")
        val display = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else windowManager.defaultDisplay) ?: return
        val now = display.mode
        val fastest = display.supportedModes
            .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
            .maxByOrNull { it.refreshRate } ?: return
        if (fastest.modeId != now.modeId) {
            window.attributes = window.attributes.also { it.preferredDisplayModeId = fastest.modeId }
        }
    }

    /** A rooted phone or an emulator only gets a log line: the owner may have a good reason, and nothing here blocks. */
    private fun warnIfUnusualDevice() {
        val fingerprint = Build.FINGERPRINT.lowercase()
        val model = Build.MODEL.lowercase()
        val emulator = fingerprint.startsWith("generic") || fingerprint.contains("emulator") ||
            model.contains("sdk_gphone") || model.contains("goldfish") || model.contains("ranchu")
        val su = listOf("/system/bin/su", "/system/xbin/su", "/sbin/su", "/su/bin/su").any { java.io.File(it).exists() }
        val rooted = su || Build.TAGS?.contains("test-keys") == true
        if (emulator || rooted) Log.w("Sora", "unusual device: emulator=$emulator rooted=$rooted")
    }

    private fun isAssistantRole(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            getSystemService(RoleManager::class.java)?.isRoleHeld(RoleManager.ROLE_ASSISTANT) == true
        } else {
            SoraAssistService.current != null
        }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        engine = flutterEngine
        // The assistant: its settings row, and the card's view (Dart → SoraSession).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sora/assist").setMethodCallHandler { call, result ->
            when (call.method) {
                "isAssistant" -> result.success(isAssistantRole())
                "showCard" -> {
                    val assistant = isAssistantRole()
                    val service = SoraAssistService.current
                    Log.i("sora", "showCard assistant=$assistant serviceReady=${service != null} cardOpen=${SoraSession.current != null}")
                    if (!assistant || service == null) {
                        result.success(false)
                    } else if (SoraSession.current != null) {
                        result.success(true)
                    } else {
                        try {
                            val args = Bundle().apply { putBoolean("wake", true) }
                            val flags = VoiceInteractionSession.SHOW_WITH_ASSIST or VoiceInteractionSession.SHOW_WITH_SCREENSHOT
                            service.showSession(args, flags)
                            result.success(true)
                        } catch (e: Exception) {
                            Log.w("sora", "showCard failed: ${e.message}")
                            result.success(false)
                        }
                    }
                }
                "openAssistantSettings" -> {
                    // apps can't request the assistant role: the user picks Sora on the system's page
                    val tries = listOf(Settings.ACTION_VOICE_INPUT_SETTINGS, Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS, Settings.ACTION_SETTINGS)
                    val i = tries.map { Intent(it) }.first { it.resolveActivity(packageManager) != null }
                    startActivity(i)
                    result.success(true)
                }
                "view" -> {
                    @Suppress("UNCHECKED_CAST")
                    SoraSession.current?.render(call.arguments as Map<String, String?>)
                    result.success(null)
                }
                "level" -> {
                    SoraSession.current?.level(call.arguments)
                    result.success(null)
                }
                "close" -> {
                    SoraSession.current?.dismiss() // the conversation ended: closes with the animation
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Media keys reach whatever app is playing (Spotify, YouTube Music…) without extra permissions.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sora/media").setMethodCallHandler { call, result ->
            val key = when (call.argument<String>("aksi")) {
                "putar" -> KeyEvent.KEYCODE_MEDIA_PLAY
                "jeda" -> KeyEvent.KEYCODE_MEDIA_PAUSE
                "berikutnya" -> KeyEvent.KEYCODE_MEDIA_NEXT
                "sebelumnya" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
                else -> null
            }
            if (key == null) {
                result.error("unknown_action", "unknown action", null)
                return@setMethodCallHandler
            }
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val t = SystemClock.uptimeMillis()
            am.dispatchMediaKeyEvent(KeyEvent(t, t, KeyEvent.ACTION_DOWN, key, 0))
            am.dispatchMediaKeyEvent(KeyEvent(t, t, KeyEvent.ACTION_UP, key, 0))
            result.success(true)
        }
        // A page showing a one-time QR (pairing, computer sign-in) blanks screenshots and the Recents thumbnail.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sora/secure").setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> {
                    if (call.arguments == true) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Alarms go to the phone's own Clock app (rings on the lock screen); SKIP_UI keeps it out of sight.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sora/alarm").setMethodCallHandler { call, result ->
            try {
                val i = Intent(AlarmClock.ACTION_SET_ALARM).apply {
                    putExtra(AlarmClock.EXTRA_HOUR, call.argument<Int>("hour")!!)
                    putExtra(AlarmClock.EXTRA_MINUTES, call.argument<Int>("minute")!!)
                    putExtra(AlarmClock.EXTRA_SKIP_UI, true)
                    call.argument<String>("label")?.takeIf { it.isNotEmpty() }?.let { putExtra(AlarmClock.EXTRA_MESSAGE, it) }
                    call.argument<List<Int>>("days")?.takeIf { it.isNotEmpty() }?.let { putExtra(AlarmClock.EXTRA_DAYS, ArrayList(it)) }
                }
                // a stable code: the app turns it into a sentence for Sora in the user's language
                if (i.resolveActivity(packageManager) == null) {
                    result.error("no_clock_app", "no clock app on this phone", null)
                    return@setMethodCallHandler
                }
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
