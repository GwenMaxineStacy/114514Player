package android.content.pm

object PackageInstaller {
    const val PACKAGE_SOURCE_STORE = 2
    const val PACKAGE_SOURCE_LOCAL_FILE = 3
    const val PACKAGE_SOURCE_DOWNLOADED_FILE = 4
    const val PACKAGE_SOURCE_OTHER = 1
}

data class PackageInfo(val packageName: String, val versionCode: Int, val signatures: Array<String>?, val versionName: String? = "1.0.2") {
    val longVersionCode get() = versionCode.toLong()
}
data class Source(val packageSource: Int, val installingPackageName: String?, val initiatingPackageName: String?)

class PackageManager {
    companion object { const val GET_SIGNATURES = 64 }
    val installed = PackageInfo("test.pilitv", 114514, arrayOf("fixture-A"))
    var candidate: PackageInfo? = installed.copy(versionName = "1.0.3", signatures = arrayOf("fixture-A"))
    var source = Source(0, null, null)
    var permitted = true
    fun getPackageArchiveInfo(path: String, flags: Int): PackageInfo? {
        check(path.endsWith("ready.apk") && flags == GET_SIGNATURES)
        return candidate
    }
    fun getPackageInfo(name: String, flags: Int): PackageInfo {
        check(name == installed.packageName && flags == GET_SIGNATURES)
        return installed
    }
    fun canRequestPackageInstalls() = permitted
    fun getInstallerPackageName(name: String) = source.installingPackageName
    fun getInstallSourceInfo(name: String) = source
}
