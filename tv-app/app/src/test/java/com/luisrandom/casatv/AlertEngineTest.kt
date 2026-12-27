package com.luisrandom.casatv

import com.luisrandom.casatv.AlertEngine.Companion.MINUTE
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class AlertEngineTest {
    private val t0 = 1_700_000_000_000L

    private fun washer(online: Boolean = true, vararg status: Pair<String, String>) =
        Washer(Appliance("025", "Lavadora", online, mapOf("machine_status" to "2", "Current_program_phase" to "3",
            "Selected_program_ID" to "7", "Selected_program_remaining_time_in_minutes" to "40", "Door_status" to "3",
            "error_code" to "0") + status))

    private fun fridge(online: Boolean = true, vararg status: Pair<String, String>) =
        Fridge(Appliance("026", "Refri", online, mapOf("refrigerator_real_temperature" to "4",
            "freeze_real_temperature" to "-18", "refr_room_open" to "0") + status))

    private fun titles(events: List<AlertEvent>) = events.filterIsInstance<AlertEvent.Show>().map { it.notice.title }
    private val done = arrayOf("machine_status" to "1", "Current_program_phase" to "10")

    @Test fun `avisa una vez al terminar y recuerda a los 15 min`() {
        val e = AlertEngine()
        assertTrue(e.update(washer(), null, t0).isEmpty())
        assertEquals(listOf("La ropa está lista"), titles(e.update(washer(true, *done), null, t0 + 40 * MINUTE)))
        assertTrue(e.update(washer(true, *done), null, t0 + 41 * MINUTE).isEmpty())
        assertEquals(listOf("La ropa sigue en la lavadora"), titles(e.update(washer(true, *done), null, t0 + 56 * MINUTE)))
        assertTrue(e.update(washer(true, *done), null, t0 + 57 * MINUTE).isEmpty())
    }

    @Test fun `al abrir la puerta se quita el aviso y no recuerda`() {
        val e = AlertEngine()
        e.update(washer(), null, t0)
        e.update(washer(true, *done), null, t0 + 40 * MINUTE)
        assertEquals(listOf(AlertEvent.Clear("washer")), e.update(washer(true, *done, "Door_status" to "1"), null, t0 + 42 * MINUTE))
        assertTrue(e.update(washer(true, *done), null, t0 + 70 * MINUTE).isEmpty())
    }

    @Test fun `si la cancelan a la mitad no avisa`() {
        val e = AlertEngine()
        e.update(washer(), null, t0)
        assertTrue(e.update(washer(true, "machine_status" to "1", "Current_program_phase" to "0"), null, t0 + 5 * MINUTE).isEmpty())
        assertFalse(e.wantsFastPolling)
    }

    @Test fun `un corte de Wi-Fi a media lavada no es el final`() {
        val e = AlertEngine()
        e.update(washer(), null, t0)
        assertTrue(e.update(washer(false), null, t0 + 10 * MINUTE).isEmpty())
        assertTrue(e.update(washer(true, "Selected_program_remaining_time_in_minutes" to "20"), null, t0 + 20 * MINUTE).isEmpty())
        assertEquals(1, titles(e.update(washer(true, *done), null, t0 + 40 * MINUTE)).size)
    }

    @Test fun `terminó y se apagó mientras la tele dormía`() {
        val saved = AlertEngine().also { it.update(washer(), null, t0) }.state.toJson()
        // La tele se prende 3 h después, incluso tras reiniciarse
        val e = AlertEngine(EngineState.fromJson(saved))
        val events = e.update(washer(false), null, t0 + 180 * MINUTE)
        assertEquals(listOf("La ropa está lista"), titles(events))
        assertEquals("Algodón", (events[0] as AlertEvent.Show).notice.message)
        assertTrue(e.update(washer(false), null, t0 + 181 * MINUTE).isEmpty())
        // Al día siguiente ya no viene al caso
        val late = AlertEngine(EngineState.fromJson(saved))
        assertTrue(late.update(washer(false), null, t0 + 24 * 60 * MINUTE).isEmpty())
        assertFalse(late.state.washerActive)
    }

    /** Lo que mandó la lavadora el 26 dic 2026: termina y quita el seguro de la puerta a la vez, a los 2 min se apaga y a los
     *  4 se desconecta. Se tomaba como "ya sacaron la ropa" y el aviso no salía nunca. */
    @Test fun `avisa aunque al terminar quite el seguro de la puerta`() {
        val e = AlertEngine()
        e.update(washer(true, "Current_program_phase" to "7", "Selected_program_remaining_time_in_minutes" to "1"), null, t0)
        val end = arrayOf("machine_status" to "2", "Current_program_phase" to "10", "Door_status" to "1",
            "Selected_program_remaining_time_in_minutes" to "0")
        assertEquals(listOf("La ropa está lista"), titles(e.update(washer(true, *end), null, t0 + MINUTE)))
        // Y no se quita ni se repite después
        assertTrue(e.update(washer(true, *end), null, t0 + 2 * MINUTE).isEmpty())
        assertTrue(e.update(washer(true, "machine_status" to "0", "Current_program_phase" to "0", "Door_status" to "1"), null, t0 + 4 * MINUTE).isEmpty())
        assertTrue(e.update(washer(false, "Door_status" to "1"), null, t0 + 7 * MINUTE).isEmpty())
        assertTrue(e.update(washer(false, "Door_status" to "1"), null, t0 + 30 * MINUTE).isEmpty())
    }

    @Test fun `una respuesta incompleta de la nube no cambia nada`() {
        val e = AlertEngine()
        e.update(washer(), fridge(true, "refr_room_open" to "1"), t0)
        val before = e.state
        val events = e.update(Washer(Appliance("025", "Lavadora", true, emptyMap())),
            Fridge(Appliance("026", "Refri", true, mapOf("sf_mode" to "0"))), t0 + MINUTE)
        assertTrue(events.isEmpty())
        assertEquals(before.copy(lastUpdateAt = t0 + MINUTE), e.state)
        assertEquals(1, titles(e.update(washer(true, *done), null, t0 + 40 * MINUTE)).size)
    }

    @Test fun `error una sola vez y se quita al resolverse`() {
        val e = AlertEngine()
        val dry = "error_code" to "1"
        val event = e.update(washer(true, dry), null, t0).single() as AlertEvent.Show
        assertEquals("A la lavadora no le llega agua", event.notice.title)
        assertEquals("Revisa que la llave del agua esté abierta", event.notice.message)
        assertTrue(e.update(washer(true, dry), null, t0 + MINUTE).isEmpty())
        assertEquals(listOf(AlertEvent.Clear("washer")), e.update(washer(), null, t0 + 2 * MINUTE))
        // Va y viene: no se repite antes de 10 min; un error distinto sí sale
        assertTrue(e.update(washer(true, dry), null, t0 + 3 * MINUTE).isEmpty())
        assertEquals(listOf("La lavadora no saca el agua"), titles(e.update(washer(true, "error_code" to "3"), null, t0 + 4 * MINUTE)))
        e.update(washer(), null, t0 + 5 * MINUTE)
        assertEquals(1, titles(e.update(washer(true, dry), null, t0 + 20 * MINUTE)).size)
    }

    @Test fun `falta suavizante sin perder el aviso de ropa lista`() {
        val e = AlertEngine()
        val low = "Softener_state" to "1"
        val event = e.update(washer(true, low, "Softener" to "1"), null, t0).single() as AlertEvent.Show
        assertEquals("supply" to "A la lavadora le falta suavizante", event.notice.key to event.notice.title)
        assertTrue(e.update(washer(true, low), null, t0 + MINUTE).isEmpty())
        assertEquals(listOf("La ropa está lista"), titles(e.update(washer(true, *done, low), null, t0 + 40 * MINUTE)))
        // Rellenado: se quita; en la lavada del día siguiente avisa otra vez si sigue faltando
        assertEquals(listOf(AlertEvent.Clear("supply")), e.update(washer(true, *done), null, t0 + 41 * MINUTE))
        assertEquals(1, titles(e.update(washer(true, low), null, t0 + 24 * 60 * MINUTE)).size)
        // Con la dosis automática apagada no importa
        assertTrue(AlertEngine().update(washer(true, low, "Softener" to "0"), null, t0).isEmpty())
    }

    @Test fun `en alarma sin código por falta de detergente avisa sólo eso`() {
        val events = AlertEngine().update(washer(true, "machine_status" to "4", "Detergent_state" to "1"), null, t0)
        assertEquals(listOf("A la lavadora le falta detergente"), titles(events))
    }

    @Test fun `ningún aviso manda a ver una pantalla que no existe`() {
        for (code in 0..200) {
            val p = WasherProblem.error(code)
            assertFalse((p.title + p.advice).contains("pantalla"))
            assertTrue(p.advice.isNotEmpty() && p.title.length <= 60 && p.advice.length <= 60)
        }
    }

    @Test fun `puerta del refri abierta un minuto, y se quita al cerrarla`() {
        val e = AlertEngine()
        assertTrue(e.update(null, fridge(true, "refr_room_open" to "1"), t0).isEmpty())
        assertTrue(e.wantsFastPolling)
        assertEquals(listOf("La puerta del refri está abierta"), titles(e.update(null, fridge(true, "refr_room_open" to "1"), t0 + MINUTE)))
        assertTrue(e.update(null, fridge(true, "refr_room_open" to "1"), t0 + 2 * MINUTE).isEmpty())
        assertEquals(listOf(AlertEvent.Clear("fridge")), e.update(null, fridge(), t0 + 3 * MINUTE))
    }

    @Test fun `si pita avisa de inmediato y dice que es el congelador`() {
        assertEquals(listOf("La puerta del congelador está abierta"),
            titles(AlertEngine().update(null, fridge(true, "open_freeze_door_alarm" to "1"), t0)))
    }

    @Test fun `dos aperturas separadas por horas no son una puerta olvidada`() {
        val e = AlertEngine()
        e.update(null, fridge(true, "refr_room_open" to "1"), t0)
        assertTrue(e.update(null, fridge(true, "refr_room_open" to "1"), t0 + 300 * MINUTE).isEmpty())
    }

    private fun temp(value: Int, vararg more: Pair<String, String>) =
        fridge(true, "refrigerator_real_temperature" to "$value", *more)

    @Test fun `el sube y baja normal del refri no avisa`() {
        val e = AlertEngine()
        // Lo que hizo el BCD-668 la noche del 22 de diciembre: 8° a 11° cada 2 h, 75 min seguidos en 10° o más
        for (m in 0 until 24 * 60) {
            val value = when (m % 120) { in 0..19 -> 8; in 20..34 -> 9; in 35..60 -> 10; in 61..100 -> 11; in 101..109 -> 10; else -> 9 }
            assertTrue("minuto $m", e.update(null, temp(value), t0 + m * MINUTE).isEmpty())
        }
    }

    @Test fun `refri tibio que no baja en 2 horas avisa una vez cada 12 h`() {
        val e = AlertEngine()
        var shown = 0
        for (m in 0..300) {
            val events = e.update(null, temp(11, "save_mode" to "1"), t0 + m * MINUTE)
            events.filterIsInstance<AlertEvent.Show>().forEach {
                shown++
                assertEquals(120, m)
                assertEquals("El refri está a 11°", it.notice.title)
                assertEquals("La puerta está cerrada; prueba quitar el modo Eco", it.notice.message)
            }
        }
        assertEquals(1, shown)
        assertEquals(listOf(AlertEvent.Clear("fridge")), e.update(null, fridge(), t0 + 301 * MINUTE))
        for (m in 302..500) assertTrue(e.update(null, temp(11), t0 + m * MINUTE).isEmpty())
    }

    @Test fun `refri caliente de verdad avisa a los 15 minutos`() {
        val e = AlertEngine()
        for (m in 0..14) assertTrue(e.update(null, temp(14), t0 + m * MINUTE).isEmpty())
        assertEquals(listOf("El refri está a 14°"), titles(e.update(null, temp(14), t0 + 15 * MINUTE)))
    }

    @Test fun `el estado sobrevive guardarse`() {
        val s = EngineState(1, true, 2, "Algodón", true, 3, true, 4, true, 5, 6, true, "error-1", 7, "supply-both", 8, true, 9, 10)
        assertEquals(s, EngineState.fromJson(s.toJson()))
        assertEquals(EngineState(), EngineState.fromJson(EngineState().toJson()))
        assertEquals(EngineState(), EngineState.fromJson("roto"))
    }
}

