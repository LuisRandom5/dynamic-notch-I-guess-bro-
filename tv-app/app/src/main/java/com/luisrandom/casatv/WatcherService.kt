package com.luisrandom.casatv

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import org.json.JSONObject
import kotlin.math.min
import kotlin.math.pow

/**
 * Pregunta a ConnectLife cada minuto (30 s si hay algo que vigilar) y muestra los avisos. Con la pantalla apagada los
 * guarda; al prenderla pregunta de nuevo y sólo muestra lo que sigue siendo cierto.
 */
class WatcherService : Service() {
    private data class Pending(val notice: Notice, val since: Long)

    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("casa-watcher").apply { start() }
    private val worker by lazy { Handler(thread.looper) }
    private lateinit var store: Store
    private lateinit var overlay: NoticeOverlay
    private lateinit var server: StatusServer

    // Sólo se tocan en `worker`
    private var client: ConnectLifeClient? = null
    private var engine = AlertEngine()
    private val pending = LinkedHashMap<String, Pending>()
    private var failures = 0
    /** Recién prendida la Wi-Fi tarda unos segundos: se insiste pronto en vez de esperar un minuto */
    private var quickRetries = 0

    private val poll = Runnable { pollOnce() }
    private val screen = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == Intent.ACTION_SCREEN_ON) {
                worker.post { quickRetries = 6 }
                schedule(4_000)
            } else {
                overlay.removeAll()
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        store = Store(this)
        overlay = NoticeOverlay(this) { store.corner }
        startInForeground()
        registerReceiver(screen, IntentFilter(Intent.ACTION_SCREEN_ON).apply { addAction(Intent.ACTION_SCREEN_OFF) })
        server = StatusServer(::statusJson).also { it.start() }
        worker.post { reload() }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_RELOAD -> worker.post { reload() }
            // La cola es la misma que la de los avisos propios: salen uno tras otro, no encimados
            ACTION_SHOW -> MacNotice.parse(intent.getStringExtra(EXTRA_NOTICE))?.let {
                store.corner = it.corner
                main.post { overlay.show(it.notice) }
            }
            ACTION_CLEAR -> macClearKey(intent.getStringExtra(EXTRA_NOTICE))?.let { main.post { overlay.clear(it) } }
            ACTION_TEST -> main.post {
                overlay.show(Notice("test", "Así se ven los avisos", "Casa TV · funciona sin la Mac", NoticeIcon.WASHER,
                    AlertEngine.BLUE, 8))
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        unregisterReceiver(screen)
        server.stop()
        overlay.removeAll()
        thread.quitSafely()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?) = null

    /** Al arrancar y al cambiar de cuenta */
    private fun reload() {
        engine = AlertEngine(store.engineState)
        pending.clear()
        failures = 0
        quickRetries = 6
        val email = store.email
        val password = store.password()
        client = if (email != null && password != null) ConnectLifeClient(email, password, store.testServer) else null
        report(if (client == null) "Falta conectar la cuenta" else "Preguntando a ConnectLife…", emptyList())
        schedule(0)
    }

    private fun schedule(delay: Long) {
        worker.removeCallbacks(poll)
        worker.postDelayed(poll, delay)
    }

    private fun pollOnce() {
        val client = client ?: return
        try {
            val appliances = client.appliances()
            val now = System.currentTimeMillis()
            val washer = appliances.firstOrNull { it.isWasher }?.let(::Washer)
            val fridge = appliances.firstOrNull { it.isFridge }?.let(::Fridge)
            for (event in engine.update(washer, fridge, now)) {
                when (event) {
                    is AlertEvent.Show -> pending[event.notice.key] = Pending(event.notice, now)
                    is AlertEvent.Clear -> {
                        pending.remove(event.key)
                        main.post { overlay.clear(event.key) }
                    }
                }
            }
            store.engineState = engine.state
            store.lastSuccessAt = now
            failures = 0
            quickRetries = 0
            report(null, listOfNotNull(washer?.let { it.name to it.title }, fridge?.let { it.name to it.title }))
            flush(now)
            schedule(if (engine.wantsFastPolling) 30_000 else 60_000)
        } catch (e: InvalidCredentials) {
            // No se insiste: bloquearía la cuenta. Se vuelve a entrar desde la pantalla de la app.
            this.client = null
            report(e.message, emptyList())
        } catch (e: TermsNotAccepted) {
            this.client = null
            report(e.message, emptyList())
        } catch (e: Exception) {
            Log.w(NoticeOverlay.TAG, "Falló la consulta: ${e.javaClass.simpleName}")
            report("Sin conexión con ConnectLife; se reintenta solo", null)
            if (quickRetries > 0) {
                quickRetries--
                schedule(10_000)
            } else {
                failures++
                // 1, 2, 4… minutos, hasta 10
                schedule(min(600.0, 60 * 2.0.pow(min(failures - 1, 4))).toLong() * 1000)
            }
        }
    }

    /** Muestra lo que está esperando, si hay quien lo vea */
    private fun flush(now: Long) {
        pending.values.removeAll { now - it.since > PENDING_LIMIT }
        if (!getSystemService(PowerManager::class.java).isInteractive || !Settings.canDrawOverlays(this)) return
        val due = pending.values.map { it.notice }
        pending.clear()
        due.forEach { main.post { overlay.show(it) } }
    }

    private fun report(problem: String?, rows: List<Pair<String, String>>?) {
        Status.problem = problem
        if (rows != null) Status.rows = rows
        main.post { Status.onChange?.invoke() }
    }

    private fun statusJson(): String {
        val last = store.lastSuccessAt
        return JSONObject().put("app", "casa-tv").put("version", BuildConfig.VERSION_NAME)
            .put("signedIn", store.isSignedIn).put("canDraw", Settings.canDrawOverlays(this))
            .put("secondsSinceUpdate", if (last == 0L) -1 else (System.currentTimeMillis() - last) / 1000)
            .put("screenOn", getSystemService(PowerManager::class.java).isInteractive)
            // Hace cuántos segundos salió cada aviso propio (sólo la clave: "washer", "fridge"…)
            .put("shown", JSONObject(NoticeOverlay.shownAt.filterKeys { !it.startsWith("mac:") }
                .mapValues { (System.currentTimeMillis() - it.value) / 1000 })).toString()
    }

    private fun startInForeground() {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel("watch", "Vigilando la casa", NotificationManager.IMPORTANCE_MIN))
        val notification = Notification.Builder(this, "watch")
            .setSmallIcon(R.drawable.ic_washer).setContentTitle("Casa TV").setContentText("Vigilando la lavadora y el refri")
            .setOngoing(true).build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(1, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(1, notification)
        }
    }

    /** Lo que muestra la pantalla de la app */
    object Status {
        @Volatile var problem: String? = null
        @Volatile var rows: List<Pair<String, String>> = emptyList()
        /** Se llama en el hilo principal */
        var onChange: (() -> Unit)? = null
    }

    companion object {
        const val ACTION_RELOAD = "reload"
        const val ACTION_TEST = "test"
        const val ACTION_SHOW = "show"
        const val ACTION_CLEAR = "clear"
        private const val EXTRA_NOTICE = "n"
        private const val PENDING_LIMIT = 6 * 60 * 60 * 1000L

        fun start(context: Context, action: String? = null, notice: String? = null): Boolean {
            return try {
                context.startForegroundService(Intent(context, WatcherService::class.java).setAction(action)
                    .putExtra(EXTRA_NOTICE, notice))
                true
            } catch (e: Exception) {
                Log.w(NoticeOverlay.TAG, "Android no dejó arrancar el servicio: ${e.javaClass.simpleName}")
                false
            }
        }
    }
}
