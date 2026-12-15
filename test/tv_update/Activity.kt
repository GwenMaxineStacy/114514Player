package android.app

import android.content.Intent
import android.content.pm.PackageManager
import java.io.File

class Activity(val filesDir: File) {
    val packageManager = PackageManager()
    val packageName = packageManager.installed.packageName
    val isFinishing = false
    val isDestroyed = false
    val launches = mutableListOf<String>()
    fun runOnUiThread(action: () -> Unit) = action()
    fun startActivity(intent: Intent) { launches.add(intent.action) }
}
