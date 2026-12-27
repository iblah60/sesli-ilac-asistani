package com.ibo.ilac_takip

import android.content.Context
import android.media.AudioAttributes
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean

object VoiceSpeaker {
    private var previewTts: TextToSpeech? = null

    fun speakPreview(context: Context, text: String) {
        stopPreview()
        val clean = text.trim()
        if (clean.isEmpty()) return

        var ttsRef: TextToSpeech? = null
        ttsRef = TextToSpeech(context.applicationContext) { status ->
            val tts = ttsRef ?: return@TextToSpeech
            if (status != TextToSpeech.SUCCESS) {
                tts.shutdown()
                if (previewTts === tts) previewTts = null
                return@TextToSpeech
            }
            configureTurkishVoice(tts)
            val utteranceId = UUID.randomUUID().toString()
            tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(id: String?) {}
                override fun onDone(id: String?) {
                    tts.shutdown()
                    if (previewTts === tts) previewTts = null
                }

                @Deprecated("Deprecated in Java")
                override fun onError(id: String?) {
                    tts.shutdown()
                    if (previewTts === tts) previewTts = null
                }

                override fun onError(id: String?, errorCode: Int) {
                    tts.shutdown()
                    if (previewTts === tts) previewTts = null
                }
            })
            tts.speak(clean, TextToSpeech.QUEUE_FLUSH, null, utteranceId)
        }
        previewTts = ttsRef
    }

    fun stopPreview() {
        previewTts?.let {
            try {
                it.stop()
                it.shutdown()
            } catch (_: Exception) {
            }
        }
        previewTts = null
    }

    fun speakForAlarm(context: Context, text: String, onComplete: () -> Unit) {
        val clean = text.trim()
        if (clean.isEmpty()) {
            onComplete()
            return
        }

        val finished = AtomicBoolean(false)
        val mainHandler = Handler(Looper.getMainLooper())
        var ttsRef: TextToSpeech? = null

        fun finishOnce() {
            if (finished.compareAndSet(false, true)) {
                mainHandler.removeCallbacksAndMessages(null)
                try {
                    ttsRef?.stop()
                    ttsRef?.shutdown()
                } catch (_: Exception) {
                }
                ttsRef = null
                onComplete()
            }
        }

        // Güvenlik zaman aşımı (BroadcastReceiver goAsync sınırını aşmamak için)
        mainHandler.postDelayed({ finishOnce() }, 13_000L)

        ttsRef = TextToSpeech(context.applicationContext) { status ->
            val tts = ttsRef
            if (status != TextToSpeech.SUCCESS || tts == null || finished.get()) {
                finishOnce()
                return@TextToSpeech
            }
            configureTurkishVoice(tts)
            val utteranceId = UUID.randomUUID().toString()
            tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(id: String?) {}
                override fun onDone(id: String?) = finishOnce()

                @Deprecated("Deprecated in Java")
                override fun onError(id: String?) = finishOnce()

                override fun onError(id: String?, errorCode: Int) = finishOnce()
            })
            val res = tts.speak(clean, TextToSpeech.QUEUE_FLUSH, null, utteranceId)
            if (res == TextToSpeech.ERROR) {
                finishOnce()
            }
        }
    }

    private fun configureTurkishVoice(tts: TextToSpeech) {
        val tr = Locale("tr", "TR")
        val langResult = tts.setLanguage(tr)
        if (langResult == TextToSpeech.LANG_MISSING_DATA || langResult == TextToSpeech.LANG_NOT_SUPPORTED) {
            tts.setLanguage(Locale.getDefault())
        }
        tts.setSpeechRate(0.95f)
        tts.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
        )
    }
}
