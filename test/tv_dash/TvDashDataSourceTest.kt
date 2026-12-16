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

private class RangeCdn(private val wrongStart: Boolean) : DataSource {
    val requests = mutableListOf<DataSpec>()
    private var start = 0L
    private var body = byteArrayOf()
    private var cursor = 0

    override fun open(dataSpec: DataSpec): Long {
        requests.add(dataSpec)
        start = dataSpec.position
        cursor = 0
        body = when (uri.toString().last()) {
            'a' -> "ab"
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
    checkParallelDash()
}
