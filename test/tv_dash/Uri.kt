package android.net

// JVM-only stand-in for the Android SDK stub, which throws on Uri.parse.
class Uri private constructor(private val raw: String) {
    override fun toString() = raw

    companion object {
        @JvmStatic fun parse(value: String) = Uri(value)
    }
}
