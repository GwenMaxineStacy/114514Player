package com.example.piliplus

import android.app.ActivityManager
import android.content.Context
import android.hardware.display.DisplayManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaCodecList
import android.media.MediaDrm
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Process
import android.view.Display
import java.util.UUID

internal class TvDeviceDiagnostics(private val context: Context) {
    private companion object {
        const val UNKNOWN = "unknown"
        val widevine = UUID.fromString("edef8ba9-79d6-4ace-a3c8-27dcd51d21ed")
        val resolutions = listOf(
            640 to 360, 854 to 480, 720 to 480, 720 to 576, 1280 to 720,
            1920 to 1080, 2560 to 1440, 3840 to 2160, 4096 to 2160, 7680 to 4320,
        )
    }

    // Vendor services can fail independently. Never return exception text or device IDs.
    private inline fun <T> probe(read: () -> T): T? = try {
        read()
    } catch (_: Exception) {
        null
    } catch (_: LinkageError) {
        null
    }

    fun inspect(): Map<String, String> {
        val data = linkedMapOf(
            "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "androidVersion" to Build.VERSION.RELEASE,
            "sdkInt" to Build.VERSION.SDK_INT.toString(),
            "soc" to if (Build.VERSION.SDK_INT >= 31) Build.SOC_MODEL else UNKNOWN,
            "abis" to Build.SUPPORTED_ABIS.joinToString(", "),
            "process64Bit" to Process.is64Bit().toString(),
            "totalMemoryMiB" to UNKNOWN, "availableMemoryMiB" to UNKNOWN,
            "lowRamDevice" to UNKNOWN, "displayMode" to UNKNOWN,
            "displayModes" to UNKNOWN, "refreshRateHz" to UNKNOWN, "hdrTypes" to UNKNOWN,
            "hardwareDecoders" to UNKNOWN, "decoderLimits" to UNKNOWN,
            "audioOutputs" to UNKNOWN, "audioEncodings" to UNKNOWN, "audioPassthrough" to UNKNOWN,
            "widevineLevel" to (probe { widevineLevel() } ?: UNKNOWN),
            "networkTransport" to UNKNOWN, "networkValidated" to UNKNOWN,
            "networkMetered" to UNKNOWN, "downstreamKbps" to UNKNOWN, "upstreamKbps" to UNKNOWN,
        )
        probe {
            val manager = context.getSystemService(ActivityManager::class.java) ?: return@probe
            data["lowRamDevice"] = manager.isLowRamDevice.toString()
            val memory = ActivityManager.MemoryInfo()
            manager.getMemoryInfo(memory)
            data["totalMemoryMiB"] = (memory.totalMem / 1048576).toString()
            data["availableMemoryMiB"] = (memory.availMem / 1048576).toString()
        }
        probe { display(data) }
        probe { video(data) }
        probe { audio(data) }
        probe { network(data) }
        return data
    }

    @Suppress("DEPRECATION")
    private fun display(data: MutableMap<String, String>) {
        val display = context.getSystemService(DisplayManager::class.java)
            ?.getDisplay(Display.DEFAULT_DISPLAY) ?: return
        fun describe(mode: Display.Mode) =
            "${mode.physicalWidth}x${mode.physicalHeight} @ ${mode.refreshRate} Hz"
        data["displayMode"] = describe(display.mode)
        data["refreshRateHz"] = display.refreshRate.toString()
        data["displayModes"] = display.supportedModes.map(::describe).distinct().joinToString("\n")
        val hdr = display.hdrCapabilities ?: return
        data["hdrTypes"] = hdr.supportedHdrTypes.joinToString(", ") {
            when (it) {
                Display.HdrCapabilities.HDR_TYPE_DOLBY_VISION -> "Dolby Vision"
                Display.HdrCapabilities.HDR_TYPE_HDR10 -> "HDR10"
                Display.HdrCapabilities.HDR_TYPE_HLG -> "HLG"
                Display.HdrCapabilities.HDR_TYPE_HDR10_PLUS -> "HDR10+"
                else -> "HDR($it)"
            }
        }.ifEmpty { "none" }
    }

