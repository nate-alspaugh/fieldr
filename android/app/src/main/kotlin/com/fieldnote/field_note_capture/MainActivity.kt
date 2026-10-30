package com.fieldnote.field_note_capture

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val backupFiles = BackupFiles(this)

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!backupFiles.onActivityResult(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fieldr/files")
            .setMethodCallHandler(backupFiles::onCall)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fieldr/recording_control",
        )
        RecordingService.onStopTapped = { channel.invokeMethod("stopTapped", null) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> {
                    RecordingService.show(
                        this,
                        paused = call.argument<Boolean>("paused") ?: false,
                        elapsedMs = call.argument<Number>("elapsedMs")?.toLong() ?: 0L,
                    )
                    result.success(null)
                }
                "hide" -> {
                    RecordingService.hide(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        val calendar = PhoneCalendar(contentResolver)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fieldr/calendar")
            .setMethodCallHandler { call, result -> calendar.handle(call, result) }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        RecordingService.onStopTapped = null
        RecordingService.hide(this)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
