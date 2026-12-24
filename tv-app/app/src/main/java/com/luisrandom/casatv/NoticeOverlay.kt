package com.luisrandom.casatv

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.animation.AccelerateInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.min

/** Dibuja los avisos encima de lo que estén viendo, uno a la vez, con la forma de la isla. Sólo desde el hilo principal. */
class NoticeOverlay(private val context: Context, private val corner: () -> Int) {
    private val windows = context.getSystemService(WindowManager::class.java)
    private val handler = Handler(Looper.getMainLooper())
    private val queue = ArrayDeque<Notice>()
    private var current: Notice? = null
    private var root: View? = null
    private val hide = Runnable { dismiss() }

    fun show(notice: Notice) {
        queue.removeAll { it.key == notice.key }
        queue.addLast(notice)
        if (current == null) next() else if (current?.key == notice.key) dismiss()
    }

    fun clear(key: String) {
        queue.removeAll { it.key == key }
        if (current?.key == key) dismiss()
    }

    /** Al apagar la pantalla o cerrar el servicio */
    fun removeAll() {
        queue.clear()
        remove()
    }

    private fun next() {
        val notice = queue.removeFirstOrNull() ?: return
        if (!Settings.canDrawOverlays(context)) return
        val card = card(notice)
        // El margen deja lugar al rebote de la entrada
        val container = FrameLayout(context).apply {
            clipChildren = false
            clipToPadding = false
            setPadding(dp(30), dp(12), dp(30), dp(12))
            addView(card)
        }
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = when (corner()) {
                1 -> Gravity.TOP or Gravity.START
                2 -> Gravity.BOTTOM or Gravity.END
                3 -> Gravity.BOTTOM or Gravity.START
                4 -> Gravity.CENTER
                else -> Gravity.TOP or Gravity.END
            }
            if (gravity != Gravity.CENTER) y = dp(12)
            title = "Casa TV"
        }
        try {
            windows.addView(container, params)
        } catch (e: Exception) {
            Log.w(TAG, "No se pudo mostrar el aviso", e)
            return
        }
        root = container
        current = notice
        Log.i(TAG, "Aviso: ${notice.title}")
        animate(card, entering = true) {}
        handler.postDelayed(hide, notice.seconds * 1000L)
    }

    private fun dismiss() {
        handler.removeCallbacks(hide)
        val card = (root as? FrameLayout)?.getChildAt(0) ?: return
        animate(card, entering = false) {
            remove()
            handler.postDelayed({ if (current == null) next() }, 400)
        }
    }

    private fun remove() {
        handler.removeCallbacks(hide)
        root?.let { runCatching { windows.removeViewImmediate(it) } }
        root = null
        current = null
    }

    /** La cápsula nace pequeña y se expande con rebote; luego aparece lo de adentro. Al irse se recoge rápido. */
    private fun animate(card: View, entering: Boolean, onEnd: () -> Unit) {
        val content = (card as LinearLayout).let { c -> (0 until c.childCount).map(c::getChildAt) }
        fun apply(shape: Float, inside: Float) {
            card.scaleX = 0.2f + 0.8f * shape
            card.scaleY = 0.6f + 0.4f * min(shape, 1.05f)
            card.alpha = min(1f, shape * 4)
            content.forEach { it.alpha = inside }
        }
        apply(if (entering) 0f else 1f, if (entering) 0f else 1f)
        val overshoot = OvershootInterpolator(1.4f)
        val accelerate = AccelerateInterpolator()
        ValueAnimator.ofFloat(0f, 1f).apply {
            duration = if (entering) 560 else 200
            interpolator = null // lineal: cada parte lleva su curva
            addUpdateListener {
                val t = it.animatedFraction
                if (entering) apply(overshoot.getInterpolation(min(1f, t / 0.75f)), ((t - 0.4f) / 0.5f).coerceIn(0f, 1f))
                else apply(1f - accelerate.getInterpolation(t), (1f - t / 0.4f).coerceIn(0f, 1f))
            }
            addListener(object : android.animation.AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: android.animation.Animator) = onEnd()
            })
        }.start()
    }

    private fun card(notice: Notice): LinearLayout {
        val icon = ImageView(context).apply {
            setImageResource(when (notice.icon) {
                NoticeIcon.WASHER -> R.drawable.ic_washer
                NoticeIcon.FRIDGE -> R.drawable.ic_fridge
                NoticeIcon.WARNING -> R.drawable.ic_warning
                NoticeIcon.THERMOMETER -> R.drawable.ic_thermometer
                NoticeIcon.DROP -> R.drawable.ic_drop
                NoticeIcon.HOUSE -> R.drawable.ic_house
                NoticeIcon.CLAUDE -> R.drawable.ic_claude
            })
            setColorFilter(notice.color, android.graphics.PorterDuff.Mode.MULTIPLY)
            setPadding(dp(11), dp(11), dp(11), dp(11))
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(withAlpha(notice.color, 0.22f))
            }
        }
        val texts = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            addView(text(notice.title, 19f, Color.WHITE, true))
            addView(text(notice.message, 14.5f, withAlpha(Color.WHITE, 0.62f), false))
        }
        return LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            minimumWidth = dp(340)
            minimumHeight = dp(72)
            setPadding(dp(13), 0, dp(26), 0)
            background = GradientDrawable().apply {
                cornerRadius = dp(36).toFloat()
                setColor(Color.BLACK)
                setStroke(dp(1), withAlpha(notice.color, 0.35f))
            }
            addView(icon, LinearLayout.LayoutParams(dp(46), dp(46)))
            addView(texts, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT).apply { marginStart = dp(14) })
        }
    }

    private fun text(value: String, size: Float, color: Int, bold: Boolean) = TextView(context).apply {
        text = value
        // dp y no sp: la tarjeta mide lo mismo aunque la tele tenga la letra grande
        setTextSize(TypedValue.COMPLEX_UNIT_DIP, size)
        setTextColor(color)
        typeface = Typeface.create("sans-serif-medium", if (bold) Typeface.BOLD else Typeface.NORMAL)
        maxLines = 1
        maxWidth = dp(460)
        ellipsize = android.text.TextUtils.TruncateAt.END
        includeFontPadding = false
        setPadding(0, dp(2), 0, dp(2))
    }

    private fun dp(value: Int) = (value * context.resources.displayMetrics.density).toInt()

    companion object {
        const val TAG = "CasaTV"
        fun withAlpha(color: Int, alpha: Float) = (color and 0x00FFFFFF) or ((alpha * 255).toInt() shl 24)
    }
}
