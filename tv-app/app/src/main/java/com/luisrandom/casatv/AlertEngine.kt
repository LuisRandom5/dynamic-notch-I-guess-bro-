package com.luisrandom.casatv

import org.json.JSONObject

enum class NoticeIcon { WASHER, FRIDGE, WARNING, THERMOMETER, DROP, HOUSE, CLAUDE, LOCK, TIMER }

data class Notice(
    /** "washer", "supply", "fridge", "mac:…" (lo mandó la Mac) o "test": un aviso nuevo del mismo aparato reemplaza al anterior */
    val key: String,
    val title: String,
    val message: String,
    val icon: NoticeIcon,
    val color: Int,
    val seconds: Int = 15,
)

sealed interface AlertEvent {
    data class Show(val notice: Notice) : AlertEvent
    /** Ya no aplica (cerraron la puerta, sacaron la ropa): se quita, o no sale si estaba esperando */
    data class Clear(val key: String) : AlertEvent
}

/** Lo que hay que recordar entre consultas. Se guarda en disco: la tele se apaga y la ropa termina igual. */
data class EngineState(
    val lastUpdateAt: Long = 0,
    val washerActive: Boolean = false,
    val washerEndsAt: Long = 0,
    val washerProgram: String? = null,
    val washerHadError: Boolean = false,
    val finishedAt: Long = 0,
    val reminded: Boolean = false,
    val doorOpenSince: Long = 0,
    val doorAlerted: Boolean = false,
    val fridgeWarmSince: Long = 0,
    val freezerWarmSince: Long = 0,
    val warmAlerted: Boolean = false,
    val problemKey: String? = null,
    val problemAt: Long = 0,
    val supplyKey: String? = null,
    val supplyAt: Long = 0,
    val supplyShowing: Boolean = false,
    val fridgeHotSince: Long = 0,
    val warmAlertAt: Long = 0,
    /** Terminó ya con la puerta sin seguro: verla "abierta" después no dice nada */
    val doorFreeAtFinish: Boolean = false,
) {
    fun toJson(): String = JSONObject()
        .put("lastUpdateAt", lastUpdateAt).put("washerActive", washerActive).put("washerEndsAt", washerEndsAt)
        .put("washerProgram", washerProgram ?: JSONObject.NULL).put("washerHadError", washerHadError)
        .put("finishedAt", finishedAt).put("reminded", reminded).put("doorFreeAtFinish", doorFreeAtFinish).put("doorOpenSince", doorOpenSince)
        .put("doorAlerted", doorAlerted).put("fridgeWarmSince", fridgeWarmSince)
        .put("freezerWarmSince", freezerWarmSince).put("warmAlerted", warmAlerted)
        .put("problemKey", problemKey ?: JSONObject.NULL).put("problemAt", problemAt)
        .put("supplyKey", supplyKey ?: JSONObject.NULL).put("supplyAt", supplyAt).put("supplyShowing", supplyShowing)
        .put("fridgeHotSince", fridgeHotSince).put("warmAlertAt", warmAlertAt).toString()

    companion object {
        fun fromJson(text: String?): EngineState = try {
            val o = JSONObject(text ?: "{}")
            EngineState(
                o.optLong("lastUpdateAt"), o.optBoolean("washerActive"), o.optLong("washerEndsAt"),
                if (o.isNull("washerProgram")) null else o.optString("washerProgram"), o.optBoolean("washerHadError"),
                o.optLong("finishedAt"), o.optBoolean("reminded"), o.optLong("doorOpenSince"),
                o.optBoolean("doorAlerted"), o.optLong("fridgeWarmSince"), o.optLong("freezerWarmSince"),
                o.optBoolean("warmAlerted"),
                if (o.isNull("problemKey")) null else o.optString("problemKey"), o.optLong("problemAt"),
                if (o.isNull("supplyKey")) null else o.optString("supplyKey"), o.optLong("supplyAt"),
                o.optBoolean("supplyShowing"), o.optLong("fridgeHotSince"), o.optLong("warmAlertAt"), o.optBoolean("doorFreeAtFinish"),
            )
        } catch (_: Exception) {
            EngineState()
        }
    }
}

/**
 * Decide qué avisar. Mismas reglas que HomeActivityProvider.swift, más lo que la Mac no necesita: la tele puede pasar
 * horas dormida sin preguntar, y la lavadora apaga su Wi-Fi sola al terminar. Lógica pura (se prueba sin tele).
 */
class AlertEngine(var state: EngineState = EngineState()) {
    /** Hay algo que vigilar de cerca */
    val wantsFastPolling get() = state.washerActive || state.finishedAt > 0 || state.doorOpenSince > 0

