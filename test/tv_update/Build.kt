package android.os

object Build {
    object VERSION { var SDK_INT = 33 }
    val SUPPORTED_64_BIT_ABIS = arrayOf("arm64-v8a")
    val SUPPORTED_32_BIT_ABIS = arrayOf("armeabi" + "-v7a")
}

object Process {
    var arm64 = false
    fun is64Bit() = arm64
}
