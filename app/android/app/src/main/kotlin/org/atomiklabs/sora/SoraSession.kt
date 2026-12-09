package org.atomiklabs.sora

import android.app.assist.AssistContent
import android.app.assist.AssistStructure
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.voice.VoiceInteractionSession
import android.util.Log
import android.view.View
import android.view.ViewGroup
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/**
 * The assistant gesture's card: a small panel at the bottom over whatever app is on screen (that app stays visible).
 * It collects that screen (screenshot, visible text, the app's web link), hands it to the running Sora over
 * `sora/assist`, and shows what Sora hears and says. Sora's brain is the app's own (Flutter + Rust), never a copy.
 * Contract: specs/002-default-assistant/contracts/assist-channel.md.
 */
class SoraSession(context: Context) : VoiceInteractionSession(context) {
    companion object {
        /** The open card, for the `view`/`close` calls MainActivity receives from Dart. */
        var current: SoraSession? = null

        /** The card's engine, kept for the app's life so the card opens at once after the first time. */
        private var cardEngine: FlutterEngine? = null

        private fun cardEngine(context: Context): FlutterEngine = cardEngine ?: FlutterEngineGroup(context.applicationContext)
            .createAndRunEngine(
                FlutterEngineGroup.Options(context.applicationContext)
                    .setDartEntrypoint(DartExecutor.DartEntrypoint(FlutterInjector.instance().flutterLoader().findAppBundlePath(), "assistCard"))
                    .setAutomaticallyRegisterPlugins(false), // draws only: the app's plugins belong to the main engine
            ).also { cardEngine = it }

        private fun cardChannel(e: FlutterEngine) = MethodChannel(e.dartExecutor.binaryMessenger, "sora/card")
    }

    private var jpeg: ByteArray? = null
    private var screenText = ""
    private var url: String? = null
    private var gotShot = false
    private var gotAssist = false
    private var started = false
    private var fromWake = false
    private val main = Handler(Looper.getMainLooper())

    private var flutter: FlutterView? = null
    private var lastView: Map<String, String?> = mapOf("state" to "listening", "heard" to "", "reply" to "", "note" to "")

    override fun onCreate() {
        super.onCreate()
        window?.window?.let { w ->
            w.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            // the whole screen, under the status and navigation bars: the glow runs along the screen's edges
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) w.setDecorFitsSystemWindows(false)
            w.statusBarColor = Color.TRANSPARENT
            w.navigationBarColor = Color.TRANSPARENT
            w.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
    }

    /** The card is Flutter (assist_card.dart) on its own small engine, drawn see-through over the app below. */
    override fun onCreateContentView(): View {
        val engine = cardEngine(context)
        cardChannel(engine).setMethodCallHandler { call, result ->
            when (call.method) {
                "close" -> current?.close()
                "type" -> MainActivity.engine?.let { MethodChannel(it.dartExecutor.binaryMessenger, "sora/assist").invokeMethod("type", call.arguments) }
                "openUrl" -> current?.openUrl(call.arguments as? String)
                "openCamera" -> current?.openCamera()
                "ready" -> current?.let { it.send("view", it.lastView) } // the card's first frame missed what came before
            }
            result.success(null)
        }
        // a SurfaceView, not a TextureView: TextureView hands every frame through the main thread, and while the
        // keyboard animated (main thread busy) each frame's submit waited 27-37 ms (measured)
        val view = FlutterView(context, FlutterSurfaceView(context, true))
        view.attachToFlutterEngine(engine)
        engine.lifecycleChannel.appIsResumed()
        flutter = view
        return view
    }

    private fun send(method: String, args: Any?) {
        cardEngine?.let { cardChannel(it).invokeMethod(method, args) }
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        Log.i("sora", "assist session show flags=$showFlags")
        current = this
        dismissing = false
        cardEngine?.lifecycleChannel?.appIsResumed()
        render(mapOf("state" to "listening", "heard" to "", "reply" to "", "note" to "")) // the kept card starts empty
        send("reset", null)
        jpeg = null; screenText = ""; url = null; gotShot = false; gotAssist = false; started = false
        fromWake = args?.getBoolean("wake", false) == true
        // the screenshot and the screen's text arrive separately; go with what came within a moment
        main.postDelayed({ start() }, 700)
    }

    override fun onHandleScreenshot(screenshot: Bitmap?) {
        jpeg = screenshot?.let { toJpeg(it) } // null: a protected screen, or screenshot access off
        gotShot = true
        if (gotAssist) start()
    }

    override fun onHandleAssist(state: AssistState) {
        state.assistStructure?.let { screenText = textOf(it) }
        state.assistContent?.webUri?.toString()?.takeIf { it.startsWith("http") }?.let { url = it }
        gotAssist = true
        if (gotShot) start()
    }