    fun update(washer: Washer?, fridge: Fridge?, now: Long): List<AlertEvent> {
        val events = mutableListOf<AlertEvent>()
        // Tras un hueco largo no se sabe si la puerta siguió abierta todo ese tiempo: se empieza a contar de nuevo
        if (now - state.lastUpdateAt > MAX_GAP) {
            state = state.copy(doorOpenSince = 0, fridgeWarmSince = 0, fridgeHotSince = 0, freezerWarmSince = 0)
        }
        washer?.takeIf { it.hasData }?.let { updateWasher(it, now, events) }
        fridge?.takeIf { it.hasData }?.let { updateFridge(it, now, events) }
        state = state.copy(lastUpdateAt = now)
        return events
    }

    private fun updateWasher(washer: Washer, now: Long, events: MutableList<AlertEvent>) {
        if (washer.isOnline) updateSupply(washer, now, events)
        val problem = washer.problem
        if (washer.isOnline && problem != null) {
            // Si lo que falta es detergente o suavizante, ya lo avisó updateSupply
            if (problem == washer.supply || (state.washerHadError && state.problemKey == problem.key)) return
            // Uno que va y viene no se repite a cada rato
            val repeated = state.problemKey == problem.key && now - state.problemAt < PROBLEM_REPEAT
            state = state.copy(washerHadError = true, problemKey = problem.key,
                problemAt = if (repeated) state.problemAt else now)
            if (!repeated) {
                events += AlertEvent.Show(Notice(WASHER, problem.title, problem.advice, NoticeIcon.WARNING, RED, 30))
            }
            return
        }
        if (washer.isOnline && state.washerHadError) {
            state = state.copy(washerHadError = false)
            events += AlertEvent.Clear(WASHER)
        }

        if (washer.isCycleActive) {
            if (state.finishedAt > 0) events += AlertEvent.Clear(WASHER)
            state = state.copy(washerActive = true, washerEndsAt = now + washer.remainingMinutes * MINUTE,
                washerProgram = washer.program, finishedAt = 0, reminded = false)
            return
        }

        if (state.washerActive) {
            val finished = if (washer.isOnline) {
                // Si lo cancelaron a la mitad le faltaba mucho: no se avisa
                washer.isFinished || now >= state.washerEndsAt - 5 * MINUTE
            } else {
                // Sin conexión antes de tiempo es la Wi-Fi: se espera. Después de su hora, terminó y se apagó sola.
                if (now < state.washerEndsAt) return
                now - state.washerEndsAt < FINISHED_WHILE_AWAY_LIMIT
            }
            state = state.copy(washerActive = false, reminded = false,
                finishedAt = if (finished && washer.isOnline) now else 0, doorFreeAtFinish = washer.isDoorOpen)
            if (finished) {
                events += AlertEvent.Show(Notice(WASHER, "La ropa está lista", state.washerProgram ?: washer.name,
                    NoticeIcon.WASHER, GREEN, 30))
            }
            return
        }

        if (state.finishedAt == 0L) return
        val waited = now - state.finishedAt
        when {
            // Se cerró al terminar y ahora está abierta: ésa sí la abrió alguien
            washer.isOnline && washer.isDoorOpen && !state.doorFreeAtFinish -> {
                state = state.copy(finishedAt = 0)
                events += AlertEvent.Clear(WASHER)
            }
            // Apagada: ya no se sabe nada de la puerta. El aviso que esté esperando a que prendan la tele se queda
            !washer.isOnline || washer.isOff || waited > UNLOAD_GIVE_UP -> state = state.copy(finishedAt = 0)
            waited >= UNLOAD_REMINDER && !state.reminded && !washer.isDoorOpen -> {
                state = state.copy(reminded = true)
                events += AlertEvent.Show(Notice(WASHER, "La ropa sigue en la lavadora",
                    "Sácala para que no se arrugue", NoticeIcon.WASHER, GREEN))
            }
        }
    }

    /** Va con su propia clave: la lavada sigue y su aviso de "ropa lista" no debe reemplazarlo */
    private fun updateSupply(washer: Washer, now: Long, events: MutableList<AlertEvent>) {
        val supply = washer.supply
        if (supply == null) {
            if (state.supplyShowing) events += AlertEvent.Clear(SUPPLY)
            state = state.copy(supplyShowing = false)
            return
        }
        if (state.supplyKey == supply.key && now - state.supplyAt < SUPPLY_REPEAT) return
        state = state.copy(supplyKey = supply.key, supplyAt = now, supplyShowing = true)
        events += AlertEvent.Show(Notice(SUPPLY, supply.title, supply.advice, NoticeIcon.DROP, ORANGE))
    }

