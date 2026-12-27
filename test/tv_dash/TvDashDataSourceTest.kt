package com.example.piliplus

import android.net.Uri
import androidx.media3.common.C
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.TransferListener
import java.io.IOException
import java.net.SocketTimeoutException

private class FakeCdn(private val failPrimary: Boolean = false) : DataSource {
    val requests = mutableListOf<DataSpec>()
    private var opened = false
    override fun open(dataSpec: DataSpec): Long {
        check(!opened)
        opened = true
        requests.add(dataSpec)
        if (failPrimary && uri.toString().endsWith("/a")) throw SocketTimeoutException()
        if (uri.toString().endsWith("/b")) {
            throw HttpDataSource.InvalidResponseCodeException(
                403, "Forbidden", null, emptyMap(), dataSpec, byteArrayOf()
            )
        }
        return dataSpec.length
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int =
        when (uri.toString().last()) {
            'a' -> {
                if (offset != 0) throw IOException("reset")
                "ab".toByteArray().copyInto(buffer)
                2
            }
            'c' -> -1
            'e' -> {
                "cde".toByteArray().copyInto(buffer, offset)
                3
            }
            else -> throw IOException("offline")
        }

    override fun getUri() = requests.last().uri
    override fun close() { opened = false }
    override fun addTransferListener(transferListener: TransferListener) = Unit
}

private class RangeCdn(private val wrongStart: Boolean, private val complete: Boolean = false) : DataSource {
    val requests = mutableListOf<DataSpec>()
    private var start = 0L
    private var body = byteArrayOf()
    private var cursor = 0

    override fun open(dataSpec: DataSpec): Long {
        requests.add(dataSpec)
        start = dataSpec.position
        cursor = 0
        body = when (uri.toString().last()) {
            'a' -> if (complete) "abcde".drop((start - 100).toInt()) else "ab"
            'b' -> if (wrongStart) {
                start = 100
                "abc"
            } else {
                "cde"
            }
            else -> "cde"
        }.toByteArray()
        return if (dataSpec.length < 0) body.size.toLong() else dataSpec.length
    }

    override fun getResponseHeaders() = mapOf(
        "content-range" to listOf("bytes $start-${start + body.size - 1}/105"),
    )

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (cursor == body.size) return C.RESULT_END_OF_INPUT
        val count = minOf(length, body.size - cursor)
        body.copyInto(buffer, offset, cursor, cursor + count)
        cursor += count
        return count
    }

    override fun getUri() = requests.last().uri
    override fun close() = Unit
    override fun addTransferListener(transferListener: TransferListener) = Unit
}

private fun checkRange(spec: DataSpec, urls: List<String>, wrongStart: Boolean) {
    val cdn = RangeCdn(wrongStart)
    val source = TvDashDataSource.Factory({ cdn }, urls.first(), urls.drop(1)).createDataSource()
    val size = source.open(spec)
    val buffer = ByteArray(8)
    var offset = 1
    while (true) {
        val count = source.read(buffer, offset, 2)
        if (count == C.RESULT_END_OF_INPUT) break
        offset += count
    }
    source.close()
    val text = buffer.decodeToString(1, offset)
    val positions = cdn.requests.map { it.position }
    println("length=${spec.length} wrongStart=$wrongStart open=$size data=$text positions=$positions")
    check(size == 5L && text == "abcde")
    check(positions == if (wrongStart) listOf(100L, 102L, 102L) else listOf(100L, 102L))
    check(cdn.requests.drop(1).all { it.length == 3L && it.uriPositionOffset == spec.uriPositionOffset })
}

