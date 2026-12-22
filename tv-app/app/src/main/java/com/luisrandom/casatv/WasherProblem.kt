package com.luisrandom.casatv

/**
 * Qué le pasa a la lavadora y qué hacer. No tiene pantalla: el aviso tiene que decirlo todo. Los códigos salen del
 * catálogo de ConnectLife; la misma tabla está en WasherProblem (HomeAppliances.swift).
 */
data class WasherProblem(val key: String, val short: String, val title: String, val advice: String) {
    companion object {
        fun error(code: Int): WasherProblem {
            fun make(short: String, title: String, advice: String) = WasherProblem("error-$code", short, title, advice)
            val service = "Apágala y préndela; si sigue, llama a servicio"
            val label = "F%02d".format(code)
            return when (code) {
                0 -> make("Necesita atención", "La lavadora necesita atención", "Mira qué es en la app ConnectLife")
                1 -> make("Sin agua", "A la lavadora no le llega agua", "Revisa que la llave del agua esté abierta")
                3 -> make("No desagua", "La lavadora no saca el agua", "Limpia el filtro y revisa la manguera")
                13 -> make("Puerta mal cerrada", "La puerta de la lavadora no cerró bien", "Ábrela y ciérrala otra vez")
                14 -> make("Puerta trabada", "La puerta de la lavadora no se destraba", "Espera unos minutos y vuelve a intentarlo")
                24 -> make("Demasiada agua", "La lavadora tiene demasiada agua", "Cierra la llave; si sigue, llama a servicio")
                29 -> make("Filtro de pelusa", "Revisa el filtro de pelusa de la lavadora", "Sácalo, límpialo y ponlo otra vez")
                99 -> make("Cajón abierto", "El cajón del detergente está abierto", "Ciérralo bien para que siga lavando")
                100 -> make("Ropa mal repartida", "La ropa quedó de un solo lado", "Acomódala para que pueda centrifugar")
                9 -> make("Falla de voltaje", "La lavadora detectó una falla de voltaje ($label)", service)
                in 15..18 -> make("Falla al secar", "La lavadora tuvo una falla al secar ($label)", service)
                in 4..12, in 21..23 -> make("Falla $label", "La lavadora tiene una falla ($label)", service)
                in 180..185 -> make("Falla del ventilador", "Falla del ventilador de la lavadora ($code)", service)
                else -> make("Código $code", "La lavadora marca el código $code", "Mira qué es en la app ConnectLife")
            }
        }

        fun supply(detergent: Boolean, softener: Boolean): WasherProblem? = when {
            detergent && softener -> WasherProblem("supply-both", "Falta detergente y suavizante",
                "A la lavadora le falta detergente y suavizante", "Rellena sus depósitos")
            detergent -> WasherProblem("supply-detergent", "Falta detergente",
                "A la lavadora le falta detergente", "Rellena su depósito")
            softener -> WasherProblem("supply-softener", "Falta suavizante",
                "A la lavadora le falta suavizante", "Rellena su depósito")
            else -> null
        }
    }
}
