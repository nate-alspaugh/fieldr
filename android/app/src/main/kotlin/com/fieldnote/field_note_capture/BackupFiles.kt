package com.fieldnote.field_note_capture

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.InputStream
import java.security.MessageDigest

class BackupFiles(private val activity: Activity) {
    companion object {
        private const val SAVE = 4101
        private const val PICK = 4102
    }

    private var pending: MethodChannel.Result? = null
    private var source: File? = null
    private var into: File? = null
    private val main = Handler(Looper.getMainLooper())

    fun onCall(call: MethodCall, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "A file picker is already open", null)
            return
        }
        when (call.method) {
            "save" -> {
                source = File(call.argument<String>("path")!!)
                pending = result
                activity.startActivityForResult(
                    Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("application/x-tar")
                        .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")),
                    SAVE,
                )
            }
            "pick" -> {
                into = File(call.argument<String>("into")!!)
                pending = result
                activity.startActivityForResult(
                    Intent(Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("*/*"),
                    PICK,
                )
            }
            else -> result.notImplemented()
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != SAVE && requestCode != PICK) return false
        val result = pending ?: return true
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        Thread {
            try {
                val reply: Any = if (requestCode == SAVE) save(uri) else pick(uri)
                main.post { result.success(reply) }
            } catch (e: Exception) {
                Log.e("FNBACKUP", "file picker copy failed", e)
                main.post { result.error("copy_failed", e.message, null) }
            }
        }.start()
        return true
    }

    private fun save(uri: Uri): Map<String, Any> {
        val resolver = activity.contentResolver
        resolver.openOutputStream(uri, "wt")!!.use { out ->
            source!!.inputStream().use { it.copyTo(out, 1 shl 20) }
        }
        val (bytes, sha) = resolver.openInputStream(uri)!!.use(::digest)
        return mapOf("name" to displayName(uri), "bytes" to bytes, "sha256" to sha)
    }

    private fun pick(uri: Uri): String {
        val copy = File(into!!, "picked-${System.currentTimeMillis()}.tar")
        activity.contentResolver.openInputStream(uri)!!.use { input ->
            copy.outputStream().use { input.copyTo(it, 1 shl 20) }
        }
        return copy.path
    }

    private fun displayName(uri: Uri): String {
        activity.contentResolver
            .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) return it.getString(0) }
        return uri.lastPathSegment ?: "backup"
    }

    private fun digest(input: InputStream): Pair<Long, String> {
        val md = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(1 shl 20)
        var total = 0L
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            md.update(buffer, 0, n)
            total += n
        }
        return total to md.digest().joinToString("") { "%02x".format(it) }
    }
}