class MacNoticeTest {
    private fun parse(json: String) = MacNotice.parse(java.util.Base64.getEncoder().encodeToString(json.toByteArray()))

    @Test fun `lee el aviso de la Mac`() {
        val n = parse("""{"title":"La ropa está lista","message":"Algodón · 40°","icon":"WASHER","color":"30D158","seconds":30,"corner":2}""")!!
        assertEquals(Notice("mac:La ropa está lista", "La ropa está lista", "Algodón · 40°", NoticeIcon.WASHER, AlertEngine.GREEN, 30), n.notice)
        assertEquals(2, n.corner)
    }

    @Test fun `dos avisos distintos de la Mac no comparten clave`() {
        val asks = parse("""{"title":"Claude necesita tu permiso","key":"claude"}""")!!.notice
        val done = parse("""{"title":"Claude terminó","key":"claude"}""")!!.notice
        val password = parse("""{"title":"Tu Mac pide tu contraseña"}""")!!.notice
        assertEquals(asks.key, done.key) // terminar reemplaza al permiso que ya no aplica
        assertTrue(password.key != done.key)
    }

    @Test fun `acota lo raro y descarta lo roto`() {
        val n = parse("""{"title":"${"x".repeat(500)}","icon":"NADA","color":"zz","seconds":99999,"corner":9}""")!!
        assertEquals(80, n.notice.title.length)
        assertEquals(60, n.notice.seconds)
        assertEquals(NoticeIcon.HOUSE to 0, n.notice.icon to n.corner)
        assertNull(parse("""{"title":"  "}"""))
        assertNull(MacNotice.parse("esto no es base64"))
        assertNull(MacNotice.parse(null))
    }
}