    private fun updateFridge(fridge: Fridge, now: Long, events: MutableList<AlertEvent>) {
        if (!fridge.isOnline) {
            if (state.doorAlerted || state.warmAlerted) events += AlertEvent.Clear(FRIDGE)
            state = state.copy(doorOpenSince = 0, doorAlerted = false, fridgeWarmSince = 0,
                fridgeHotSince = 0, freezerWarmSince = 0,
                warmAlerted = false)
            return
        }
        fun since(previous: Long, isTrue: Boolean) = if (!isTrue) 0L else if (previous > 0) previous else now
        state = state.copy(
            doorOpenSince = since(state.doorOpenSince, fridge.isDoorOpen),
            fridgeWarmSince = since(state.fridgeWarmSince, (fridge.fridgeActual ?: -99) >= FRIDGE_WARM),
            fridgeHotSince = since(state.fridgeHotSince, (fridge.fridgeActual ?: -99) >= FRIDGE_HOT),
            freezerWarmSince = since(state.freezerWarmSince, (fridge.freezerActual ?: -99) >= FREEZER_WARM),
        )
        fun lasted(since: Long, delay: Long) = since > 0 && now - since >= delay
        // Pitando, o abierta desde hace un minuto
        val doorLeftOpen = fridge.isDoorAlarm || lasted(state.doorOpenSince, DOOR_OPEN_DELAY)
        val fridgeWarm = lasted(state.fridgeWarmSince, FRIDGE_WARM_DELAY) || lasted(state.fridgeHotSince, WARM_DELAY)
        val freezerWarm = lasted(state.freezerWarmSince, WARM_DELAY)

        if (doorLeftOpen) {
            if (state.doorAlerted) return
            state = state.copy(doorAlerted = true)
            val freezerOnly = (fridge.isFreezerDoorAlarm || fridge.isFreezerDoorOpen) &&
                !(fridge.isFridgeDoorAlarm || fridge.isFridgeDoorOpen)
            events += AlertEvent.Show(Notice(FRIDGE,
                if (freezerOnly) "La puerta del congelador está abierta" else "La puerta del refri está abierta",
                "Ciérrala para que no se pierda el frío", NoticeIcon.FRIDGE, ORANGE))
            return
        }
        if (state.doorAlerted) {
            state = state.copy(doorAlerted = false)
            events += AlertEvent.Clear(FRIDGE)
        }
        if (fridgeWarm || freezerWarm) {
            // Tampoco si ya se avisó hace poco: no se repite en cada subida
            if (state.warmAlerted || (state.warmAlertAt > 0 && now - state.warmAlertAt < WARM_REPEAT)) return
            state = state.copy(warmAlerted = true, warmAlertAt = now)
            events += AlertEvent.Show(Notice(FRIDGE,
                if (fridgeWarm) "El refri está a ${fridge.fridgeActual}°" else "El congelador está a ${fridge.freezerActual}°",
                fridge.warmAdvice, NoticeIcon.THERMOMETER, RED))
        } else if (state.warmAlerted && state.fridgeWarmSince == 0L && state.freezerWarmSince == 0L) {
            state = state.copy(warmAlerted = false)
            events += AlertEvent.Clear(FRIDGE)
        }
    }

    companion object {
        const val WASHER = "washer"
        const val FRIDGE = "fridge"
        const val SUPPLY = "supply"
        const val MINUTE = 60_000L
        const val MAX_GAP = 5 * MINUTE
        const val PROBLEM_REPEAT = 10 * MINUTE
        const val SUPPLY_REPEAT = 12 * 60 * MINUTE
        const val UNLOAD_REMINDER = 15 * MINUTE
        const val UNLOAD_GIVE_UP = 120 * MINUTE
        const val FINISHED_WHILE_AWAY_LIMIT = 6 * 60 * MINUTE
        const val WARM_DELAY = 15 * MINUTE
        const val DOOR_OPEN_DELAY = MINUTE - 5_000L
        const val FRIDGE_WARM = 10
        /** En uso normal sube y baja solo (8° a 11° cada 2 h, hasta 75 min en 10° o más): sólo cuenta si no baja en 2 h */
        const val FRIDGE_WARM_DELAY = 120 * MINUTE
        /** Desde aquí bastan 15 min */
        const val FRIDGE_HOT = 13
        const val WARM_REPEAT = 12 * 60 * MINUTE
        const val FREEZER_WARM = -8
        const val GREEN = 0xFF30D158.toInt()
        const val ORANGE = 0xFFFF9F0A.toInt()
        const val RED = 0xFFFF453A.toInt()
        const val BLUE = 0xFF0A84FF.toInt()
    }
}
