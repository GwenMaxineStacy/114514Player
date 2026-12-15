package com.example.piliplus

import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import java.io.EOFException
import java.io.IOException

private val contentRange = Regex("""bytes\s+(\d+)-(\d+)/(\d+|\*)""", RegexOption.IGNORE_CASE)

@UnstableApi
internal class TvDashDataSource private constructor(
    private val upstream: DataSource,
    private val mirrors: List<Uri>,
    private val factory: Factory,
) : DataSource by upstream {
    // One cursor per representation for the whole session, including seeks and renderer restarts.
    class Factory(
        private val upstream: DataSource.Factory,
        primary: String,
        backups: List<String>,
    ) : DataSource.Factory {
        private val mirrors = (listOf(primary) + backups.take(3)).map(Uri::parse)
        @Volatile var current = 0
            private set

        @Synchronized
        fun advance(failed: Int): Boolean {
            if (failed == mirrors.lastIndex) return false
            if (failed == current) current++
            return true
        }

        override fun createDataSource(): DataSource =
            TvDashDataSource(upstream.createDataSource(), mirrors, this)
    }

    private lateinit var request: DataSpec
    private var index = 0
    private var delivered = 0L
    private var length = C.LENGTH_UNSET.toLong()

    override fun open(dataSpec: DataSpec): Long {
        request = dataSpec
        delivered = 0
        length = dataSpec.length
        return openRemaining()
    }

    private fun openRemaining(): Long {
        while (true) {
            index = factory.current
            try {
                val bytesLeft = if (length < 0) length else length - delivered
                val remaining = request.subrange(delivered, bytesLeft).withUri(mirrors[index])
                val size = upstream.open(remaining)
                val total = responseTotal(remaining.position)
                if (length == C.LENGTH_UNSET.toLong()) {
                    // An open-ended request may receive only a prefix of the remaining file.
                    length = when {
                        total != null -> total - request.position
                        size >= 0 -> delivered + size
                        else -> return size
                    }
                }
                return length - delivered
            } catch (error: IOException) {
                switchMirror(error)
            }
        }
    }

    private fun responseTotal(position: Long): Long? {
        val header = upstream.responseHeaders.entries
            .firstOrNull { it.key.equals("Content-Range", ignoreCase = true) }
            ?.value?.firstOrNull()?.trim() ?: return null
        // Media3 also accepts a 416 at the exact end of the file (bytes */size).
        if (header.startsWith("bytes */", ignoreCase = true)) return null
        val range = contentRange.matchEntire(header)
            ?: throw IOException("Invalid DASH Content-Range")
        val (start, end, size) = range.destructured
        if (start.toLongOrNull() != position) throw IOException("Unexpected DASH range start")
        val last = end.toLongOrNull() ?: throw IOException("Invalid DASH range end")
        val total = if (size == "*") null else size.toLongOrNull()
            ?: throw IOException("Invalid DASH resource size")
        if (last < position || (total != null && last >= total)) {
            throw IOException("Invalid DASH range bounds")
        }
        return total
    }

    private fun switchMirror(error: IOException) {
        if (Thread.currentThread().isInterrupted || !factory.advance(index)) throw error
        try {
            upstream.close()
        } catch (_: IOException) {
            // A disconnected socket can also fail during close.
        }
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        if (delivered == this.length) return C.RESULT_END_OF_INPUT
        while (true) {
            try {
                val count = upstream.read(buffer, offset, length)
                if (count == C.RESULT_END_OF_INPUT && delivered < this.length) {
                    throw EOFException("Incomplete DASH response")
                }
                if (count > 0) delivered += count
                return count
            } catch (error: IOException) {
                switchMirror(error)
                openRemaining()
            }
        }
    }
}