    private fun video(data: MutableMap<String, String>) {
        val decoders = mutableListOf<String>()
        val limits = mutableListOf<String>()
        val verified = Build.VERSION.SDK_INT >= 29
        for (codec in MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos) {
            if (codec.isEncoder) continue
            if (Build.VERSION.SDK_INT >= 29 && (codec.isAlias || !codec.isHardwareAccelerated)) continue
            for (mime in codec.supportedTypes) {
                if (!mime.startsWith("video/")) continue
                val label = "${codec.name} $mime" + if (verified) "" else " [unverified]"
                decoders.add(label)
                val caps = probe { codec.getCapabilitiesForType(mime).videoCapabilities }
                if (caps == null) {
                    limits.add("$label $UNKNOWN")
                    continue
                }
                // Android reports a single bitrate range for the entire codec/MIME pair.
                val bitrate = probe { caps.bitrateRange.upper.toString() } ?: UNKNOWN
                for ((width, height) in resolutions) {
                    val size = "${width}x$height"
                    val fps = probe {
                        if (!caps.isSizeSupported(width, height)) return@probe "unsupported"
                        caps.getSupportedFrameRatesFor(width, height).upper.toString()
                    } ?: UNKNOWN
                    val detail = if (fps == "unsupported") fps else "maxFps=$fps"
                    limits.add("$label $size $detail codecMaxBps=$bitrate")
                }
            }
        }
        data["hardwareDecoders"] = decoders.joinToString("\n").ifEmpty { "none" }
        data["decoderLimits"] = limits.joinToString("\n").ifEmpty { "none" }
    }

    private fun outputName(type: Int) = when (type) {
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "Speaker"
        AudioDeviceInfo.TYPE_HDMI -> "HDMI"
        AudioDeviceInfo.TYPE_HDMI_ARC -> "HDMI ARC"
        AudioDeviceInfo.TYPE_HDMI_EARC -> "HDMI eARC"
        AudioDeviceInfo.TYPE_LINE_DIGITAL -> "S/PDIF"
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "Bluetooth A2DP"
        AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "Bluetooth SCO"
        AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> "Headphones"
        AudioDeviceInfo.TYPE_WIRED_HEADSET -> "Headset"
        AudioDeviceInfo.TYPE_USB_DEVICE -> "USB"
        AudioDeviceInfo.TYPE_USB_HEADSET -> "USB headset"
        else -> "type($type)"
    }

    private fun encodingName(code: Int) = when (code) {
        AudioFormat.ENCODING_PCM_8BIT -> "PCM 8"
        AudioFormat.ENCODING_PCM_16BIT -> "PCM 16"
        AudioFormat.ENCODING_PCM_24BIT_PACKED -> "PCM 24"
        AudioFormat.ENCODING_PCM_32BIT -> "PCM 32"
        AudioFormat.ENCODING_PCM_FLOAT -> "PCM float"
        AudioFormat.ENCODING_IEC61937 -> "IEC61937"
        AudioFormat.ENCODING_AC3 -> "AC-3"
        AudioFormat.ENCODING_E_AC3 -> "E-AC-3"
        AudioFormat.ENCODING_E_AC3_JOC -> "E-AC-3 JOC"
        AudioFormat.ENCODING_DOLBY_TRUEHD -> "TrueHD"
        AudioFormat.ENCODING_DTS -> "DTS"
        AudioFormat.ENCODING_DTS_HD -> "DTS-HD"
        AudioFormat.ENCODING_AC4 -> "AC-4"
        AudioFormat.ENCODING_DOLBY_MAT -> "Dolby MAT"
        else -> "encoding($code)"
    }

