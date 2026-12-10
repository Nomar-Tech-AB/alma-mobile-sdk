package se.nomar.alma.internal

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.view.View
import android.view.animation.AccelerateDecelerateInterpolator

/**
 * Native stand-in for the chat page while it loads: a round avatar and two text lines at the top
 * (the page header) and an input pill at the bottom. Pulses softly; the activity fades it out when
 * the page posts `ready`. Draws no background, the parent supplies it.
 */
internal class SkeletonView(context: Context) : View(context) {
    private val density = resources.displayMetrics.density
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val rect = RectF()
    private var pulse = 1f

    private val animator = ValueAnimator.ofFloat(0.45f, 1f).apply {
        duration = 900
        repeatMode = ValueAnimator.REVERSE
        repeatCount = ValueAnimator.INFINITE
        interpolator = AccelerateDecelerateInterpolator()
        addUpdateListener {
            pulse = it.animatedValue as Float
            invalidate()
        }
    }

    var dark: Boolean = false
        set(value) {
            field = value
            invalidate()
        }

    private fun dp(value: Float) = value * density

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        if (!animator.isStarted) animator.start()
    }

    override fun onDetachedFromWindow() {
        animator.cancel()
        super.onDetachedFromWindow()
    }

    override fun onVisibilityChanged(changedView: View, visibility: Int) {
        super.onVisibilityChanged(changedView, visibility)
        if (visibility != VISIBLE) animator.cancel() else if (isAttachedToWindow && !animator.isStarted) animator.start()
    }

    override fun onDraw(canvas: Canvas) {
        val base = if (dark) Color.WHITE else Color.BLACK
        val maxAlpha = if (dark) 0.16f else 0.09f
        paint.color = base
        paint.alpha = (255 * maxAlpha * pulse).toInt()

        val w = width.toFloat()
        val h = height.toFloat()
        val side = dp(16f)

        // Header: avatar + two lines.
        val avatar = dp(40f)
        val top = dp(14f)
        canvas.drawCircle(side + avatar / 2, top + avatar / 2, avatar / 2, paint)
        val textLeft = side + avatar + dp(12f)
        line(canvas, textLeft, top + dp(7f), dp(140f), dp(12f))
        line(canvas, textLeft, top + dp(25f), dp(88f), dp(10f))

        // Input pill.
        val pillH = dp(48f)
        val pillBottom = h - dp(12f)
        rect.set(side, pillBottom - pillH, w - side, pillBottom)
        canvas.drawRoundRect(rect, pillH / 2, pillH / 2, paint)
    }

    private fun line(canvas: Canvas, left: Float, top: Float, width: Float, height: Float) {
        rect.set(left, top, left + width, top + height)
        canvas.drawRoundRect(rect, height / 2, height / 2, paint)
    }
}
