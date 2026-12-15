package com.example.piliplus

import android.app.Activity
import android.content.pm.PackageInstaller
import android.content.pm.Source
import android.os.Build
import android.os.Process
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.file.Files
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

private fun result(invoke: (MethodChannel.Result) -> Unit): Any? {
    val reply = CompletableFuture<Any?>()
    invoke(object : MethodChannel.Result {
        override fun success(value: Any?) { reply.complete(value) }
        override fun error(code: String, message: String?, details: Any?) { reply.complete(code) }
    })
    return reply.get(5, TimeUnit.SECONDS)
}

private fun exercise(root: File) {
    val activity = Activity(root)
    val manager = activity.packageManager
    val installer = TvUpdateInstaller(activity)
    val valid = checkNotNull(manager.candidate)
    val fixture = File(root, "tv-update/ready.apk")
    fixture.parentFile.mkdirs()
    fun archive(abi: String) {
        ZipOutputStream(fixture.outputStream()).use {
            it.putNextEntry(ZipEntry("lib/$abi/libapp.so"))
            it.closeEntry()
        }
    }
    fun reject(label: String) {
        val verified = result { installer.verify(it) }
        val installed = result { installer.install(it, true) }
        check(verified == false && installed == "invalid_apk" && activity.launches.isEmpty()) { label }
        println("$label verify=$verified install=$installed launches=${activity.launches.size}")
    }
    for ((kind, store) in listOf(
        PackageInstaller.PACKAGE_SOURCE_STORE to true,
        PackageInstaller.PACKAGE_SOURCE_LOCAL_FILE to false,
        PackageInstaller.PACKAGE_SOURCE_DOWNLOADED_FILE to false,
        PackageInstaller.PACKAGE_SOURCE_OTHER to false,
        0 to null,
    )) {
        manager.source = Source(kind, null, null)
        val actual = checkNotNull(installer.installSource())
        check(actual["store"] == store)
        println("425-426 sdk=33 kind=$kind store=${actual["store"]}")
    }
    manager.source = Source(0, "com.android.vending", "org.fdroid.fdroid")
    for (sdk in listOf(29, 31)) {
        Build.VERSION.SDK_INT = sdk
        val actual = checkNotNull(installer.installSource())
        check(actual["installer"] == manager.source.installingPackageName && actual["store"] == null)
        check(actual["initiator"] == if (sdk == 29) null else manager.source.initiatingPackageName)
        println("425-426 sdk=$sdk legacy source hints OK")
    }
    Build.VERSION.SDK_INT = 33
    archive(Build.SUPPORTED_32_BIT_ABIS.single())
    for ((label, candidate) in listOf(
        "445 wrong package" to valid.copy(packageName = "test.other"),
        "446 wrong code" to valid.copy(versionCode = 6),
        "equal name" to valid.copy(versionName = "1.0.2"),
        "automatic rollback" to valid.copy(versionName = "1.0.1"),
        "446 downgrade" to valid.copy(versionCode = 5),
        "448 different signature" to valid.copy(signatures = arrayOf("fixture-B")),
        "448 missing signature" to valid.copy(signatures = null),
        "448 empty signature" to valid.copy(signatures = emptyArray()),
        "448 extra signer" to valid.copy(signatures = arrayOf("fixture-A", "fixture-B")),
        "445 unreadable metadata" to null,
    )) {
        manager.candidate = candidate
        reject(label)
    }
    manager.candidate = valid
    check(result { installer.verify(it, "1.0.4") } == false)
    manager.candidate = valid.copy(versionName = "1.0.1")
    check(result { installer.verify(it, "1.0.1", true) } == true)
    check(result { installer.install(it, true, null, true) } == "invalid_apk")
    check(result { installer.install(it, true, "1.0.0", true) } == "invalid_apk")
    Build.VERSION.SDK_INT = 27
    check(result { installer.verify(it, "1.0.1", true) } == false)
    check(result { installer.install(it, true, "1.0.1", true) } == "invalid_apk")
    check(activity.launches.isEmpty())
    Build.VERSION.SDK_INT = 28
    check(result { installer.verify(it, "1.0.1", true) } == true)
    manager.candidate = valid
    check(result { installer.install(it, true, "1.0.1", true) } == "invalid_apk")
    check(result { installer.install(it, true, "1.0.3", true) } == "invalid_apk")
    check(activity.launches.isEmpty())
    manager.candidate = valid.copy(versionName = "1.0.1")
    check(result { installer.install(it, true, "1.0.1", true) } == true)
    check(activity.launches == listOf("VIEW"))
    println("rollback sdk=27 blocked; sdk=28 exact older version only launches=${activity.launches}")
    activity.launches.clear()
    Build.VERSION.SDK_INT = 33
    manager.candidate = valid
    Process.arm64 = true
    reject("447 64-bit process with arm32")
    archive("arm64-v8a")
    check(result { installer.verify(it) } == true)
    println("433 arm64 verify=true")
    Process.arm64 = false
    reject("447 32-bit process with arm64")
    archive("x86")
    reject("447 x86 only")
    fixture.writeText("truncated")
    reject("447 corrupt ZIP")
    archive(Build.SUPPORTED_32_BIT_ABIS.single())
    check(result { installer.verify(it) } == true)
    manager.candidate = valid.copy(signatures = arrayOf("fixture-B"))
    check(result { installer.install(it, true) } == "invalid_apk" && activity.launches.isEmpty())
    println("448 signature replaced after verify=true install=invalid_apk launches=0")
    manager.candidate = valid
    manager.permitted = false
    check(result { installer.install(it, true) } == false)
    check(result { installer.install(it, false) } == false)
    check(activity.launches == listOf("PERMISSION"))
    manager.permitted = true
    check(result { installer.install(it, false) } == true)
    check(activity.launches == listOf("PERMISSION", "VIEW"))
    println("430-431 433 arm32 verify=true permission denied then granted launches=${activity.launches}")
}

fun main() {
    val root = Files.createTempDirectory("tv-update-test").toFile()
    try {
        exercise(root)
    } finally {
        root.deleteRecursively()
    }
}
