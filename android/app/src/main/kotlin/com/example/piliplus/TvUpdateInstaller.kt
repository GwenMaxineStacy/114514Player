package com.example.piliplus

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.zip.ZipFile
import kotlin.concurrent.thread

internal class TvUpdateInstaller(private val activity: Activity) {
    private val apk = File(activity.filesDir, "tv-update/ready.apk")
    private val manager = activity.packageManager

    @Suppress("DEPRECATION")
    fun installSource(): Map<String, Any?>? = runCatching {
        val name = activity.packageName
        if (Build.VERSION.SDK_INT < 30) {
            return@runCatching mapOf("installer" to manager.getInstallerPackageName(name))
        }
        val info = manager.getInstallSourceInfo(name)
        val store = if (Build.VERSION.SDK_INT >= 33) {
            when (info.packageSource) {
                PackageInstaller.PACKAGE_SOURCE_STORE -> true
                PackageInstaller.PACKAGE_SOURCE_LOCAL_FILE,
                PackageInstaller.PACKAGE_SOURCE_DOWNLOADED_FILE,
                PackageInstaller.PACKAGE_SOURCE_OTHER -> false
                else -> null
            }
        } else null
        mapOf(
            "store" to store,
            "installer" to info.installingPackageName,
            "initiator" to info.initiatingPackageName,
        )
    }.getOrNull()

    @Suppress("DEPRECATION")
    private fun valid(expected: String?, rollback: Boolean): Boolean {
        val abis = if (android.os.Process.is64Bit()) Build.SUPPORTED_64_BIT_ABIS
                   else Build.SUPPORTED_32_BIT_ABIS
        val matchingLibrary = ZipFile(apk).use { zip ->
            abis.any { zip.getEntry("lib/$it/libapp.so") != null }
        }
        if (!matchingLibrary) return false
        val flags = PackageManager.GET_SIGNATURES
        val candidate = manager.getPackageArchiveInfo(apk.path, flags) ?: return false
        val installed = manager.getPackageInfo(activity.packageName, flags)
        val signatures = installed.signatures ?: return false
        val version = candidate.versionName ?: return false
        val current = installed.versionName ?: return false
        if (expected != null && version != expected) return false
        if (rollback && (expected == null || Build.VERSION.SDK_INT < 28)) return false
        val format = Regex("[0-9]+[.][0-9]+[.][0-9]+")
        if (!version.matches(format) || !current.matches(format)) return false
        val target = version.split('.').map { it.toInt() }
        val source = current.split('.').map { it.toInt() }
        val first = target.indices.firstOrNull { target[it] != source[it] } ?: return false
        if ((target[first] < source[first]) != rollback) return false
        val sameCode = if (Build.VERSION.SDK_INT >= 28) {
            candidate.longVersionCode == installed.longVersionCode
        } else candidate.versionCode == installed.versionCode
        return candidate.packageName == installed.packageName &&
            sameCode && installed.versionCode == 114514 &&
            signatures.isNotEmpty() && signatures.contentEquals(candidate.signatures)
    }

    fun verify(result: MethodChannel.Result, expected: String? = null, rollback: Boolean = false) {
        thread(name = "PiliTV APK verification") {
            val accepted = runCatching { valid(expected, rollback) }.getOrDefault(false)
            activity.runOnUiThread { result.success(accepted) }
        }
    }

    fun install(result: MethodChannel.Result, askPermission: Boolean, expected: String? = null, rollback: Boolean = false) {
        thread(name = "PiliTV pre-install verification") {
            val accepted = runCatching { valid(expected, rollback) }.getOrDefault(false)
            activity.runOnUiThread {
                if (!accepted) {
                    result.error("invalid_apk", "Invalid update package", null)
                } else if (activity.isFinishing || activity.isDestroyed) {
                    result.error("installer", "Activity closed", null)
                } else {
                    openInstaller(result, askPermission)
                }
            }
        }
    }

    private fun openInstaller(result: MethodChannel.Result, askPermission: Boolean) {
        try {
            val permission = Build.VERSION.SDK_INT >= 26 && !manager.canRequestPackageInstalls()
            val intent = if (permission) {
                if (!askPermission) {
                    result.success(false)
                    return
                }
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}"))
            } else {
                val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", apk)
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            }
            activity.startActivity(intent)
            result.success(!permission)
        } catch (error: Exception) {
            result.error("installer", error.message, null)
        }
    }
}
