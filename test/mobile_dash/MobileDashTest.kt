package com.example.piliplus

import androidx.media3.datasource.DataSource
import java.net.Socket
import java.net.URI
import java.util.concurrent.atomic.AtomicReference

fun main() {
    val cdn = Server(resourceSize = 524321L)
    val primary = "https://a.example/video?sig=1%2b2"
    val backup = "https://b.example/video"
    val factory = TvDashDataSource.Factory(
        cdn, primary, listOf(backup), parallel = true, bandwidth = 1048576,
    )
    val changedHeaders = AtomicReference(emptyMap<String, List<String>>())
    val track = MobileDashServer.Track(primary) {
        val source = factory.createDataSource()
        object : DataSource by source {
            override fun getResponseHeaders() = source.responseHeaders + changedHeaders.get()
        }
    }
    val server = MobileDashServer(mapOf("video" to track, "audio" to MobileDashServer.Track(primary, factory)))
    val uri = URI(server.urls.getValue("video"))
    check(uri.host == "127.0.0.1" && uri.query == null && !uri.path.contains("sig"))

    fun request(
        code: Int,
        range: String? = null,
        bytes: IntRange = IntRange.EMPTY,
        path: String = uri.path,
        method: String = "GET",
    ) {
        Socket(uri.host, uri.port).use { socket ->
            socket.soTimeout = 5000
            val request = buildString {
                append("$method $path HTTP/1.1\r\nHost: localhost\r\n")
                if (range != null) append("Range: bytes=$range\r\n")
                append("\r\n")
            }
            socket.getOutputStream().write(request.toByteArray())
            val response = socket.getInputStream().readBytes()
            val text = String(response, Charsets.ISO_8859_1)
            val header = text.substringBefore("\r\n\r\n")
            check(header.startsWith("HTTP/1.1 $code ")) { header }
            val offset = header.length + 4
            val length = bytes.count()
            check(header.contains("Content-Length: $length"))
            if (code == 206) check(header.contains("Content-Range: bytes " +
                bytes.first + "-" + bytes.last + "/524321"))
            if (code == 416) check(header.contains("Content-Range: bytes */524321"))
            if (method == "HEAD") check(response.size == offset)
            else {
                check(response.size == offset + length)
                for (i in bytes) check(response[offset + i - bytes.first] == (i % 251).toByte())
            }
        }
    }

    server.use {
        request(404, path = "/bad-token/video")
        request(405, method = "POST")
        request(400, "1-3,6-8")
        check(cdn.calls.isEmpty())
        request(206, "0-", 0..524320)
        check(cdn.calls.map { it.uri.toString() }.toSet() == setOf(primary, backup))
        request(200, bytes = 0..524320, method = "HEAD")
        request(206, "123-65432", 123..65432)
        request(206, "512000-", 512000..524320)
        request(206, "-32", 524289..524320)
        request(206, "524320-999999", 524320..524320)
        request(416, "524321-")
        request(416, "10-1")
        request(206, "64-67", 64..67, path = URI(server.urls.getValue("audio")).path)
        changedHeaders.set(mapOf("ETag" to listOf("\"replacement\"")))
        request(502, "64-67")
        changedHeaders.set(mapOf("content-range" to listOf("bytes 64-67/524322")))
        request(502, "64-67")
        changedHeaders.set(emptyMap())
        request(200, bytes = 0..524320)
    }
    check(runCatching { Socket(uri.host, uri.port).close() }.isFailure)
    check(cdn.active.get() == 0)
    println("Mobile DASH loopback range, seek, identity, isolation and disposal passed")
}