private fun checkSlowReads(spec: DataSpec, urls: List<String>) {
    for (scenario in listOf("slow", "draining", "refilled", "mismatch", "buffered", "recovered", "fast", "unknown")) {
        val draining = scenario == "draining" || scenario == "refilled"
        var buffered = when {
            draining -> 15_000L
            scenario == "buffered" -> 8000L
            else -> 0L
        }
        val cdn = RangeCdn(false, complete = true)
        val server = object : DataSource by cdn {
            override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
                if (draining) buffered = 12_000L
                return cdn.read(buffer, offset, length)
            }
            override fun getResponseHeaders(): Map<String, List<String>> {
                val tag = if (scenario == "mismatch" && cdn.uri.toString() == urls[1]) "other" else "original"
                return cdn.responseHeaders + ("ETag" to listOf("\"$tag\""))
            }
        }
        var clock = 0L
        val stats = mutableListOf<String>()
        val factory = TvDashDataSource.Factory(
            { server }, urls.first(), listOf(urls[1]),
            bandwidth = if (scenario == "unknown") 0L else 2_000_000L,
            bufferedMs = { buffered },
            onStats = { stats.add(it) },
            nanoTime = { clock += if (scenario == "fast") 1000L else 4_000_000_000L; clock },
        )
        val source = factory.createDataSource()
        val bytes = ByteArray(5)
        check(source.open(spec) == 5L)
        check(source.read(bytes, 0, 2) == 2)
        if (scenario == "recovered") buffered = 8000
        if (scenario == "refilled") buffered = 16_000
        clock += 60_000_000_000L
        check(source.read(bytes, 2, 1) == 1)
        val expected = when (scenario) {
            "slow", "draining" -> listOf(0, 1)
            "mismatch" -> listOf(0, 1, 0)
            else -> listOf(0)
        }
        check(cdn.requests.map { urls.indexOf(it.uri.toString()) } == expected)
        if (scenario == "mismatch") check(stats.last() == "DASH 单线 · 原线路重连 1/2") { stats }
        if (scenario == "slow") check(stats.last() == "DASH 单线 · 低速切换 1 → 2")
        check(cdn.requests.drop(1).all { it.position == 102L && it.length == 3L })
        check(factory.current == 0)
        check(source.read(bytes, 3, 2) == 2)
        check(bytes.decodeToString() == "abcde")
        check(source.read(bytes, 0, 1) == C.RESULT_END_OF_INPUT)
        source.close()
    }
}

private fun checkSlowCycle(spec: DataSpec, urls: List<String>, moderate: Boolean = false) {
    val requests = mutableListOf<Long>()
    val body = "abcdefgh".toByteArray()
    var cursor = 0
    val server = object : DataSource by FakeCdn() {
        override fun open(dataSpec: DataSpec): Long {
            requests.add(dataSpec.position)
            cursor = dataSpec.position.toInt()
            return body.size - dataSpec.position
        }
        override fun getResponseHeaders() = mapOf(
            "Content-Range" to listOf("bytes $cursor-7/8")
        )
        override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
            buffer[offset] = body[cursor++]
            return 1
        }
    }
    var clock = 0L
    val source = TvDashDataSource.Factory(
        { server }, urls.first(), listOf(urls[1]), bandwidth = if (moderate) 3L else 2_000_000L,
        nanoTime = { clock += 4_000_000_000L; clock },
    ).createDataSource()
    source.open(spec.buildUpon().setPosition(0).build())
    val result = ByteArray(body.size)
    for (i in result.indices) check(source.read(result, i, 1) == 1)
    check(result.contentEquals(body))
    val expected = if (moderate) listOf(0L, 2L, 4L, 7L) else listOf(0L, 1L, 2L, 5L, 6L)
    check(requests == expected) { requests }
    source.close()
}

private fun checkSlowFullResponse(spec: DataSpec, urls: List<String>, fullOnly: Boolean = false) {
    val requests = mutableListOf<DataSpec>()
    val server = object : DataSource by FakeCdn() {
        private val body = "abcde".toByteArray()
        private var cursor = 0
        override fun open(dataSpec: DataSpec): Long {
            requests.add(dataSpec)
            cursor = dataSpec.position.toInt()
            return body.size - dataSpec.position
        }

        override fun getResponseHeaders(): Map<String, List<String>> {
            val start = requests.last().position
            return if (start == 0L || fullOnly) mapOf("Content-Length" to listOf("5"))
            else mapOf("Content-Range" to listOf("bytes $start-4/5"))
        }

        override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
            body.copyInto(buffer, offset, cursor, cursor + length)
            cursor += length
            return length
        }
    }
    var clock = 0L
    val source = TvDashDataSource.Factory(
        { server }, urls.first(), urls.drop(1),
        bandwidth = 2_000_000L,
        nanoTime = { clock += 4_000_000_000L; clock },
    ).createDataSource()
    val bytes = ByteArray(5)
    check(source.open(spec.buildUpon().setPosition(0).build()) == 5L)
    check(source.read(bytes, 0, 2) == 2)
    check(source.read(bytes, 2, 1) == 1)
    check(source.read(bytes, 3, 2) == 2)
    check(bytes.decodeToString() == "abcde")
    if (fullOnly) {
        check(requests.map { it.position } == listOf(0L, 2L, 2L))
        check(requests.map { it.uri.toString() } == urls + urls.first())
    } else {
        check(requests.map { it.position } == listOf(0L, 2L, 3L))
        check(requests.map { it.uri.toString() } == urls.take(3))
    }
    source.close()
}

