package com.luisrandom.casatv

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.view.Gravity
import android.widget.LinearLayout
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/** Cómo entra y sale un aviso: las mismas curvas y tiempos que en la Mac (TVNoticeRenderer.gif) */
object NoticeMotion {
    const val ENTRANCE = 600L
    const val EXIT = 160L

    /** [expansion] 0 = nada, 1 = completa (un poco más en el rebote); [content] = opacidad de lo de adentro */
    data class Frame(val expansion: Float, val content: Float)

    fun entering(ms: Float) = Frame(easeOutBack(min(1f, ms / 420f)), smoothstep((ms - 200f) / 320f))
    fun leaving(ms: Float) = Frame(1f - min(1f, max(0f, ms / EXIT)).pow(2), 1f - smoothstep(ms / 60f))

    private fun easeOutBack(x: Float): Float {
        val c = 1.70158f
        return 1 + (c + 1) * (x - 1).pow(3) + c * (x - 1).pow(2)
    }

    private fun smoothstep(x: Float): Float {
        val t = x.coerceIn(0f, 1f)
        return t * t * (3 - 2 * t)
    }
}

/**
 * La cápsula negra de un aviso. Crece como la isla: nace casi redonda y se ensancha desde el centro. Lo de adentro no se
 * estira: aparece en su lugar, recortado por la cápsula.
 */
class NoticeCard(context: Context, color: Int) : LinearLayout(context) {
    private val density = resources.displayMetrics.density
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = Color.BLACK }
    private val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = density
        this.color = color
    }
    private val rect = RectF()
    private val shape = Path()
    private var frame = NoticeMotion.Frame(0f, 0f)

    private var draws = 0
    /** Una vez, cuando la tele ya puede dibujar. La primera vez tarda, y la entrada se perdía mientras tanto. */
    var onReady: (() -> Unit)? = null

    init {
        orientation = HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setWillNotDraw(false)
    }

    fun apply(value: NoticeMotion.Frame) {
        frame = value
        invalidate()
    }

    override fun dispatchDraw(canvas: Canvas) {
        // El segundo dibujo espera a que el primero haya llegado a la pantalla
        if (onReady != null && ++draws >= 2) {
            val ready = onReady
            onReady = null
            post { ready?.invoke() }
        } else if (onReady != null) {
            postInvalidateOnAnimation()
        }
        val e = frame.expansion
        if (e <= 0.02f) return
        val h = height * (0.55f + 0.45f * min(e, 1.06f))
        val w = height * 0.55f + (width - height * 0.55f) * e
        rect.set((width - w) / 2, (height - h) / 2, (width + w) / 2, (height + h) / 2)
        canvas.drawRoundRect(rect, h / 2, h / 2, fill)
        border.alpha = (255 * 0.35f * min(1f, e)).toInt()
        val half = border.strokeWidth / 2
        if (frame.content > 0f) {
            shape.rewind()
            shape.addRoundRect(rect, h / 2, h / 2, Path.Direction.CW)
            val saved = canvas.save()
            canvas.clipPath(shape)
            canvas.saveLayerAlpha(0f, 0f, width.toFloat(), height.toFloat(), (255 * frame.content).toInt())
            val scale = 0.94f + 0.06f * frame.content
            canvas.scale(scale, scale, width / 2f, height / 2f)
            super.dispatchDraw(canvas)
            canvas.restoreToCount(saved)
        }
        rect.inset(half, half)
        canvas.drawRoundRect(rect, h / 2, h / 2, border)
    }
}
