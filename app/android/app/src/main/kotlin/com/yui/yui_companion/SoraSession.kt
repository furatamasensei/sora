package com.yui.yui_companion

import android.animation.ObjectAnimator
import android.animation.ValueAnimator
import android.app.assist.AssistContent
import android.app.assist.AssistStructure
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.voice.VoiceInteractionSession
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/**
 * The assistant gesture's card: a small panel at the bottom over whatever app is on screen (that app stays visible).
 * It collects that screen (screenshot, visible text, the app's web link), hands it to the running Sora over
 * `yui/assist`, and shows what Sora hears and says. Sora's brain is the app's own (Flutter + Rust), never a copy.
 * Contract: specs/002-default-assistant/contracts/assist-channel.md.
 */
class SoraSession(context: Context) : VoiceInteractionSession(context) {
    companion object {
        /** The open card, for the `view`/`close` calls MainActivity receives from Dart. */
        var current: SoraSession? = null
    }

    private var jpeg: ByteArray? = null
    private var screenText = ""
    private var url: String? = null
    private var gotShot = false
    private var gotAssist = false
    private var started = false
    private val main = Handler(Looper.getMainLooper())

    private lateinit var ring: View
    private lateinit var status: TextView
    private lateinit var heard: TextView
    private lateinit var reply: TextView
    private var pulse: ObjectAnimator? = null

    private fun dp(v: Float) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, context.resources.displayMetrics)

    override fun onCreate() {
        super.onCreate()
        window?.window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
    }

    override fun onCreateContentView(): View {
        val root = FrameLayout(context)
        // a tap above the card closes it, like other assistants
        root.setOnClickListener { close() }
        val card = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            val p = dp(20f).toInt()
            setPadding(p, p, p, p)
            background = GradientDrawable().apply {
                cornerRadius = dp(28f)
                setColor(Color.parseColor("#1D1B20"))
            }
            isClickable = true // taps on the card stay on it
        }
        val top = LinearLayout(context).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        ring = View(context).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setStroke(dp(3f).toInt(), Color.parseColor("#C9B8FF"))
                setColor(Color.TRANSPARENT)
            }
            layoutParams = LinearLayout.LayoutParams(dp(28f).toInt(), dp(28f).toInt())
        }
        status = text(16f, "#E6E0E9").apply { setPadding(dp(12f).toInt(), 0, 0, 0) }
        val close = text(20f, "#CAC4D0").apply {
            this.text = "✕"
            contentDescription = "Tutup"
            setPadding(dp(12f).toInt(), 0, dp(4f).toInt(), 0)
            setOnClickListener { close() }
        }
        top.addView(ring)
        top.addView(status, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        top.addView(close)
        heard = text(14f, "#CAC4D0").apply { setPadding(0, dp(12f).toInt(), 0, 0) }
        reply = text(17f, "#E6E0E9").apply { setPadding(0, dp(8f).toInt(), 0, 0) }
        val scroll = ScrollView(context).apply { addView(reply) }
        card.addView(top)
        card.addView(heard)
        card.addView(scroll, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        val m = dp(12f).toInt()
        root.addView(card, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM).apply {
            setMargins(m, m, m, m + dp(8f).toInt())
        })
        // the reply never pushes the card past ~40% of the screen
        scroll.layoutParams.height = ViewGroup.LayoutParams.WRAP_CONTENT
        reply.maxHeight = (context.resources.displayMetrics.heightPixels * 0.4).toInt()
        render(mapOf("state" to "listening", "heard" to "", "reply" to "", "note" to ""))
        return root
    }

    private fun text(sp: Float, color: String) = TextView(context).apply {
        setTextSize(TypedValue.COMPLEX_UNIT_SP, sp)
        setTextColor(Color.parseColor(color))
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        Log.i("sora", "assist session show flags=$showFlags")
        current = this
        jpeg = null; screenText = ""; url = null; gotShot = false; gotAssist = false; started = false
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
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "yui/assist")
        channel.invokeMethod("start", mapOf("jpeg" to jpeg, "text" to screenText, "url" to url))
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

    override fun onHide() {
        super.onHide()
        Log.i("sora", "assist session hide (started=$started)")
        stopBrain()
    }

    override fun onDestroy() {
        Log.i("sora", "assist session destroy")
        stopBrain()
        super.onDestroy()
    }

    /** Releases the session's mic and drops the screen (once). */
    private fun stopBrain() {
        if (current === this) current = null
        pulse?.cancel()
        main.removeCallbacksAndMessages(null)
        if (started) MainActivity.engine?.let { MethodChannel(it.dartExecutor.binaryMessenger, "yui/assist").invokeMethod("stop", null) }
        started = false
        jpeg = null; screenText = ""; url = null // the screen leaves with the card
    }

    /** Sora's view from Dart: state, what it heard, its reply, a note (signed out…). */
    fun render(v: Map<String, String?>) {
        if (!::status.isInitialized) return
        val note = v["note"].orEmpty()
        status.text = when {
            note.isNotEmpty() -> note
            v["state"] == "thinking" -> "Berpikir…"
            v["state"] == "speaking" -> "Sora"
            else -> "Mendengarkan…"
        }
        heard.text = v["heard"].orEmpty()
        heard.visibility = if (heard.text.isEmpty()) View.GONE else View.VISIBLE
        reply.text = v["reply"].orEmpty()
        reply.visibility = if (reply.text.isEmpty()) View.GONE else View.VISIBLE
        val listening = v["state"] == "listening" && note.isEmpty()
        if (listening && pulse == null) {
            pulse = ObjectAnimator.ofFloat(ring, View.ALPHA, 1f, 0.35f).apply {
                duration = 700; repeatCount = ValueAnimator.INFINITE; repeatMode = ValueAnimator.REVERSE; start()
            }
        } else if (!listening) {
            pulse?.cancel(); pulse = null; ring.alpha = 1f
        }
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