    @Deprecated("before Android 10")
    override fun onHandleAssist(data: Bundle?, structure: AssistStructure?, content: AssistContent?) {
        structure?.let { screenText = textOf(it) }
        content?.webUri?.toString()?.takeIf { it.startsWith("http") }?.let { url = it }
        gotAssist = true
        if (gotShot) start()
    }

    private fun start() {
        if (started) return
        started = true
        val engine = MainActivity.engine
        if (engine == null) {
            // Sora is not running (just booted): open it (the only activity start allowed from here); the system hides
            // the card as the app comes up. No finish() here: right after this start it left the session stuck (seen).
            render(mapOf("state" to "listening", "heard" to "", "reply" to "", "note" to "Membuka Sora…"))
            startAssistantActivity(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return
        }
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "sora/assist")
        channel.invokeMethod("start", mapOf("jpeg" to jpeg, "text" to screenText, "url" to url, "wake" to fromWake))
    }

    override fun onCloseSystemDialogs() {
        Log.i("sora", "assist session closeSystemDialogs")
        super.onCloseSystemDialogs()
    }

    /**
     * Ends the session, not just hides it. Seen on this phone: after hide() from a tap, onHide never came and the
     * system kept the hidden session as "shown", so every later power long-press opened nothing.
     */
    fun close() {
        stopBrain()
        finish()
    }

    private var dismissing = false

    /** Closes with the card's closing animation (assist_card.dart calls back `close`); ends anyway if it never does. */
    fun dismiss() {
        if (dismissing) return
        dismissing = true
        send("dismiss", null)
        main.postDelayed({ close() }, 800)
    }

    override fun onBackPressed() = dismiss()

    override fun onHide() {
        super.onHide()
        Log.i("sora", "assist session hide (started=$started)")
        stopBrain()
        // a hidden card draws nothing. Back only hides the session (no onDestroy): the card engine kept rendering in
        // the background, 79% of a core on its raster thread and half the main thread (measured)
        send("hidden", null) // hidden without the closing animation (Home): the next card starts from nothing
        cardEngine?.lifecycleChannel?.appIsPaused()
    }

    override fun onDestroy() {
        Log.i("sora", "assist session destroy")
        stopBrain()
        flutter?.detachFromFlutterEngine()
        flutter = null
        cardEngine?.lifecycleChannel?.appIsPaused()
        super.onDestroy()
    }

    /** Releases the session's mic and drops the screen (once). */
    private fun stopBrain() {
        if (current === this) current = null
        main.removeCallbacksAndMessages(null)
        if (started) MainActivity.engine?.let { MethodChannel(it.dartExecutor.binaryMessenger, "sora/assist").invokeMethod("stop", null) }
        started = false
        fromWake = false
        jpeg = null; screenText = ""; url = null // the screen leaves with the card
    }

    /** Sora's view from Dart (state, what it heard, its reply, a note), passed on to the card. */
    fun render(v: Map<String, String?>) {
        lastView = v
        send("view", v)
    }

    /** Voice levels for the card's orb and edge glow. */
    fun level(v: Any?) = send("level", v)

    private fun openUrl(url: String?) {
        if (url == null || (!url.startsWith("https://") && !url.startsWith("http://"))) return
        try {
            startAssistantActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            Log.w("sora", "openUrl failed: ${e.message}")
        }
    }

    private fun openCamera() {
        MainActivity.engine?.let { MethodChannel(it.dartExecutor.binaryMessenger, "sora/assist").invokeMethod("openCamera", null) }
        try {
            startAssistantActivity(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            Log.w("sora", "openCamera failed: ${e.message}")
        }
        close()
    }

    private fun toJpeg(b: Bitmap): ByteArray {
        val scale = 1280f / maxOf(b.width, b.height)
        val s = if (scale < 1f) Bitmap.createScaledBitmap(b, (b.width * scale).toInt(), (b.height * scale).toInt(), true) else b
        return ByteArrayOutputStream().use { s.compress(Bitmap.CompressFormat.JPEG, 80, it); it.toByteArray() }
    }

    /** The visible text of the screen (labels, content descriptions), up to 4,000 characters. */
    private fun textOf(s: AssistStructure): String {
        val out = StringBuilder()
        fun walk(n: AssistStructure.ViewNode) {
            if (out.length > 4000 || n.visibility != View.VISIBLE) return
            n.text?.toString()?.trim()?.takeIf { it.isNotEmpty() }?.let { out.append(it).append('\n') }
                ?: n.contentDescription?.toString()?.trim()?.takeIf { it.isNotEmpty() }?.let { out.append(it).append('\n') }
            for (i in 0 until n.childCount) walk(n.getChildAt(i))
        }
        for (i in 0 until s.windowNodeCount) walk(s.getWindowNodeAt(i).rootViewNode)
        return out.toString().take(4000)
    }
}
