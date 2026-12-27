package com.luisrandom.casatv

// Lo que reporta ConnectLife traducido a algo que se puede mostrar. Es la versión corta de
// Sources/DynamicNotch/Services/Home/HomeAppliances.swift: si cambia un código allá, cambia aquí también.

data class Appliance(
    val typeCode: String,
    val nickname: String,
    val isOnline: Boolean,
    val status: Map<String, String>,
) {
    val isWasher get() = typeCode in setOf("003", "004", "025", "027")
    val isFridge get() = typeCode == "026"

    fun int(key: String): Int? = status[key]?.let { it.toIntOrNull() ?: it.toDoubleOrNull()?.toInt() }
}

class Washer(appliance: Appliance) {
    /** La nube a veces manda el aparato sin su estado, o con sólo una parte: eso no dice nada, ni que terminó */
    val hasData = !appliance.isOnline || appliance.status.containsKey("machine_status")
    val name = appliance.nickname.ifBlank { "Lavadora" }
    val isOnline = appliance.isOnline
    /** 0 apagada, 1 lista, 2 trabajando, 3 en pausa, 4 alarma */
    private val machine = appliance.int("machine_status") ?: -1
    private val phase = appliance.int("Current_program_phase") ?: 0
    val remainingMinutes = appliance.int("Selected_program_remaining_time_in_minutes") ?: 0
    private val errorCode = appliance.int("error_code") ?: 0
    /** *_state: 0 normal, 1 casi vacío (no detiene la lavada). Detergent / Softener en 0: esa dosis está apagada */
    val supply = WasherProblem.supply(
        detergent = appliance.int("Detergent_state") == 1 && appliance.int("Detergent") != 0,
        softener = appliance.int("Softener_state") == 1 && appliance.int("Softener") != 0,
    )
    /** Door_status: 3 con seguro (lavando), 1 sin seguro. OJO: al terminar quita el seguro en ese mismo instante, así que 1
     *  no quiere decir que ya la abrieron */
    val isDoorOpen = appliance.int("Door_status") == 1
    val program = appliance.int("Selected_program_ID")?.let { PROGRAMS[it] }

    val hasError get() = errorCode != 0 || machine == 4
    /** En alarma sin código y con un depósito vacío, lo que pasa es el depósito */
    val problem get() = if (!hasError) null else supply.takeIf { errorCode == 0 } ?: WasherProblem.error(errorCode)
    val isFinished get() = phase == 10
    /** Se apaga sola unos minutos después de terminar */
    val isOff get() = machine == 0
    val isCycleActive get() = isOnline && (machine == 2 || machine == 3) && !isFinished

    val title: String
        get() = when {
            !isOnline -> "Sin conexión"
            hasError -> problem!!.short
            supply != null -> "${stateTitle} · ${supply.short.lowercase()}"
            else -> stateTitle
        }

    private val stateTitle: String
        get() = when {
            isFinished -> "Terminó"
            machine == 3 -> "En pausa"
            machine == 0 -> "Apagada"
            machine == 1 -> "Lista"
            else -> PHASES[phase] ?: "Lavando"
        }

    companion object {
        private val PHASES = mapOf(1 to "Pesando", 2 to "Prelavado", 3 to "Lavando", 4 to "Enjuagando",
            7 to "Centrifugando", 8 to "Secando", 11 to "Inicio diferido")
        private val PROGRAMS = mapOf(1 to "Algodón + secado", 2 to "Sintéticos + secado", 4 to "Refrescar",
            5 to "Antialérgico", 6 to "Limpieza de tina", 7 to "Algodón", 8 to "Sintéticos", 10 to "Lana",
            11 to "Rápido 15'", 12 to "Mixto", 14 to "Centrifugado", 16 to "Bebé", 18 to "Ropa deportiva",
            20 to "Enjuague y centrifugado", 21 to "Delicados", 22 to "Lavar y secar 60'", 41 to "Power 49'",
            44 to "Ropa de cama", 45 to "Jeans", 55 to "A mano")
    }
}

class Fridge(appliance: Appliance) {
    val hasData = !appliance.isOnline || DOOR_KEYS.any(appliance.status::containsKey)
    val name = appliance.nickname.ifBlank { "Refri" }
    val isOnline = appliance.isOnline
    /** −40 es "no hay sensor" */
    val fridgeActual = appliance.int("refrigerator_real_temperature")?.takeIf { it > -40 }
    val freezerActual = appliance.int("freeze_real_temperature")?.takeIf { it > -40 }
    val isFridgeDoorAlarm = listOf("open_the_door_alarm", "open_refrigerator_door_alarm", "open_variation_door_alarm")
        .any { appliance.int(it) == 1 }
    val isFreezerDoorAlarm = appliance.int("open_freeze_door_alarm") == 1
    val isFridgeDoorOpen = listOf("refr_room_open", "vari_room_open", "var_room_open_2").any { appliance.int(it) == 1 }
    val isFreezerDoorOpen = listOf("free_room_open", "free_room_open_2").any { appliance.int(it) == 1 }

    private val eco = appliance.int("save_mode") == 1
    /** El refri dice si sus puertas están cerradas: no se manda a revisarlas en balde */
    val warmAdvice get() = if (eco) "La puerta está cerrada; prueba quitar el modo Eco"
        else "La puerta está cerrada; prueba bajar la temperatura"

    val isDoorAlarm get() = isFridgeDoorAlarm || isFreezerDoorAlarm
    val isDoorOpen get() = isFridgeDoorOpen || isFreezerDoorOpen || isDoorAlarm

    val title: String
        get() = when {
            !isOnline -> "Sin conexión"
            isDoorOpen -> "Puerta abierta"
            else -> listOfNotNull(fridgeActual?.let { "Refri $it°" }, freezerActual?.let { "congelador $it°" })
                .joinToString(" · ").ifEmpty { "Funcionando" }
        }

    private companion object {
        val DOOR_KEYS = listOf("refr_room_open", "open_the_door_alarm", "open_refrigerator_door_alarm")
    }
}