class ConnectLifeClientTest {
    /** Idéntico a lo que firma la librería de Python y la app de la Mac (HomeApplianceTests.swift) */
    @Test fun `la cadena que se firma es la misma que en la Mac`() {
        val params = ConnectLifeClient.gatewayParameters("tok", "1700000000000", "00112233445566778899aabbccddeeff")
        assertEquals("accessToken=tok&appId=47110565134383&appSecret=yOzhz6junYno-nmULM3Wr7PU_dpSZN22ZdluvVWZ4uW5ZwwG8fIGCHTbrhcnU-iv&languageId=12&randStr=00112233445566778899aabbccddeeff&timeStamp=1700000000000&timezone=1.0&version=5.0D9519A4B756946F081B7BB5B5E8D1197",
            ConnectLifeClient.signingString(params - "sign"))
        assertEquals(256, java.util.Base64.getDecoder().decode(params["sign"]).size)
    }

    @Test fun `escapa todo lo que no es seguro`() {
        assertEquals("sign=a%2Bb%2Fc%3D", ConnectLifeClient.formEncode(mapOf("sign" to "a+b/c=")))
        assertEquals("p=%C3%B1%20%26", ConnectLifeClient.formEncode(mapOf("p" to "ñ &")))
    }

    @Test fun `lee los aparatos`() {
        val a = ConnectLifeClient.parseAppliance(JSONObject(
            """{"deviceId":"a","deviceTypeCode":"025","deviceNickName":null,"offlineState":1,"statusList":{"machine_status":"2","Current_program_phase":3}}"""))!!
        assertTrue(a.isWasher && a.isOnline)
        assertEquals("Lavadora", Washer(a).name)
        assertTrue(Washer(a).isCycleActive)
        assertNull(ConnectLifeClient.parseAppliance(JSONObject("{}")))
    }
}