private fun checkIndependentTracks(spec: DataSpec) {
    for (first in listOf("audio", "video")) {
        val tracks = listOf("audio", "video")
        val cdns = tracks.associateWith { FakeCdn(failPrimary = true) }
        val factories = tracks.associateWith { track ->
            val path = "https://test/$track"
            val primary = if (track == "audio") "$path/a" else "$path/b"
            TvDashDataSource.Factory({ cdns.getValue(track) }, primary, listOf("$path/e"))
        }
        for (track in tracks.sortedBy { it != first }) {
            val factory = factories.getValue(track)
            check(factory.current == 0)
            val cdn = cdns.getValue(track)
            val primary = if (track == "audio") "a" else "b"
            val path = "https://test/$track"
            val source = factory.createDataSource()
            val request = spec.withUri(Uri.parse("$path/$primary")).subrange(2)
            val data = ByteArray(3)
            check(source.open(request) == 3L)
            check(source.read(data, 0, 3) == 3 && data.decodeToString() == "cde")
            source.close()
            check(cdn.requests.map { it.uri.toString() } == listOf("$path/$primary", "$path/e"))
            check(cdn.requests.all { it.position == 102L && it.length == 3L })
            check(factory.current == 1)
            val failure = if (track == "audio") "SocketTimeoutException" else "HTTP 403"
            println("first=$first $track $failure -> ${cdn.uri} data=${data.decodeToString()} cursors=${factories.mapValues { it.value.current }}")
        }
    }
}

fun main() {
    val urls = ('a'..'e').map { "https://test/$it" }
    val cdn = FakeCdn()
    val factory = TvDashDataSource.Factory({ cdn }, urls.first(), urls.drop(1))
    val source = factory.createDataSource()
    val spec = DataSpec.Builder().setUri(Uri.parse(urls.first()))
        .setPosition(100).setLength(5).setHttpRequestHeaders(mapOf("X-Test" to "ok")).build()
    source.open(spec)
    val buffer = ByteArray(5)
    check(source.read(buffer, 0, 5) == 2)
    val error = runCatching { source.read(buffer, 2, 3) }.exceptionOrNull()
    check(error is IOException && error.message == "offline")
    check(cdn.requests.map { it.uri.toString() } == urls.take(4))
    check(cdn.requests.drop(1).all {
        it.position == 102L && it.length == 3L && it.httpRequestHeaders == spec.httpRequestHeaders
    })
    source.close()
    val afterSeek = factory.createDataSource()
    afterSeek.open(spec.buildUpon().setPosition(8192).build())
    check(cdn.requests.last().uri.toString() == urls[3])
    check(cdn.requests.last().position == 8192L)
    println("seek after exhausted mirrors: ${cdn.requests.map { it.position }}")
    afterSeek.close()

    val dub = FakeCdn()
    val selected = TvDashDataSource.Factory({ dub }, urls.first(), listOf(urls.last()))
        .createDataSource()
    selected.open(spec.buildUpon().setPosition(4096).build())
    check(selected.read(buffer, 0, 5) == 2)
    selected.close()
    selected.open(spec)
    buffer.fill(0)
    check(selected.read(buffer, 0, 5) == 2)
    check(selected.read(buffer, 2, 3) == 3)
    check(buffer.decodeToString() == "abcde")
    check(selected.read(buffer, 0, 5) == -1)
    check(dub.requests.map { it.position } == listOf(4096L, 100L, 102L))
    println("seek then reset data=${buffer.decodeToString()} positions=${dub.requests.map { it.position }}")
    selected.close()

    checkIndependentTracks(spec)
    val shifted = spec.buildUpon().setUriPositionOffset(500).build()
    val openEnded = shifted.buildUpon().setLength(C.LENGTH_UNSET.toLong()).build()
    for (request in listOf(shifted, openEnded)) {
        checkRange(request, urls, wrongStart = false)
        checkRange(request, urls, wrongStart = true)
    }
    checkSlowReads(shifted, urls)
    checkSlowReads(openEnded, urls)
    checkSlowFullResponse(openEnded, urls)
    checkSlowCycle(openEnded, urls)
    checkSlowCycle(openEnded, urls, moderate = true)
    checkSlowFullResponse(openEnded, urls.take(2), fullOnly = true)
    checkParallelDash()
}
