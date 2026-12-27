package com.example.piliplus

import android.util.Log
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.Closeable
import java.io.IOException

@UnstableApi
internal class MobileDashChannel(messenger: BinaryMessenger) : Closeable {
    private val channel = MethodChannel(
        messenger, "piliplus/mobile_dash", StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue(),
    )
    private var server: MobileDashServer? = null
    private var detached = false
    @Volatile private var bufferedMs = 0L

    init {
        channel.setMethodCallHandler(::handle)
    }

    @Synchronized
    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (detached) return result.notImplemented()
        when (call.method) {
            "open" -> {
                server?.close()
                server = null
                bufferedMs = 0
                try {
                    val tracks = createTracks(call)
                    if (tracks.isNotEmpty()) server = MobileDashServer(tracks)
                    result.success(server?.urls)
                } catch (_: IOException) {
                    result.error("unavailable", "Local DASH transport unavailable", null)
                }
            }
            "buffer" -> {
                bufferedMs = call.argument<Number>("ms")?.toLong() ?: 0
                result.success(null)
            }
            "close" -> {
                server?.close()
                server = null
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun createTracks(call: MethodCall): Map<String, MobileDashServer.Track> {
        val upstream = DefaultHttpDataSource.Factory()
            .setUserAgent(call.argument<String>("ua"))
            .setDefaultRequestProperties(mapOf("Referer" to call.argument<String>("referer").orEmpty()))
        val backupUrls = call.argument<Map<String, List<String>>>("tracks").orEmpty()
        val bandwidth = call.argument<Number>("bandwidth")?.toLong() ?: 0
        return buildMap {
            for (name in listOf("video", "audio")) {
                val primary = call.argument<String>(name) ?: continue
                val backups = backupUrls[primary] ?: continue
                val video = name == "video"
                val factory = TvDashDataSource.Factory(
                    upstream, primary, backups, parallel = video,
                    bandwidth = if (video) bandwidth else 0,
                    bufferedMs = { bufferedMs },
                    onStats = { if (it.startsWith("DASH ")) Log.i("MobileDash", it) },
                    onDelivery = { Log.i("MobileDash", "DASH delivered bytes=$it") },
                )
                put(name, MobileDashServer.Track(primary, factory))
            }
        }
    }

    @Synchronized
    override fun close() {
        detached = true
        channel.setMethodCallHandler(null)
        server?.close()
        server = null
    }
}
