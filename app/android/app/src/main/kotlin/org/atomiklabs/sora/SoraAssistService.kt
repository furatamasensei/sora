package org.atomiklabs.sora

import android.os.Bundle
import android.service.voice.VoiceInteractionService
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSessionService
import android.speech.RecognitionService
import android.speech.SpeechRecognizer
import android.content.Intent
import android.util.Log
import io.flutter.plugin.common.MethodChannel

/** Sora as the phone's digital assistant. Nothing runs here until the user does the assistant gesture. */
class SoraAssistService : VoiceInteractionService() {
    companion object {
        var current: SoraAssistService? = null
    }

    override fun onReady() {
        super.onReady()
        current = this
        Log.i("sora", "assist service ready")
        MainActivity.engine?.let {
            MethodChannel(it.dartExecutor.binaryMessenger, "sora/assist").invokeMethod("assistantChanged", true)
        }
    }

    override fun onShutdown() {
        if (current === this) {
            current = null
            Log.i("sora", "assist service shutdown")
            MainActivity.engine?.let {
                MethodChannel(it.dartExecutor.binaryMessenger, "sora/assist").invokeMethod("assistantChanged", false)
            }
        }
        super.onShutdown()
    }
}

/** One [SoraSession] per assistant gesture. */
class SoraSessionService : VoiceInteractionSessionService() {
    override fun onNewSession(args: Bundle?): VoiceInteractionSession = SoraSession(this)
}

/**
 * Required for the assistant to be selectable; Sora hears through its own pipeline (owner check, Whisper), so other
 * apps asking this service to recognize speech get a plain "not available".
 */
class SoraRecognitionService : RecognitionService() {
    override fun onStartListening(recognizerIntent: Intent?, listener: Callback?) {
        listener?.error(SpeechRecognizer.ERROR_CLIENT)
    }
    override fun onCancel(listener: Callback?) {}
    override fun onStopListening(listener: Callback?) {}
}
