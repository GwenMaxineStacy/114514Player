package com.example.piliplus

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.ViewTreeObserver
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

/** The overlay only draws. The content hierarchy receives touch in its own coordinates. */
internal class TvRemotePointer(
    private val host: ViewGroup,
    private val onLongBack: () -> Unit,
) {
    companion object {
        fun handles(key: Int) = when (key) {
            KeyEvent.KEYCODE_BACK,
            KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT,
            KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN,
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> true
            else -> false
        }
    }

    private val density get() = host.resources.displayMetrics.density
    private val overlay = object : View(host.context) {
        override fun onDraw(canvas: Canvas) = drawPointer(canvas)
    }
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val heldKeys = mutableSetOf<Pair<Int, Int>>()
    private var active = false
    private var choosing = false
    private var drag = false
    private var dragArmed = false
    private var x = 0f
    private var y = 0f
    private var downTime: Long? = null
    private var pressKey: Pair<Int, Int>? = null
    private var pendingBack: KeyEvent? = null
    private val longBack = Runnable {
        if (pendingBack != null) {
            close()
            onLongBack()
        }
    }

    private val layoutListener = ViewTreeObserver.OnGlobalLayoutListener {
        if (!canPoint() || (active && (overlay.width != host.width || overlay.height != host.height))) close()
    }

    private fun canPoint() = host.isAttachedToWindow && host.hasWindowFocus() &&
        host.width > 0 && host.height > 0 &&
        ViewCompat.getRootWindowInsets(host)?.isVisible(WindowInsetsCompat.Type.ime()) == false

    fun enable(): Boolean {
        if (!canPoint()) return false
        if (active) return true
        if (pendingBack == null) host.viewTreeObserver.addOnGlobalLayoutListener(layoutListener)
        host.removeCallbacks(longBack)
        pendingBack = null
        x = host.width / 2f
        y = host.height / 2f
        choosing = true
        drag = false
        active = true
        overlay.layout(0, 0, host.width, host.height)
        host.overlay.add(overlay)
        return true
    }

    fun close(): Boolean {
        if (!active && pendingBack == null) return false
        host.removeCallbacks(longBack)
        pendingBack = null
        host.viewTreeObserver.removeOnGlobalLayoutListener(layoutListener)
        if (!active) return false
        active = false
        dragArmed = false
        host.overlay.remove(overlay)
        pressKey = null
        touch(MotionEvent.ACTION_CANCEL)
        return true
    }

    fun handleKey(event: KeyEvent, dispatchShortBack: (KeyEvent, KeyEvent) -> Unit): Boolean {
        val key = event.keyCode
        if (!handles(key)) return false
        val keyId = event.deviceId to key
        val fresh = event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0
        if ((active || pendingBack != null) && !canPoint()) close()

        // Finish consuming the same physical press even if Back or focus loss closed the overlay.
        if (fresh && heldKeys.remove(keyId) && keyId == pressKey) {
            pressKey = null
            touch(MotionEvent.ACTION_CANCEL)
        }
        if (event.action == KeyEvent.ACTION_UP) {
            if (!heldKeys.remove(keyId)) return false
            val down = pendingBack
            if (key == KeyEvent.KEYCODE_BACK && down != null && down.deviceId == event.deviceId) {
                close()
                if (event.isCanceled) return true
                if (event.eventTime - down.eventTime >= ViewConfiguration.getLongPressTimeout()) {
                    onLongBack()
                } else {
                    dispatchShortBack(down, KeyEvent(event))
                }
                return true
            }
            if (active && keyId == pressKey) {
                pressKey = null
                if (event.isCanceled) {
                    dragArmed = false
                    touch(MotionEvent.ACTION_CANCEL)
                }
                else if (!drag) touch(MotionEvent.ACTION_UP)
                overlay.invalidate()
            }
            return true
        }
        if (event.action != KeyEvent.ACTION_DOWN) return false
        if (!fresh && keyId !in heldKeys) return false
        if (!active) {
            if (key == KeyEvent.KEYCODE_BACK && event.isLongPress &&
                pendingBack?.deviceId == event.deviceId) {
                longBack.run()
                return true
            }
            if (!fresh) return true
            if (key != KeyEvent.KEYCODE_BACK || !canPoint()) return false
            heldKeys.add(keyId)
            if (pendingBack != null && pendingBack?.deviceId != event.deviceId) return true
            close()
            pendingBack = KeyEvent(event)
            host.viewTreeObserver.addOnGlobalLayoutListener(layoutListener)
            host.postDelayed(longBack, ViewConfiguration.getLongPressTimeout().toLong())
            return true
        }

        // Record ownership before dispatch: a touch can synchronously change window focus.
        heldKeys.add(keyId)
        when (key) {
            KeyEvent.KEYCODE_BACK -> if (fresh) close()
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER ->
                if (fresh && pressKey == null) {
                    if (choosing) {
                        choosing = false
                    } else {
                        pressKey = keyId
                        if (drag) {
                            dragArmed = !dragArmed
                            if (!dragArmed) touch(MotionEvent.ACTION_UP)
                        } else {
                            touch(MotionEvent.ACTION_DOWN)
                        }
                    }
                }
            else -> if (choosing) {
                if (key == KeyEvent.KEYCODE_DPAD_LEFT) drag = false
                if (key == KeyEvent.KEYCODE_DPAD_RIGHT) drag = true
            } else {
                val startDrag = dragArmed && downTime == null
                if (startDrag) touch(MotionEvent.ACTION_DOWN)
                val step = if (startDrag) {
                    maxOf(24 * density, ViewConfiguration.get(host.context).scaledTouchSlop + density)
                } else {
                    density * (4 + event.repeatCount.coerceAtMost(8) * 2)
                }
                when (key) {
                    KeyEvent.KEYCODE_DPAD_LEFT -> x -= step
                    KeyEvent.KEYCODE_DPAD_RIGHT -> x += step
                    KeyEvent.KEYCODE_DPAD_UP -> y -= step
                    KeyEvent.KEYCODE_DPAD_DOWN -> y += step
                }
                x = x.coerceIn(0f, (host.width - 1).coerceAtLeast(0).toFloat())
                y = y.coerceIn(0f, (host.height - 1).coerceAtLeast(0).toFloat())
                touch(MotionEvent.ACTION_MOVE)
            }
        }
        overlay.invalidate()
        return true
    }

    private fun touch(action: Int) {
        val now = SystemClock.uptimeMillis()
        if (action == MotionEvent.ACTION_DOWN) downTime = now
        val start = downTime ?: return
        if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) downTime = null
        val finger = MotionEvent.PointerProperties().apply {
            id = 0
            toolType = MotionEvent.TOOL_TYPE_FINGER
        }
        val position = MotionEvent.PointerCoords().apply {
            x = this@TvRemotePointer.x
            y = this@TvRemotePointer.y
            pressure = if (downTime == null) 0f else 1f
            size = 1f
        }
        val event = MotionEvent.obtain(
            start, now, action, 1, arrayOf(finger), arrayOf(position),
            0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0
        )
        try {
            host.dispatchTouchEvent(event)
        } finally {
            event.recycle()
        }
    }

    private fun drawPointer(canvas: Canvas) {
        if (choosing) {
            val label = if (drag) "← 点击     [ 拖动 ]    OK 确认" else "[ 点击 ]     拖动 →    OK 确认"
            paint.textSize = 18 * density
            paint.textAlign = Paint.Align.CENTER
            val halfWidth = paint.measureText(label) / 2 + 16 * density
            val cx = host.width / 2f
            val cy = host.height / 2f
            paint.color = 0xEA242332.toInt()
            canvas.drawRoundRect(RectF(cx - halfWidth, cy - 24 * density, cx + halfWidth, cy + 24 * density),
                8 * density, 8 * density, paint)
            paint.color = Color.WHITE
            canvas.drawText(label, cx, cy - (paint.ascent() + paint.descent()) / 2, paint)
            return
        }
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = 4 * density
        paint.color = Color.BLACK
        canvas.drawCircle(x, y, 9 * density, paint)
        paint.strokeWidth = 2 * density
        paint.color = if (dragArmed || downTime != null) Color.CYAN else Color.WHITE
        canvas.drawCircle(x, y, 9 * density, paint)
        paint.style = Paint.Style.FILL
        canvas.drawCircle(x, y, 2 * density, paint)
    }
}
