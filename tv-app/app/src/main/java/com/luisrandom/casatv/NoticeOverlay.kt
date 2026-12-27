package com.luisrandom.casatv

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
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
        val showing = current
        if (showing == null) next()
        else if (showing.key == notice.key) dismiss()
        else hurry(showing)
    }

    /** Hay otro esperando: el de ahora se queda lo justo para leerse, no sus 20 segundos */
    private fun hurry(showing: Notice) {
        if (enteredAt == 0L) return // todavía no entra; al entrar ve la cola
        val left = secondsFor(showing) * 1000L - (SystemClock.uptimeMillis() - enteredAt)
        handler.removeCallbacks(hide)
        handler.postDelayed(hide, left.coerceAtLeast(0))
    }

    private fun secondsFor(notice: Notice) = if (queue.isEmpty()) notice.seconds else min(notice.seconds, MIN_SECONDS)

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
        shownAt[notice.key] = System.currentTimeMillis()
        val addedAt = SystemClock.uptimeMillis()
        val enter = Runnable {
            if (current !== notice || root !== container) return@Runnable
            animate(card, entering = true) { frames ->
                Log.i(TAG, "Entrada: lista en ${enteredAt - addedAt} ms, $frames cuadros")
            }
            handler.postDelayed(hide, secondsFor(notice) * 1000L)
        }
        card.onReady = {
            handler.removeCallbacks(enter)
            enter.run()
        }
        // Por si la tele no avisa que ya dibujó
        handler.postDelayed(enter, 1500)
    }

    private fun dismiss() {
        handler.removeCallbacks(hide)
        val card = (root as? FrameLayout)?.getChildAt(0) as? NoticeCard ?: return
        card.onReady = null
        card.isLeaving = true
        animate(card, entering = false) {
            remove()
            handler.postDelayed({ if (current == null) next() }, 400)
        }
    }

    private fun remove() {
        animator?.cancel()
        handler.removeCallbacks(hide)
        root?.let { runCatching { windows.removeViewImmediate(it) } }
        root = null
        current = null
        enteredAt = 0L
    }

    private var enteredAt = 0L
    private var animator: ValueAnimator? = null

    /** Ver NoticeMotion. Al terminar dice cuántos cuadros se dibujaron. */
    private fun animate(card: NoticeCard, entering: Boolean, onEnd: (Int) -> Unit) {
        animator?.cancel()
        var frames = 0
        var cancelled = false
        if (entering) enteredAt = SystemClock.uptimeMillis()
        animator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = if (entering) NoticeMotion.ENTRANCE else NoticeMotion.EXIT
            interpolator = null // lineal: cada parte lleva su curva
            addUpdateListener {
                val ms = it.animatedFraction * duration
                card.apply(if (entering) NoticeMotion.entering(ms) else NoticeMotion.leaving(ms))
                frames++
            }
            addListener(object : android.animation.AnimatorListenerAdapter() {
                override fun onAnimationCancel(animation: android.animation.Animator) { cancelled = true }
                override fun onAnimationEnd(animation: android.animation.Animator) { if (!cancelled) onEnd(frames) }
            })
            start()
        }
    }

    private fun card(notice: Notice): NoticeCard {
        val icon = ImageView(context).apply {
            setImageResource(when (notice.icon) {
                NoticeIcon.WASHER -> R.drawable.ic_washer
                NoticeIcon.FRIDGE -> R.drawable.ic_fridge
                NoticeIcon.WARNING -> R.drawable.ic_warning
                NoticeIcon.THERMOMETER -> R.drawable.ic_thermometer
                NoticeIcon.DROP -> R.drawable.ic_drop
                NoticeIcon.HOUSE -> R.drawable.ic_house
                NoticeIcon.CLAUDE -> R.drawable.ic_claude
                NoticeIcon.LOCK -> R.drawable.ic_lock
                NoticeIcon.TIMER -> R.drawable.ic_timer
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
        return NoticeCard(context, notice.color).apply {
            minimumWidth = dp(340)
            minimumHeight = dp(72)
            setPadding(dp(13), 0, dp(26), 0)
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
        /** Cuándo salió el último de cada clave: la Mac comprueba que sí se haya visto (StatusServer lee desde otro hilo) */
        val shownAt = java.util.concurrent.ConcurrentHashMap<String, Long>()
        /** Con otro aviso esperando */
        private const val MIN_SECONDS = 7
        fun withAlpha(color: Int, alpha: Float) = (color and 0x00FFFFFF) or ((alpha * 255).toInt() shl 24)
    }
}
