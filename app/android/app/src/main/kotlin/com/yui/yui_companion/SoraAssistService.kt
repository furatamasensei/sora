package com.yui.yui_companion

import android.os.Bundle
import android.service.voice.VoiceInteractionService
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSessionService
import android.speech.RecognitionService
import android.speech.SpeechRecognizer
import android.content.Intent

/** Sora as the phone's digital assistant. Nothing runs here until the user does the assistant gesture. */
class SoraAssistService : VoiceInteractionService()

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
