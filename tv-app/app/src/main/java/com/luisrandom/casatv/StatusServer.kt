package com.luisrandom.casatv

import android.util.Log
import java.net.InetSocketAddress
import java.net.ServerSocket
import kotlin.concurrent.thread

/**
 * Le dice a Dynamic Notch (la Mac) si esta app está avisando, para que no salgan dos veces: GET /status en el puerto
 * 7981. Sólo contesta eso: ni datos de los aparatos ni de la cuenta, y no acepta órdenes.
 */
class StatusServer(private val status: () -> String) {
    private var socket: ServerSocket? = null

    fun start() {
        thread(name = "casa-status", isDaemon = true) {
            try {
                val server = ServerSocket().apply {
                    reuseAddress = true
                    bind(InetSocketAddress(PORT))
                }
                socket = server
                while (!server.isClosed) {
                    val client = server.accept()
                    try {
                        client.use {
                            it.soTimeout = 2000
                            val buffer = ByteArray(1024)
                            val count = it.getInputStream().read(buffer)
                            val isStatus = count > 0 && String(buffer, 0, count).startsWith("GET /status ")
                            val body = if (isStatus) status() else ""
                            it.getOutputStream().write(("HTTP/1.1 ${if (isStatus) "200 OK" else "404 Not Found"}\r\n" +
                                "Content-Type: application/json\r\nContent-Length: ${body.toByteArray().size}\r\n" +
                                "Connection: close\r\n\r\n$body").toByteArray())
                        }
                    } catch (_: Exception) {
                        // Un cliente que se fue: el servidor sigue
                    }
                }
            } catch (e: Exception) {
                if (socket?.isClosed != true) Log.w(NoticeOverlay.TAG, "Sin servidor de estado: ${e.message}")
            }
        }
    }

    fun stop() {
        runCatching { socket?.close() }
    }

    private companion object { const val PORT = 7981 }
}
