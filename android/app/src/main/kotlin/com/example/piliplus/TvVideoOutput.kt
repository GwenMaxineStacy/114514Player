package com.example.piliplus

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Rect
import android.media.MediaFormat
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.Gravity
import android.view.PixelCopy
import android.view.Surface
import android.view.SurfaceView
import android.widget.FrameLayout
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.ExoPlaybackException
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.mediacodec.MediaCodecAdapter
import androidx.media3.exoplayer.mediacodec.ForwardingMediaCodecAdapter
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.mediacodec.MediaCodecUtil
import androidx.media3.exoplayer.source.ConcatenatingMediaSource2
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.MergingMediaSource
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

@UnstableApi
class TvVideoOutput(engine: FlutterEngine, private val context: Context) {
    private val textures: TextureRegistry = engine.renderer
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "piliplus/media3")
    private val handler = Handler(Looper.getMainLooper())
    private val sessions = mutableMapOf<Long, Session>()
    private val surfaces = mutableMapOf<Long, SurfaceView>()
    internal var underlayHost: FrameLayout? = null
    private val encoder = Executors.newSingleThreadExecutor()

    init {
        channel.setMethodCallHandler(::handleCall)
    }

    private fun handleCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "hdrSupport") {
            val tracks = call.argument<List<Map<String, Any>>>("tracks").orEmpty()
            encoder.execute {
                val support = runCatching { TvHdrSupport.query(context, tracks) }.getOrNull()
                handler.post { result.success(support) }
            }
            return
        }
        if (call.method == "decoderRates") {
            val width = requireNotNull(call.argument<Int>("width"))
            val height = requireNotNull(call.argument<Int>("height"))
            encoder.execute {
                val rates = runCatching { decoderRates(width, height) }.getOrDefault(emptyMap())
                handler.post { result.success(rates) }
            }
            return
        }
        val id = ((call.arguments as? Map<*, *>)?.get("id") as? Number)?.toLong()
            ?: return result.error("media3", "Missing session id", null)
        val session = sessions[id]
        try {
            fun value() = requireNotNull(call.argument<Number>("value"))
            when (call.method) {
                "open" -> {
                    val replacement = Session(id, call)
                    sessions.put(id, replacement)?.release()
                    try {
                        replacement.configureOutput()
                        layoutUnderlay(id, call.argument("bounds"))
                        replacement.prepare()
                    } catch (error: Exception) {
                        sessions.remove(id)?.release()
                        removeUnderlay(id)
                        throw error
                    }
                }
                "underlay" -> if (session != null) layoutUnderlay(id, call.argument("bounds"))
                "release" -> {
                    sessions.remove(id)?.release()
                    removeUnderlay(id)
                }
                "play" -> session?.play()
                "pause" -> session?.player?.pause()
                "selectAudioTrack" -> {
                    val index = requireNotNull(call.argument<Int>("index"))
                    if (session == null) return result.success(false)
                    return session.selectAudioTrack(index, result)
                }
                "seek" -> session?.seek(value().toLong().coerceAtLeast(0))
                "rate" -> session?.setRate(value().toFloat())
                "volume" -> session?.updateAudio(
                    value().toFloat(), call.argument("leveling"), call.argument("multichannelDb"),
                    call.argument<Number>("measuredGain")?.toFloat()
                )
                "rotate" -> session?.rotate(value().toInt())
                "screenshot" -> if (session != null) return session.screenshot(result)
                else -> return result.notImplemented()
            }
            result.success(null)
        } catch (error: Exception) {
            result.error("media3", error.javaClass.simpleName, null)
        }
    }

    private fun layoutUnderlay(id: Long, bounds: List<Int>?) {
        val host = underlayHost ?: return
        if (bounds == null || sessions[id]?.usesTexture == true) return removeUnderlay(id)
        val frame = Rect(bounds[0], bounds[1], bounds[2], bounds[3])
        val clip = Rect(bounds[4], bounds[5], bounds[6], bounds[7])
        if (!clip.intersect(frame)) return removeUnderlay(id)
        clip.offset(-frame.left, -frame.top)
        val existing = surfaces[id]
        val view = existing ?: SurfaceView(host.context)
        view.clipBounds = clip
        val params = FrameLayout.LayoutParams(frame.width(), frame.height(), Gravity.TOP or Gravity.LEFT)
        params.leftMargin = frame.left
        params.topMargin = frame.top
        if (existing == null) {
            host.addView(view, 0, params)
            surfaces[id] = view
            sessions[id]?.attach(view)
        } else {
            view.layoutParams = params
        }
    }

    private fun removeUnderlay(id: Long) {
        val host = underlayHost ?: return
        val view = surfaces.remove(id) ?: return
        sessions[id]?.attach(null)
        host.removeView(view)
    }

    // The declared size/rate limits can exceed measured throughput on older TVs.
    private fun decoderRates(width: Int, height: Int): Map<String, Double> {
        val rates = mutableMapOf<String, Double>()
        val formats = listOf(
            MimeTypes.VIDEO_H264, MimeTypes.VIDEO_H265, MimeTypes.VIDEO_AV1, MimeTypes.VIDEO_DOLBY_VISION
        )
        for (mime in formats) {
            val rate = runCatching { hardwareRate(mime, width, height) }.getOrNull()
            if (rate != null) rates[mime] = rate
        }
        return rates
    }

    // A missing benchmark is inconclusive. Only report zero when no hardware
    // decoder accepts the dimensions, including rotated portrait playback.
    private fun hardwareRate(mime: String, width: Int, height: Int): Double? {
        for (decoder in MediaCodecUtil.getDecoderInfos(mime, false, false)) {
            if (!decoder.hardwareAccelerated) continue
            val caps = decoder.capabilities?.videoCapabilities ?: return null
            val measured = when {
                caps.isSizeSupported(width, height) -> caps.getAchievableFrameRatesFor(width, height)
                width < height && caps.isSizeSupported(height, width) ->
                    caps.getAchievableFrameRatesFor(height, width)
                else -> continue
            }
            return measured?.upper?.takeIf { it > 0 }
        }
        return 0.0
    }

    private fun rotation(degrees: Int): Int {
        require(degrees % 90 == 0)
        return (degrees % 360 + 360) % 360
    }

    private class VideoRenderers(
        context: Context,
        private val degrees: Int,
        private val leveler: TvPcmLeveler,
        private val passthrough: Boolean,
        private val pace25: Boolean,
        speed: Float
    ) : DefaultRenderersFactory(context) {
        @Volatile var playbackSpeed = speed

        override fun buildAudioSink(
            context: Context,
            enableFloatOutput: Boolean,
            enableAudioTrackPlaybackParams: Boolean
        ): AudioSink {
            val sink = DefaultAudioSink.Builder(context)
                .setEnableFloatOutput(false)
                .setEnableAudioOutputPlaybackParameters(enableAudioTrackPlaybackParams)
                .setAudioProcessors(arrayOf(leveler))
                .build()
            // Let Media3 negotiate the active route only when the user opts in.
            if (passthrough) return sink
            return object : ForwardingAudioSink(sink) {
                override fun supportsFormat(format: Format): Boolean =
                    format.sampleMimeType == MimeTypes.AUDIO_RAW && super.supportsFormat(format)

                override fun getFormatSupport(format: Format): Int =
                    if (format.sampleMimeType == MimeTypes.AUDIO_RAW) super.getFormatSupport(format)
                    else AudioSink.SINK_FORMAT_UNSUPPORTED
            }
        }

        override fun getCodecAdapterFactory(): MediaCodecAdapter.Factory {
            val factory = super.getCodecAdapterFactory()
            if (degrees == 0 && !pace25) return factory
            return MediaCodecAdapter.Factory { config ->
                if (config.surface != null && degrees != 0) {
                    val angle = (config.format.rotationDegrees + degrees) % 360
                    config.mediaFormat.setInteger(MediaFormat.KEY_ROTATION, angle)
                }
                val adapter = factory.createAdapter(config)
                if (!pace25 || config.surface == null) return@Factory adapter
                // VIDAA still reports 60 Hz during 50 Hz playback. Media3
                // snaps 25 fps releases to alternating 33/50 ms intervals.
                object : ForwardingMediaCodecAdapter(adapter) {
                    private var lastNs = 0L

                    override fun flush() {
                        lastNs = 0L
                        super.flush()
                    }

                    override fun releaseOutputBuffer(index: Int, renderTimeStampNs: Long) {
                        val expected = lastNs + 40_000_000L
                        // Follow the player clock on seeks, rate changes and drops.
                        lastNs = if (playbackSpeed == 1f && lastNs != 0L &&
                            renderTimeStampNs - expected in -15_000_000L..15_000_000L
                        ) expected else renderTimeStampNs
                        super.releaseOutputBuffer(index, lastNs)
                    }
                }
            }
        }
    }

    private inner class Session(val id: Long, call: MethodCall) : Runnable {
        private val live = call.argument<Boolean>("live") == true
        private val hisense = Build.VERSION.SDK_INT == 28 && Build.BOARD == "hisense_m7642_cn"
        private val sourceFps = call.argument<Number>("sourceFps")?.toDouble() ?: 0.0
        private val pace25 = hisense && !live && sourceFps == 25.0
        private val audioOnly = call.argument<Boolean>("audioOnly") == true
        private var audio = call.argument<String>("audio")?.takeIf { it.isNotBlank() }
        private var alternateAudio = call.argument<List<String>>("alternateAudio").orEmpty()
        private var audioIndex = call.argument<Int>("audioIndex") ?: 0
        private var pendingSelection: MethodChannel.Result? = null
        private var requestedIndex = 0
        private var initialSelection = true
        private var audioSwitchUntil = 0L
        private val fallbackAudio = call.argument<String>("fallbackAudio")?.takeIf { it.isNotBlank() }
        private var usingFallback = false
        private val video = call.argument<String>("video")?.takeIf { it.isNotBlank() }
        private val primary get() = requireNotNull(if (audioOnly) audio ?: video else video)
        private val segments = call.argument<List<Map<String, Any>>>("segments")
        private val primaryPath = Uri.parse(primary).path.orEmpty()
        private var hls = primaryPath.endsWith(".m3u8", ignoreCase = true)
        private val initialPosition = call.argument<Number>("position")?.toLong()?.coerceAtLeast(0) ?: 0L
        private var volume = call.argument<Number>("volume")?.toFloat() ?: 1f
        private var leveling = call.argument<Boolean>("leveling") == true
        private var measuredGain = call.argument<Number>("measuredGain")?.toFloat()
        private var multichannelDb = call.argument<Int>("multichannelDb") ?: 0
        private var passthrough = call.argument<Boolean>("passthrough") == true
        private var audioOutput: String? = null
        private var leveler: TvPcmLeveler? = null
        private val initialRate = call.argument<Number>("rate")?.toFloat() ?: 1f
        private var degrees = rotation(call.argument<Number>("rotate")?.toInt() ?: 0)
        private var retries = 0
        private var retrying = false
        private var readySince = 0L
        private var firstFrameWaitSince = 0L
        private var retriedHardware = false
        private var rendered = false
        private var tunnelEnded = false

        fun play() {
            val exo = player ?: return
            if (tunnelEnded || exo.playbackState == Player.STATE_ENDED) seek(0L)
            exo.play()
        }

        fun seek(position: Long) {
            val exo = player ?: return
            // On VIDAA a tunneled seek to exact EOF can stall the decoder until
            // timeout while its audio clock keeps advancing past the duration.
            if (!live && exo.isTunnelingEnabled && exo.duration > 0 && position >= exo.duration) {
                if (exo.playWhenReady) {
                    finishTunnel(exo)
                } else {
                    // A paused seek must not trigger the next episode.
                    tunnelEnded = false
                    exo.seekTo((exo.duration - 100L).coerceAtLeast(0L))
                }
                return
            }
            tunnelEnded = false
            exo.seekTo(position)
        }

        private fun finishTunnel(exo: ExoPlayer) {
            tunnelEnded = true
            exo.pause()
            requestState()
        }
        private var videoDecoder: String? = null
        private var capturing = false
        private val sourceWidth = call.argument<Int>("sourceWidth") ?: 0
        private val sourceHeight = call.argument<Int>("sourceHeight") ?: 0
        // On VIDAA the regular 4K surface competes with the Flutter overlay
        // for display slots. Only use sideband playback for the tested stream type.
        private val supportedTiming =
            (sourceWidth == 3840 && sourceFps in 59.9..60.0) ||
            ((sourceWidth == 3840 || sourceWidth == 3996) && sourceFps in 23.97..24.0)
        private var allowTunnel = hisense && !live && !audioOnly &&
            sourceHeight == 2160 && supportedTiming &&
            call.argument<Boolean>("allowTunneling") == true
        private var tunnelSelector: DefaultTrackSelector? = null
        private val codec = call.argument<String>("sourceCodec").orEmpty().lowercase()
        private val avc = codec.startsWith("avc")
        private var texture: TextureRegistry.SurfaceTextureEntry? = null
        private var textureSurface: Surface? = null
        val usesTexture get() = textureSurface != null

        fun configureOutput() {
            // Separate layers alternate 10/30 ms at 50 Hz and regularly miss
            // an overlay refresh when a 1 fps music video updates its cover.
            // Low-resolution HEVC at ~30 fps also makes the overlay alternate
            // between 25 and 8 ms despite regular Flutter submissions.
            val lowResolutionHevc = sourceFps in 29.9..30.31 &&
                sourceWidth in 1..720 && sourceHeight in 1..576 &&
                (codec.startsWith("hev") || codec.startsWith("hvc"))
            val shareSurface = (avc && (pace25 || sourceFps == 1.0)) || lowResolutionHevc
            if (!hisense || live || !shareSurface || audioOnly || sourceWidth !in 1..1920 ||
                sourceHeight !in 1..1080
            ) return
            try {
                val entry = textures.createSurfaceTexture()
                texture = entry
                entry.surfaceTexture().setDefaultBufferSize(sourceWidth, sourceHeight)
                textureSurface = Surface(entry.surfaceTexture())
            } catch (_: RuntimeException) {
                texture?.release()
                texture = null
            }
        }

        var player: ExoPlayer? = null
            private set

        private val upstream = DefaultDataSource.Factory(
            context, DefaultHttpDataSource.Factory().apply {
                call.argument<String>("ua")?.let { setUserAgent(it) }
                call.argument<String>("referer")?.takeIf { it.isNotBlank() }?.let {
                    setDefaultRequestProperties(mapOf("Referer" to it))
                }
            }
        )
        private val sources = DefaultMediaSourceFactory(upstream)
        @Volatile private var bufferedMs = 0L
        @Volatile private var cdnStats: String? = null
        private val parallelCdn = call.argument<Boolean>("parallelCdn") == true
        private val videoBandwidth = call.argument<Number>("videoBandwidth")?.toLong() ?: 0L
        private val dashSources = call.argument<Map<String, List<String>>>("dashBackupUrls")
            .orEmpty().mapValues { (primaryUrl, backups) ->
                DefaultMediaSourceFactory(
                    TvDashDataSource.Factory(
                        upstream, primaryUrl, backups,
                        parallel = parallelCdn && primaryUrl == primary,
                        bandwidth = if (primaryUrl == primary) videoBandwidth else 0L,
                        bufferedMs = { bufferedMs },
                        onStats = {
                            if (primaryUrl == primary) {
                                cdnStats = it
                                if (it.startsWith("DASH ")) Log.i("TvMedia3", it)
                            }
                        },
                        onDelivery = { bytes ->
                            Log.i("TvMedia3", "DASH delivered bytes=$bytes")
                        },
                    )
                )
            }

        private fun source(path: String): MediaSource {
            val uri = if (path.startsWith("/")) Uri.fromFile(File(path)) else Uri.parse(path)
            val item = MediaItem.Builder().setUri(uri)
            if ((path == primary && hls) || uri.path?.endsWith(".m3u8", ignoreCase = true) == true) {
                item.setMimeType(MimeTypes.APPLICATION_M3U8)
            }
            val factory = if (live || hls || !segments.isNullOrEmpty()) sources
                else dashSources[path] ?: sources
            return factory.createMediaSource(item.build())
        }

        private fun disableTunnel() {
            allowTunnel = false
            val selector = tunnelSelector ?: return
            tunnelSelector = null
            selector.setParameters(selector.buildUponParameters().setTunnelingEnabled(false))
        }

        fun setRate(rate: Float) {
            // The tunneled audio clock stays at 1x even when Media3 reports 1.25x.
            if (rate != 1f) disableTunnel()
            player?.setPlaybackSpeed(rate)
        }

        fun updateAudio(
            gain: Float, enabled: Boolean?, trimDb: Int? = null, correction: Float? = measuredGain
        ) {
            measuredGain = correction
            volume = if (gain.isFinite()) gain.coerceAtLeast(0f) else 0f
            if (enabled != null) leveling = enabled
            if (trimDb != null) multichannelDb = trimDb
            if (volume > 1f) disableTunnel()
            // Include attenuation before peak protection on the forced 16-bit PCM path.
            val pcmVolume = if (passthrough) volume.coerceAtLeast(1f) else volume
            leveler?.settings = TvPcmLeveler.Settings(leveling, pcmVolume, multichannelDb, measuredGain)
            player?.volume = if (passthrough) volume.coerceAtMost(1f) else 1f
        }

        // Media3 prefixes each merged group id with its child source index.
        // Child zero is video, followed by the primary audio and then the dubs.
        private fun selectGroup(exo: ExoPlayer, index: Int): Boolean {
            if (index !in 0..alternateAudio.size) return false
            val group = exo.currentTracks.groups.firstOrNull {
                it.type == C.TRACK_TYPE_AUDIO && it.isTrackSupported(0) &&
                    it.mediaTrackGroup.id.startsWith("${index + 1}:")
            } ?: return false
            exo.trackSelectionParameters = exo.trackSelectionParameters.buildUpon()
                .setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, 0))
                .build()
            return true
        }

        private val selectionTimeout = Runnable {
            val pending = pendingSelection ?: return@Runnable
            pendingSelection = null
            player?.let { selectGroup(it, audioIndex) }
            pending.success(false)
        }

        fun selectAudioTrack(index: Int, result: MethodChannel.Result) {
            val exo = player
            if (exo == null || retrying || pendingSelection != null || alternateAudio.isEmpty() ||
                audioOnly || !selectGroup(exo, index)
            ) return result.success(false)
            if (index == audioIndex) return result.success(true)
            audioSwitchUntil = SystemClock.elapsedRealtime() + 2000L
            requestedIndex = index
            pendingSelection = result
            handler.postDelayed(selectionTimeout, 5000L)
        }

        fun prepare() {
            val previous = player
            val position = if (tunnelEnded) 0L else previous?.currentPosition ?: initialPosition
            val rate = previous?.playbackParameters?.speed ?: initialRate
            val play = previous?.playWhenReady ?: false
            releasePlayer()
            initialSelection = true
            val processor = TvPcmLeveler()
            leveler = processor
            audioOutput = null
            val renderers = VideoRenderers(
                context, degrees, processor, passthrough && volume > 0f,
                pace25 && usesTexture, rate
            )
            renderers.setEnableDecoderFallback(true)
            val previousDecoder = stalledDecoder
            renderers.setMediaCodecSelector(MediaCodecSelector { mime, secure, tunneling ->
                val decoders = MediaCodecUtil.getDecoderInfos(mime, secure, tunneling)
                if (MimeTypes.isVideo(mime)) {
                    decoders.filter { it.hardwareAccelerated && !it.softwareOnly }
                        .sortedBy { it.name == previousDecoder }
                } else {
                    decoders
                }
            })
            val builder = ExoPlayer.Builder(context, renderers)
            if (allowTunnel && rate == 1f && volume <= 1f && degrees == 0) {
                val selector = DefaultTrackSelector(context)
                selector.setParameters(selector.buildUponParameters().setTunnelingEnabled(true))
                builder.setTrackSelector(selector)
                tunnelSelector = selector
            }
            val exo = builder.build()
            player = exo
            exo.addAnalyticsListener(object : AnalyticsListener {
                override fun onAudioTrackInitialized(
                    eventTime: AnalyticsListener.EventTime,
                    audioTrackConfig: AudioSink.AudioTrackConfig
                ) {
                    if (player !== exo) return
                    audioOutput = when (val encoding = audioTrackConfig.encoding) {
                        C.ENCODING_E_AC3_JOC -> "直通 · E-AC-3 JOC"
                        C.ENCODING_E_AC3 -> "直通 · E-AC-3"
                        C.ENCODING_AC3 -> "直通 · AC-3"
                        C.ENCODING_DOLBY_TRUEHD -> "直通 · TrueHD"
                        C.ENCODING_DTS -> "直通 · DTS"
                        C.ENCODING_DTS_HD -> "直通 · DTS-HD"
                        C.ENCODING_PCM_16BIT, C.ENCODING_PCM_FLOAT, C.ENCODING_PCM_8BIT,
                        C.ENCODING_PCM_24BIT, C.ENCODING_PCM_32BIT -> {
                            val channels = Integer.bitCount(audioTrackConfig.channelConfig)
                            if (channels > 0) "PCM · $channels 声道" else "PCM"
                        }
                        else -> "AudioTrack · $encoding"
                    }
                    if (BuildConfig.DEBUG || BuildConfig.APPLICATION_ID.endsWith(".dev")) {
                        Log.i("TvMedia3", "Session $id: audio=${exo.audioFormat?.sampleMimeType} output=$audioOutput mask=${audioTrackConfig.channelConfig.toString(16)} rate=${audioTrackConfig.sampleRate}")
                    }
                }

                override fun onVideoDecoderInitialized(
                    eventTime: AnalyticsListener.EventTime,
                    decoderName: String,
                    initializedTimestampMs: Long,
                    initializationDurationMs: Long
                ) {
                    if (player !== exo) return
                    videoDecoder = decoderName
                    if (BuildConfig.DEBUG || BuildConfig.APPLICATION_ID.endsWith(".dev")) {
                        Log.i("TvMedia3", "Session $id: video decoder=$decoderName tunnel=${exo.isTunnelingEnabled}")
                    }
                }
            })
            exo.addListener(object : Player.Listener {
                override fun onEvents(player: Player, events: Player.Events) {
                    if (this@Session.player !== player || retrying) return
                    if (events.containsAny(
                            Player.EVENT_PLAY_WHEN_READY_CHANGED,
                            Player.EVENT_POSITION_DISCONTINUITY,
                            Player.EVENT_PLAYBACK_STATE_CHANGED
                        )
                    ) {
                        // Remote keys can arrive between the periodic position samples.
                        requestState()
                    }
                }

                override fun onPlayerError(error: PlaybackException) {
                    if (player === exo) recover(error)
                }

                override fun onTracksChanged(tracks: Tracks) {
                    if (player !== exo || retrying) return
                    if (alternateAudio.isNotEmpty() && tracks.containsType(C.TRACK_TYPE_AUDIO)) {
                        if (initialSelection) {
                            initialSelection = false
                            selectGroup(exo, audioIndex)
                        }
                        val pending = pendingSelection
                        if (pending != null && tracks.groups.any {
                                it.type == C.TRACK_TYPE_AUDIO && it.isSelected &&
                                    it.mediaTrackGroup.id.startsWith("${requestedIndex + 1}:")
                            }) {
                            handler.removeCallbacks(selectionTimeout)
                            pendingSelection = null
                            audioIndex = requestedIndex
                            pending.success(true)
                        }
                    }
                    if (player === exo && !retrying && tracks.containsType(C.TRACK_TYPE_AUDIO) &&
                        !tracks.isTypeSupported(C.TRACK_TYPE_AUDIO)
                    ) retryWithAac()
                }

                override fun onPlaybackParametersChanged(playbackParameters: PlaybackParameters) {
                    renderers.playbackSpeed = playbackParameters.speed
                }

                override fun onPlaybackStateChanged(playbackState: Int) {
                    if (player === exo && playbackState == Player.STATE_READY) audioSwitchUntil = 0L
                    if (player === exo && live && playbackState == Player.STATE_ENDED) {
                        reconnect()
                    }
                }

                override fun onRenderedFirstFrame() {
                    if (player === exo) rendered = true
                }
            })
            updateAudio(volume, leveling)
            exo.setPlaybackSpeed(rate)
            if (audioOnly) {
                exo.trackSelectionParameters = exo.trackSelectionParameters.buildUpon()
                    .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, true)
                    .build()
            } else if (usesTexture) {
                exo.setVideoSurface(textureSurface)
            } else {
                exo.setVideoSurfaceView(surfaces[id])
            }
            val media = if (!segments.isNullOrEmpty()) {
                val sequence = ConcatenatingMediaSource2.Builder()
                for (segment in segments) {
                    val duration = (segment.getValue("duration") as Number).toLong()
                    sequence.add(source(segment.getValue("url") as String), duration)
                }
                sequence.build()
            } else if (!audioOnly && audio != null && audio != primary) {
                val sources = listOf(primary, requireNotNull(audio)) + alternateAudio
                MergingMediaSource(*sources.map(::source).toTypedArray())
            } else {
                source(primary)
            }
            if (live) exo.setMediaSource(media) else exo.setMediaSource(media, position)
            exo.playWhenReady = play
            exo.prepare()
            requestState()
        }

        private fun requestState() {
            handler.removeCallbacks(this)
            handler.post(this)
        }

        fun attach(view: SurfaceView?) {
            if (usesTexture) return
            rendered = false
            if (!audioOnly) player?.setVideoSurfaceView(view)
        }

        fun rotate(angle: Int) {
            val normalized = rotation(angle)
            if (audioOnly || normalized == degrees) return
            degrees = normalized
            if (!retrying) restart.run()
        }

        private val restart = Runnable {
            if (sessions[id] === this) {
                try {
                    prepare()
                } catch (error: Exception) {
                    Log.w("TvMedia3", "Restart failed: ${error.javaClass.simpleName}")
                    fail()
                }
            }
        }

        private fun retryWithAac(): Boolean {
            if (audioIndex != 0 || usingFallback || fallbackAudio == null || fallbackAudio == audio) return false
            usingFallback = true
            audio = fallbackAudio
            passthrough = false
            retrying = true
            handler.post(restart)
            return true
        }

        private fun recover(error: PlaybackException) {
            if (retrying) return
            Log.w("TvMedia3", "Session $id: ${error.errorCodeName}")
            // Merged sources prepare together. A broken optional URL must not
            // prevent the primary stream from starting.
            if (!rendered && alternateAudio.isNotEmpty() && audioIndex == 0 &&
                error is ExoPlaybackException && error.type == ExoPlaybackException.TYPE_SOURCE
            ) {
                alternateAudio = emptyList()
                retrying = true
                handler.post(restart)
                return
            }
            if (tunnelSelector != null && error is ExoPlaybackException &&
                error.type == ExoPlaybackException.TYPE_RENDERER
            ) {
                allowTunnel = false
                retrying = true
                handler.post(restart)
                return
            }
            val mime = (error as? ExoPlaybackException)?.rendererFormat?.sampleMimeType
            when (error.errorCode) {
                PlaybackException.ERROR_CODE_AUDIO_TRACK_INIT_FAILED,
                PlaybackException.ERROR_CODE_AUDIO_TRACK_WRITE_FAILED -> {
                    if (!passthrough) {
                        if (!retryWithAac()) fail()
                        return
                    }
                    passthrough = false
                    retrying = true
                    handler.post(restart)
                }
                PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED -> {
                    if (!live || hls || primaryPath.endsWith(".flv", ignoreCase = true)) return fail()
                    hls = true
                    retrying = true
                    handler.post(restart)
                }
                PlaybackException.ERROR_CODE_DECODER_INIT_FAILED,
                PlaybackException.ERROR_CODE_DECODER_QUERY_FAILED,
                PlaybackException.ERROR_CODE_DECODING_FAILED,
                PlaybackException.ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES,
                PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED,
                PlaybackException.ERROR_CODE_DECODING_RESOURCES_RECLAIMED -> {
                    if (mime?.startsWith("audio/") == true) {
                        if (!retryWithAac()) fail()
                        return
                    }
                    retryHardware()
                }
                PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW,
                PlaybackException.ERROR_CODE_IO_UNSPECIFIED,
                PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED,
                PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT -> reconnect()
                PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS -> {
                    val status = (error.cause as? HttpDataSource.InvalidResponseCodeException)?.responseCode
                    if (status == 408 || status == 429 || (status != null && status >= 500)) {
                        reconnect()
                    } else {
                        fail()
                    }
                }
                else -> fail()
            }
        }

        private fun reconnect() {
            if (retrying) return
            if (retries >= 3) return fail()
            retrying = true
            handler.postDelayed(restart, 500L shl retries)
            retries++
        }

        private fun fail(missingFirstFrame: Boolean = false) {
            if (sessions[id] !== this) return
            sessions.remove(id)
            player?.let { sendState(it, failed = true) }
            release()
            removeUnderlay(id)
            channel.invokeMethod("failed", mapOf("id" to id, "missingFirstFrame" to missingFirstFrame))
        }

        private var stalledDecoder: String? = null

        private fun retryHardware() {
            if (retriedHardware) return fail()
            retriedHardware = true
            stalledDecoder = videoDecoder
            allowTunnel = false
            retrying = true
            handler.post(restart)
        }

        // Some VIDAA decoders accept input indefinitely without output or an error.
        private fun recoverMissingFirstFrame(exo: ExoPlayer): Boolean {
            val waiting = hisense && !live && !audioOnly && !rendered &&
                !retrying && exo.playWhenReady && exo.playbackState == Player.STATE_BUFFERING &&
                videoDecoder != null && exo.videoDecoderCounters?.renderedOutputBufferCount == 0 &&
                exo.totalBufferedDuration >= 5_000L &&
                (textureSurface ?: surfaces[id]?.holder?.surface)?.isValid == true
            if (!waiting) {
                firstFrameWaitSince = 0L
                return false
            }
            val now = SystemClock.elapsedRealtime()
            if (firstFrameWaitSince == 0L) firstFrameWaitSince = now
            if (now - firstFrameWaitSince < 6_000L) return false
            Log.w("TvMedia3", "Session $id: no first frame from $videoDecoder, buffered=${exo.totalBufferedDuration}ms")
            if (retriedHardware) {
                fail(missingFirstFrame = true)
                return true
            }
            retryHardware()
            return true
        }

        override fun run() {
            val exo = player ?: return
            if (!live && !tunnelEnded && exo.isTunnelingEnabled && exo.isPlaying &&
                exo.duration > 0 && exo.currentPosition - exo.duration >= 500L &&
                exo.bufferedPosition >= exo.duration
            ) {
                finishTunnel(exo)
                return
            }
            if (recoverMissingFirstFrame(exo)) return
            if (exo.isPlaying) {
                val now = SystemClock.elapsedRealtime()
                if (readySince == 0L) readySince = now
                if (now - readySince >= 10_000L) retries = 0
            } else {
                readySince = 0L
            }
            sendState(exo)
            handler.postDelayed(this, if (exo.isPlaying || exo.isLoading) 250L else 500L)
        }

        private fun sendState(exo: ExoPlayer, failed: Boolean = false) {
            bufferedMs = exo.totalBufferedDuration
            val counters = exo.videoDecoderCounters
            counters?.ensureUpdated()
            val size = exo.videoSize
            val swap = degrees == 90 || degrees == 270
            val ended = !failed && !live && (tunnelEnded || exo.playbackState == Player.STATE_ENDED)
            channel.invokeMethod("state", mapOf(
                "id" to id, "position" to if (tunnelEnded) exo.duration.coerceAtLeast(0) else exo.currentPosition,
                "duration" to exo.duration.coerceAtLeast(0), "buffer" to exo.bufferedPosition,
                "playing" to (!failed && exo.playWhenReady && !ended),
                "buffering" to (!failed && (retrying || exo.playbackState == Player.STATE_BUFFERING)),
                "switchingAudio" to (rendered && SystemClock.elapsedRealtime() < audioSwitchUntil),
                "ended" to ended,
                "frames" to counters?.renderedOutputBufferCount,
                "textureId" to texture?.id(),
                "decoder" to videoDecoder,
                "audioFormat" to exo.audioFormat?.sampleMimeType,
                "cdnStats" to cdnStats,
                "audioOutput" to if (usingFallback) "已回退 AAC · ${audioOutput ?: "检测中"}" else audioOutput,
                "audioRate" to exo.audioFormat?.sampleRate,
                "fps" to exo.videoFormat?.frameRate,
                "skipped" to counters?.skippedOutputBufferCount,
                "drops" to counters?.droppedBufferCount,
                "format" to (exo.videoFormat ?: exo.audioFormat)?.sampleMimeType,
                "pixelRatio" to if (swap) 1f / size.pixelWidthHeightRatio else size.pixelWidthHeightRatio,
                "width" to if (swap) size.height else size.width,
                "height" to if (swap) size.width else size.height
            ))
        }

        fun screenshot(result: MethodChannel.Result) {
            val view = surfaces[id]
            val exo = player
            val surface = textureSurface ?: view?.holder?.surface
            val width = view?.width ?: sourceWidth
            val height = view?.height ?: sourceHeight
            if (capturing || !rendered || exo == null || surface == null ||
                !surface.isValid || width <= 0 || height <= 0
            ) return result.success(null)

            val bitmap = try {
                Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            } catch (_: OutOfMemoryError) {
                return result.success(null)
            }
            capturing = true
            fun finish(bytes: ByteArray?) {
                capturing = false
                bitmap.recycle()
                result.success(if (player === exo && surfaces[id] === view) bytes else null)
            }
            try {
                PixelCopy.request(surface, bitmap, { status ->
                    if (status != PixelCopy.SUCCESS || player !== exo || surfaces[id] !== view) {
                        finish(null)
                    } else {
                        encoder.execute {
                            val png = try {
                                val output = ByteArrayOutputStream()
                                if (bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) {
                                    output.toByteArray()
                                } else null
                            } catch (_: OutOfMemoryError) {
                                null
                            } catch (_: RuntimeException) {
                                null
                            }
                            handler.post { finish(png) }
                        }
                    }
                }, handler)
            } catch (_: IllegalArgumentException) {
                finish(null)
            }
        }

        fun release() {
            releasePlayer()
            textureSurface?.release()
            textureSurface = null
            texture?.release()
            texture = null
        }

        private fun releasePlayer() {
            audioSwitchUntil = 0L
            handler.removeCallbacks(selectionTimeout)
            pendingSelection?.success(false)
            pendingSelection = null
            handler.removeCallbacks(this)
            handler.removeCallbacks(restart)
            retrying = false
            readySince = 0L
            firstFrameWaitSince = 0L
            rendered = false
            videoDecoder = null
            val old = player
            player = null
            tunnelSelector = null
            leveler = null
            old?.release()
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        sessions.values.forEach { it.release() }
        sessions.clear()
        if (underlayHost != null) surfaces.keys.toList().forEach(::removeUnderlay)
        underlayHost = null
        surfaces.clear()
        encoder.shutdown()
    }
}
