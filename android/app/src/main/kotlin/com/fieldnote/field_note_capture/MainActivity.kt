package com.fieldnote.field_note_capture

import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.audio.AudioSource
import com.google.mlkit.genai.speechrecognition.SpeechRecognition
import com.google.mlkit.genai.speechrecognition.SpeechRecognizer
import com.google.mlkit.genai.speechrecognition.SpeechRecognizerResponse
import com.google.mlkit.genai.speechrecognition.speechRecognizerOptions
import com.google.mlkit.genai.speechrecognition.speechRecognizerRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Native bridge for the eager listener's transcription engine: ML Kit GenAI
 * on-device streaming speech recognition (alpha). Dart drives it through a
 * MethodChannel (init/start/stop/dispose) and receives a live stream of
 * partial/final text through an EventChannel. See lib/mlkit_transcriber.dart.
 */
class MainActivity : FlutterActivity() {
    private val methodChannelName = "fieldnote/asr"
    private val eventChannelName = "fieldnote/asr/events"

    private var events: EventChannel.EventSink? = null
    private var recognizer: SpeechRecognizer? = null
    private val scope = CoroutineScope(Dispatchers.Main + SupervisorJob())
    private var recognitionJob: Job? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        EventChannel(messenger, eventChannelName).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
                    events = sink
                }

                override fun onCancel(args: Any?) {
                    events = null
                }
            }
        )

        MethodChannel(messenger, methodChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "init" -> initRecognizer(result)
                "start" -> { startRecognition(); result.success(true) }
                "stop" -> { stopRecognition(); result.success(true) }
                "dispose" -> { disposeRecognizer(); result.success(true) }
                else -> result.notImplemented()
            }
        }
    }

    private fun initRecognizer(result: MethodChannel.Result) {
        scope.launch {
            try {
                val r = recognizer
                    ?: SpeechRecognition.getClient(speechRecognizerOptions {})
                        .also { recognizer = it }
                when (r.checkStatus()) {
                    FeatureStatus.AVAILABLE -> result.success("available")
                    FeatureStatus.DOWNLOADABLE, FeatureStatus.DOWNLOADING -> {
                        result.success("downloading")
                        r.download().collect { ds ->
                            when (ds) {
                                is DownloadStatus.DownloadCompleted ->
                                    emit(mapOf("type" to "status", "status" to "available"))
                                is DownloadStatus.DownloadFailed ->
                                    emit(mapOf("type" to "error", "text" to "model download failed"))
                                else -> {}
                            }
                        }
                    }
                    else -> result.success("unavailable")
                }
            } catch (e: Exception) {
                result.error("init_failed", e.message, null)
            }
        }
    }

    private fun startRecognition() {
        val r = recognizer ?: return
        recognitionJob?.cancel()
        recognitionJob = scope.launch {
            try {
                val request = speechRecognizerRequest { audioSource = AudioSource.fromMic() }
                r.startRecognition(request).collect { resp ->
                    when (resp) {
                        is SpeechRecognizerResponse.PartialTextResponse ->
                            emit(mapOf("type" to "partial", "text" to resp.text))
                        is SpeechRecognizerResponse.FinalTextResponse ->
                            emit(mapOf("type" to "final", "text" to resp.text))
                        is SpeechRecognizerResponse.ErrorResponse ->
                            emit(mapOf("type" to "error", "text" to resp.toString()))
                        is SpeechRecognizerResponse.CompletedResponse ->
                            emit(mapOf("type" to "completed"))
                        else -> {}
                    }
                }
            } catch (e: Exception) {
                emit(mapOf("type" to "error", "text" to (e.message ?: "recognition error")))
            }
        }
    }

    private fun stopRecognition() {
        scope.launch {
            try {
                recognizer?.stopRecognition()
            } catch (_: Exception) {
            }
        }
        recognitionJob?.cancel()
        recognitionJob = null
    }

    private fun disposeRecognizer() {
        stopRecognition()
        try {
            recognizer?.close()
        } catch (_: Exception) {
        }
        recognizer = null
    }

    private fun emit(event: Map<String, Any?>) {
        events?.success(event)
    }

    override fun onDestroy() {
        disposeRecognizer()
        scope.cancel()
        super.onDestroy()
    }
}
