package com.example.piliplus

import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.WindowManager.LayoutParams
import androidx.lifecycle.Lifecycle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.util.WeakHashMap

class MainActivity : AudioServiceActivity() {
    private companion object {
        const val FORCE_TELEVISION = "force_television"
        const val LEANBACK_LAUNCH = "leanback_launch"
    }

    private val tvPreferences by lazy { getSharedPreferences("piliplus_tv", MODE_PRIVATE) }
    private var leanbackLaunch = false
    private var useVideoUnderlay = false
    private var pointer: TvRemotePointer? = null
    private var tvChannel: MethodChannel? = null
    private var diagnosticsChannel: MethodChannel? = null
    private val updater by lazy { TvUpdateInstaller(this) }
    private val updateToken by lazy { TvUpdateToken(this) }
    private var mobileDash: MobileDashChannel? = null
    private var videoOutput: TvVideoOutput? = null
    private class ShortBack {
        var reachedActivity = false
    }

    private val forwardedKeys = WeakHashMap<KeyEvent, ShortBack?>()

    @Suppress("DEPRECATION") // Older TV boxes may advertise only FEATURE_TELEVISION.
    private fun isSystemTelevision(): Boolean {
        val mode = resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK
        return BuildConfig.TV_BUILD || leanbackLaunch || mode == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_TELEVISION)
    }

    private fun isTelevision() = tvPreferences.getBoolean(FORCE_TELEVISION, false) || isSystemTelevision()

    override fun getRenderMode(): RenderMode {
        if (!useVideoUnderlay) return super.getRenderMode()
        // On Chromecast 4K the second SurfaceView stalls Flutter's raster
        // thread. Only the UI uses a texture; video stays on its own surface.
        return if (Build.DEVICE == "sabrina") RenderMode.texture else RenderMode.surface
    }

    override fun getTransparencyMode(): TransparencyMode =
        if (useVideoUnderlay) TransparencyMode.transparent else super.getTransparencyMode()

    override fun onFlutterSurfaceViewCreated(flutterSurfaceView: FlutterSurfaceView) {
        super.onFlutterSurfaceViewCreated(flutterSurfaceView)
        if (!useVideoUnderlay) return
        flutterSurfaceView.setZOrderMediaOverlay(true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        videoOutput = TvVideoOutput(flutterEngine, applicationContext)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        if (!BuildConfig.TV_BUILD) mobileDash = MobileDashChannel(messenger)
        val diagnostics = TvDeviceDiagnostics(applicationContext)
        diagnosticsChannel = MethodChannel(
            messenger, "piliplus/tv_diagnostics", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "inspect") {
                    result.success(diagnostics.inspect())
                } else {
                    result.notImplemented()
                }
            }
        }
        tvChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "piliplus/tv").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "isTelevision" -> result.success(isTelevision())
                    "updateInstallSource" -> result.success(updater.installSource())
                    "verifyUpdate" -> updater.verify(result, call.argument<String>("version"), call.argument<Boolean>("rollback") == true)
                    "updateToken" -> updateToken.handle(call.arguments as String?, result)
                    "installUpdate" -> updater.install(
                        result, call.argument<Boolean>("askPermission") == true,
                        call.argument<String>("version"), call.argument<Boolean>("rollback") == true,
                    )
                    "isSystemTelevision" -> result.success(isSystemTelevision())
                    "setTelevisionOverride" -> {
                        val force = call.arguments
                        if (force is Boolean) {
                            tvPreferences.edit().putBoolean(FORCE_TELEVISION, force).apply()
                            val enabled = isTelevision()
                            if (!enabled) {
                                pointer?.close()
                                pointer = null
                            }
                            result.success(enabled)
                        } else {
                            result.error("invalid_arguments", "Expected a Boolean argument", null)
                        }
                    }
                    "enablePointer" -> {
                        if (isTelevision() && canHandleRemote()) {
                            result.success(remotePointer().enable())
                        } else {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        mobileDash?.close()
        mobileDash = null
        videoOutput?.close()
        videoOutput = null
        pointer?.close()
        pointer = null
        tvChannel?.setMethodCallHandler(null)
        tvChannel = null
        diagnosticsChannel?.setMethodCallHandler(null)
        diagnosticsChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun remotePointer(): TvRemotePointer = pointer ?: TvRemotePointer(
        findViewById(android.R.id.content),
        onLongBack = { tvChannel?.invokeMethod("longBack", null) },
    ).also { pointer = it }

    private fun canHandleRemote() =
        tvChannel != null && lifecycle.currentState == Lifecycle.State.RESUMED && hasWindowFocus()

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (!TvRemotePointer.handles(event.keyCode)) return super.dispatchKeyEvent(event)
        // Flutter can redispatch an unhandled event through the Activity a second time.
        if (forwardedKeys.containsKey(event)) return super.dispatchKeyEvent(event)
        if (pointer == null && !isTelevision()) return super.dispatchKeyEvent(event)
        val fresh = event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0
        if (!fresh || canHandleRemote()) {
            if (fresh && event.keyCode == KeyEvent.KEYCODE_BACK) remotePointer()
            if (pointer?.handleKey(event, ::dispatchShortBack) == true) return true
        }
        forwardedKeys[event] = null
        return super.dispatchKeyEvent(event)
    }

    private fun dispatchShortBack(down: KeyEvent, up: KeyEvent) {
        val press = ShortBack()
        forwardedKeys[down] = press
        forwardedKeys[up] = press
        super.dispatchKeyEvent(down)
        super.dispatchKeyEvent(up)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        forwardedKeys[event]?.reachedActivity = true
        return super.onKeyDown(keyCode, event)
    }

    override fun onKeyUp(keyCode: Int, event: KeyEvent): Boolean {
        val press = forwardedKeys[event]
        if (press != null && (!press.reachedActivity || !canHandleRemote())) return true
        return super.onKeyUp(keyCode, event)
    }

    @Deprecated("Handles system back on platforms using the legacy back callback")
    override fun onBackPressed() {
        if (pointer?.close() != true) super.onBackPressed()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        if (!hasFocus) pointer?.close()
        super.onWindowFocusChanged(hasFocus)
    }

    override fun onPause() {
        pointer?.close()
        super.onPause()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        pointer?.close()
        super.onConfigurationChanged(newConfig)
        if (!isTelevision()) pointer = null
        if (AndroidHelper.isFoldable) {
            AndroidHelper.ToDart.onConfigurationChanged?.run()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        leanbackLaunch = savedInstanceState?.getBoolean(LEANBACK_LAUNCH) == true ||
            intent?.hasCategory(Intent.CATEGORY_LEANBACK_LAUNCHER) == true
        // Keep video on its own surface so Flutter can draw the overlay at
        // display refresh rate even while MediaCodec is decoding 4K video.
        useVideoUnderlay = isTelevision()
        super.onCreate(savedInstanceState)
        if (useVideoUnderlay) {
            // Letterbox bars live behind the transparent Flutter overlay.
            window.setBackgroundDrawable(ColorDrawable(Color.BLACK))
            videoOutput?.underlayHost = findViewById<FlutterView>(FlutterActivity.FLUTTER_VIEW_ID)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
    }

    override fun onNewIntent(intent: Intent) {
        pointer?.close()
        if (intent.hasCategory(Intent.CATEGORY_LEANBACK_LAUNCHER)) leanbackLaunch = true
        super.onNewIntent(intent)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean(LEANBACK_LAUNCH, leanbackLaunch)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        AndroidHelper.ToDart.onUserLeaveHint?.run()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration?) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        AndroidHelper.isPipMode = isInPictureInPictureMode
    }
}
