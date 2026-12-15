package com.example.piliplus

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Build
import android.util.Log
import android.view.Display
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.mediacodec.MediaCodecUtil

@UnstableApi
internal object TvHdrSupport {
    // Only trust a named platform extension. Unknown numeric IDs and HDR10
    // base-layer playback say nothing about Vivid metadata processing.
    private fun hasVividOutput(types: IntArray): Boolean = runCatching {
        val capabilities = Display.HdrCapabilities::class.java
        val type = capabilities.getField("HDR_TYPE_HDR_VIVID").getInt(null)
        type > 0 && type in types && capabilities.fields.none {
            it.name.startsWith("HDR_TYPE_") && it.name != "HDR_TYPE_HDR_VIVID" &&
                it.getInt(null) == type
        }
    }.getOrDefault(false)

    // Query the current output each time. A box can be moved to an SDR screen
    // while still advertising Dolby Vision hardware decoders.
    @Suppress("DEPRECATION")
    fun query(context: Context, tracks: List<Map<String, Any>>): Map<String, Any> {
        val display = context.getSystemService(DisplayManager::class.java)
            .getDisplay(Display.DEFAULT_DISPLAY)
        val types = when {
            display == null -> intArrayOf()
            Build.VERSION.SDK_INT >= 34 -> display.mode.supportedHdrTypes
            else -> display.hdrCapabilities?.supportedHdrTypes ?: intArrayOf()
        }
        val hdr = Display.HdrCapabilities.HDR_TYPE_HDR10 in types ||
            Display.HdrCapabilities.HDR_TYPE_HDR10_PLUS in types
        val vivid = hasVividOutput(types)
        val vision = Display.HdrCapabilities.HDR_TYPE_DOLBY_VISION in types &&
            runCatching {
                MediaCodecUtil.getDecoderInfos(MimeTypes.VIDEO_DOLBY_VISION, false, false)
                    .any { it.hardwareAccelerated }
            }.getOrDefault(false)
        val supported = tracks.indices.filter { index ->
            val track = tracks[index]
            val compatibleDisplay = when {
                track["qn"] == 129 -> vivid && track["mime"] != MimeTypes.VIDEO_DOLBY_VISION
                track["mime"] == MimeTypes.VIDEO_DOLBY_VISION -> vision
                else -> hdr
            }
            compatibleDisplay && runCatching { canDecode(context, track) }.getOrDefault(false)
        }
        Log.i("TvMedia3", "Output HDR10=$hdr HDRVivid=$vivid DolbyVision=$vision tracks=${supported.size}/${tracks.size}")
        return mapOf("hdr" to hdr, "hdrVivid" to vivid, "dolbyVision" to vision, "supported" to supported)
    }

    private fun canDecode(context: Context, track: Map<String, Any>): Boolean {
        val mime = track["mime"] as String
        val format = Format.Builder().setSampleMimeType(mime)
        val codec = track["codec"] as? String
        // Some manifests label the Dolby Vision layer using its HEVC base.
        if (mime != MimeTypes.VIDEO_DOLBY_VISION || codec?.startsWith("dv") == true ||
            codec?.startsWith("dav1") == true) {
            format.setCodecs(codec)
        }
        (track["width"] as? Int)?.takeIf { it > 0 }?.let { format.setWidth(it) }
        (track["height"] as? Int)?.takeIf { it > 0 }?.let { format.setHeight(it) }
        (track["fps"] as? Number)?.toFloat()?.takeIf { it > 0 }?.let { format.setFrameRate(it) }
        val candidate = format.build()
        return MediaCodecUtil.getDecoderInfos(mime, false, false).any {
            it.hardwareAccelerated && it.isFormatSupported(context, candidate)
        }
    }
}
