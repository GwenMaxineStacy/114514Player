package android.content

import android.net.Uri

class Intent(val action: String, val uri: Uri? = null) {
    companion object {
        const val ACTION_VIEW = "VIEW"
        const val FLAG_GRANT_READ_URI_PERMISSION = 1
    }
    fun setDataAndType(uri: Uri, mime: String) {
        check(mime == "application/vnd.android.package-archive")
    }
    fun addFlags(flags: Int) { check(flags == FLAG_GRANT_READ_URI_PERMISSION) }
}
