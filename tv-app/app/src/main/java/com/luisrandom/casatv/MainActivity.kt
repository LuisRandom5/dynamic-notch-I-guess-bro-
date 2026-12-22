package com.luisrandom.casatv

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import kotlin.concurrent.thread

/** Conectar la cuenta y ver que todo funciona. El resto del tiempo la app no se ve. */
class MainActivity : Activity() {
    private lateinit var store: Store
    private lateinit var column: LinearLayout
    private var busy = false
    private var nextFocus: String? = null
    private var error: String? = null
    // Lo escrito se conserva tras un error: con el control remoto cuesta volver a teclearlo
    private var typedEmail = ""
    private var typedPassword = ""

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        store = Store(this)
        if (BuildConfig.DEBUG) intent.getStringExtra("testServer")?.let { store.testServer = it }
        column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(56), dp(36), dp(56), dp(36))
        }
        setContentView(ScrollView(this).apply { addView(column) })
    }

    override fun onStart() {
        super.onStart()
        WatcherService.Status.onChange = { if (store.isSignedIn) render() }
        if (store.isSignedIn) {
            WatchdogJob.schedule(this)
            WatcherService.start(this)
        }
        render()
    }

    override fun onStop() {
        WatcherService.Status.onChange = null
        super.onStop()
    }

    private fun render() {
        // Al redibujar por datos nuevos, el control se queda en el mismo botón
        val focused = nextFocus ?: column.focusedChild?.tag
        nextFocus = null
        column.removeAllViews()
        label("Casa TV", 30f, Color.WHITE)
        if (store.isSignedIn) renderStatus() else renderSignIn()
        (focused?.let { column.findViewWithTag<View>(it) } ?: column.findViewWithTag(FIRST))?.requestFocus()
    }

    private fun renderSignIn() {
        label("Avisa en esta tele cuando la ropa esté lista o el refri se quede abierto, sin necesitar la Mac.", 16f, GRAY)
        label("Usa el correo y la contraseña de ConnectLife que ya usas en Dynamic Notch.", 16f, GRAY)
        val email = field("Correo", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)
        email.setText(typedEmail)
        email.setSelection(typedEmail.length)
        email.tag = FIRST
        val password = field("Contraseña", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD)
        password.imeOptions = EditorInfo.IME_ACTION_DONE or NO_FULLSCREEN
        password.setText(typedPassword)
        password.setSelection(typedPassword.length)
        password.tag = "password"
        val connect = button(if (busy) "Conectando…" else "Conectar", "connect") {
            signIn(email.text.toString().trim(), password.text.toString())
        }
        connect.isEnabled = !busy
        error?.let { label(it, 15f, AlertEngine.ORANGE) }
    }

    private fun signIn(email: String, password: String) {
        if (busy) return
        typedEmail = email
        typedPassword = password
        if (email.isEmpty() || password.isEmpty()) {
            error = "Escribe el correo y la contraseña."
            return render()
        }
        busy = true
        error = null
        render()
        thread {
            val problem = try {
                ConnectLifeClient(email, password, store.testServer).appliances()
                store.signIn(email, password)
                null
            } catch (e: InvalidCredentials) {
                e.message
            } catch (e: TermsNotAccepted) {
                e.message
            } catch (e: Exception) {
                "No se pudo conectar con ConnectLife. Revisa el internet de la tele e inténtalo de nuevo."
            }
            runOnUiThread {
                busy = false
                error = problem
                nextFocus = if (problem == null) FIRST else "password"
                if (problem == null) {
                    typedPassword = ""
                    WatchdogJob.schedule(this)
                    WatcherService.start(this, WatcherService.ACTION_RELOAD)
                }
                if (!isDestroyed) render()
            }
        }
    }

    private fun renderStatus() {
        val problem = WatcherService.Status.problem
        val canDraw = Settings.canDrawOverlays(this)
        when {
            !canDraw -> label("Falta permitir que Casa TV muestre avisos encima de otras apps.", 16f, AlertEngine.ORANGE)
            problem != null -> label(problem, 16f, AlertEngine.ORANGE)
            else -> label("Funcionando. Ya puedes salir: los avisos aparecen solos.", 16f, AlertEngine.GREEN)
        }
        for ((name, detail) in WatcherService.Status.rows) label("$name: $detail", 20f, Color.WHITE)
        if (!canDraw) button("Permitir avisos", "permit") { openOverlaySettings() }
        button("Mostrar un aviso de prueba", FIRST) { WatcherService.start(this, WatcherService.ACTION_TEST) }
        button("Cerrar sesión", "signout") {
            store.signOut()
            WatcherService.start(this, WatcherService.ACTION_RELOAD)
            render()
        }
        label("Cuenta: ${store.email}", 14f, GRAY)
    }

    private fun openOverlaySettings() {
        try {
            startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
        } catch (_: Exception) {
            // Algunas teles no traen esa pantalla: se da por ADB (tv-app/README.md)
            WatcherService.Status.problem = "Esta tele no tiene esa pantalla: el permiso se da desde la Mac."
            render()
        }
    }

    // MARK: piezas

    private fun label(value: String, size: Float, color: Int) = TextView(this).apply {
        text = value
        textSize = size
        setTextColor(color)
        column.addView(this, params(8))
    }

    private fun field(hintText: String, type: Int) = EditText(this).apply {
        hint = hintText
        inputType = type
        textSize = 18f
        setTextColor(Color.WHITE)
        setHintTextColor(GRAY)
        // Sin setSingleLine(): quitaría los puntos de la contraseña y se vería en la tele
        imeOptions = NO_FULLSCREEN
        setPadding(dp(16), dp(12), dp(16), dp(12))
        background = focusBackground(0xFF1C1C1E.toInt(), 0xFF2C2C2E.toInt())
        column.addView(this, params(12, dp(420)))
    }

    private fun button(value: String, tagName: String, onClick: () -> Unit) = Button(this).apply {
        text = value
        tag = tagName
        isAllCaps = false
        textSize = 17f
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        stateListAnimator = null
        background = focusBackground(0xFF2C2C2E.toInt(), AlertEngine.BLUE)
        setPadding(dp(20), dp(10), dp(20), dp(10))
        setOnClickListener { onClick() }
        column.addView(this, params(14, dp(420)))
    }

    /** En la tele se navega con flechas: lo enfocado tiene que notarse desde el sillón */
    private fun focusBackground(normal: Int, focused: Int) = StateListDrawable().apply {
        fun shape(color: Int, stroke: Int) = GradientDrawable().apply {
            cornerRadius = dp(12).toFloat()
            setColor(color)
            setStroke(dp(2), stroke)
        }
        addState(intArrayOf(android.R.attr.state_focused), shape(focused, Color.WHITE))
        addState(intArrayOf(), shape(normal, Color.TRANSPARENT))
    }

    private fun params(top: Int, width: Int = LinearLayout.LayoutParams.WRAP_CONTENT) =
        LinearLayout.LayoutParams(width, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(top) }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    private companion object {
        const val FIRST = "first"
        const val NO_FULLSCREEN = EditorInfo.IME_FLAG_NO_FULLSCREEN or EditorInfo.IME_FLAG_NO_EXTRACT_UI
        const val GRAY = 0xFFAEAEB2.toInt()
    }
}