    private fun audio(data: MutableMap<String, String>) {
        val outputs = context.getSystemService(AudioManager::class.java)
            ?.getDevices(AudioManager.GET_DEVICES_OUTPUTS) ?: return
        data["audioOutputs"] = outputs.joinToString("\n") {
            val channels = it.channelCounts.joinToString(",").ifEmpty { UNKNOWN }
            "${outputName(it.type)} channels=$channels"
        }.ifEmpty { "none" }
        data["audioEncodings"] = outputs.joinToString("\n") { device ->
            val formats = device.encodings.map(::encodingName).joinToString(", ").ifEmpty { UNKNOWN }
            "${outputName(device.type)} $formats"
        }.ifEmpty { "none" }
        if (Build.VERSION.SDK_INT < 29) return
        val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build()
        val formats = listOf(
            AudioFormat.ENCODING_AC3, AudioFormat.ENCODING_E_AC3,
            AudioFormat.ENCODING_E_AC3_JOC, AudioFormat.ENCODING_DOLBY_TRUEHD,
            AudioFormat.ENCODING_DTS, AudioFormat.ENCODING_DTS_HD, AudioFormat.ENCODING_AC4,
        )
        val layouts = mapOf(
            "2.0" to AudioFormat.CHANNEL_OUT_STEREO,
            "5.1" to AudioFormat.CHANNEL_OUT_5POINT1,
            "7.1" to AudioFormat.CHANNEL_OUT_7POINT1_SURROUND,
        )
        data["audioPassthrough"] = formats.flatMap { code ->
            layouts.map { (layout, mask) ->
                val support = probe {
                    val format = AudioFormat.Builder().setEncoding(code).setSampleRate(48000)
                        .setChannelMask(mask).build()
                    if (Build.VERSION.SDK_INT >= 33) {
                        val flags = AudioManager.getDirectPlaybackSupport(format, attributes)
                        "bitstream=${(flags and AudioManager.DIRECT_PLAYBACK_BITSTREAM_SUPPORTED) != 0}"
                    } else {
                        @Suppress("DEPRECATION")
                        "direct=${AudioTrack.isDirectPlaybackSupported(format, attributes)} bitstream=$UNKNOWN"
                    }
                } ?: UNKNOWN
                "${encodingName(code)} 48000Hz $layout $support"
            }
        }.joinToString("\n")
    }

    @Suppress("DEPRECATION")
    private fun widevineLevel(): String {
        if (!MediaDrm.isCryptoSchemeSupported(widevine)) return "unsupported"
        val drm = MediaDrm(widevine)
        return try {
            drm.getPropertyString("securityLevel").ifBlank { UNKNOWN }
        } finally {
            if (Build.VERSION.SDK_INT >= 28) drm.close() else drm.release()
        }
    }

    private fun network(data: MutableMap<String, String>) {
        val manager = context.getSystemService(ConnectivityManager::class.java) ?: return
        val active = manager.activeNetwork
        if (active == null) {
            data["networkTransport"] = "none"
            return
        }
        val caps = manager.getNetworkCapabilities(active) ?: return
        val transports = mapOf(
            NetworkCapabilities.TRANSPORT_ETHERNET to "Ethernet",
            NetworkCapabilities.TRANSPORT_WIFI to "Wi-Fi",
            NetworkCapabilities.TRANSPORT_CELLULAR to "Cellular",
            NetworkCapabilities.TRANSPORT_VPN to "VPN",
            NetworkCapabilities.TRANSPORT_BLUETOOTH to "Bluetooth",
        )
        data["networkTransport"] = transports.filterKeys(caps::hasTransport)
            .values.joinToString(", ").ifEmpty { "other" }
        data["networkValidated"] = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED).toString()
        data["networkMetered"] = (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)).toString()
        if (caps.linkDownstreamBandwidthKbps > 0) data["downstreamKbps"] = caps.linkDownstreamBandwidthKbps.toString()
        if (caps.linkUpstreamBandwidthKbps > 0) data["upstreamKbps"] = caps.linkUpstreamBandwidthKbps.toString()
    }
}
