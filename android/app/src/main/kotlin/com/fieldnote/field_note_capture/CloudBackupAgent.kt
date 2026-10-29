package com.fieldnote.field_note_capture

import android.app.backup.BackupAgent
import android.app.backup.BackupDataInput
import android.app.backup.BackupDataOutput
import android.app.backup.FullBackupDataOutput
import android.os.ParcelFileDescriptor
import android.util.Log
import java.io.File

class CloudBackupAgent : BackupAgent() {
    companion object {
        const val ALLOWED_MARKER = "cloud-backup-allowed"
    }

    override fun onFullBackup(data: FullBackupDataOutput) {
        if (!File(filesDir, ALLOWED_MARKER).exists()) {
            Log.i("FNBACKUP", "skipped: cloud backup is off, nothing sent")
            return
        }
        Log.i("FNBACKUP", "cloud backup is on, backing up")
        super.onFullBackup(data)
    }

    override fun onBackup(
        oldState: ParcelFileDescriptor?,
        data: BackupDataOutput?,
        newState: ParcelFileDescriptor?,
    ) {}

    override fun onRestore(
        data: BackupDataInput?,
        appVersionCode: Int,
        newState: ParcelFileDescriptor?,
    ) {}
}
