package com.luisrandom.casatv

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.provider.Settings
import org.json.JSONObject
import java.util.Base64

/** Un aviso armado en la Mac: `am broadcast -n com.luisrandom.casatv/.MacReceiver --es n <JSON en base64>` */
data class MacNotice(val notice: Notice, val corner: Int) {
    companion object {
        /** Se formó en la Mac, pero aquí se acota: nada de textos enormes ni avisos eternos */
        fun parse(encoded: String?): MacNotice? = try {
            val o = JSONObject(String(Base64.getDecoder().decode(encoded)))
            val title = o.getString("title").trim().take(80)
            require(title.isNotEmpty())
            MacNotice(
                Notice("mac:" + o.optString("key").ifBlank { title }.take(80), title, o.optString("message").trim().take(120),
                    NoticeIcon.entries.firstOrNull { it.name == o.optString("icon") } ?: NoticeIcon.HOUSE,
                    o.optString("color").toLongOrNull(16)?.let { (it or 0xFF000000).toInt() } ?: AlertEngine.BLUE,
                    o.optInt("seconds", 15).coerceIn(3, 60)),
                o.optInt("corner").takeIf { it in 0..4 } ?: 0,
            )
        } catch (_: Exception) {
            null
        }
    }
}

/** La Mac avisa que algo ya no aplica (ya pusiste la contraseña): {"key": "...", "clear": true} */
fun macClearKey(encoded: String?): String? = try {
    val o = JSONObject(String(Base64.getDecoder().decode(encoded)))
    if (o.optBoolean("clear")) o.getString("key").takeIf { it.isNotBlank() }?.let { "mac:" + it.take(80) } else null
} catch (_: Exception) {
    null
}

/** Contesta en `data` qué pasó, para que la Mac sepa si tiene que mostrarlo de otra forma */
class MacReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val encoded = intent.getStringExtra("n")
        resultData = when {
            macClearKey(encoded) != null ->
                if (WatcherService.start(context, WatcherService.ACTION_CLEAR, encoded)) "cleared" else "failed"
            MacNotice.parse(encoded) == null -> "invalid"
            !Settings.canDrawOverlays(context) -> "no-permission"
            !context.getSystemService(PowerManager::class.java).isInteractive -> "screen-off"
            WatcherService.start(context, WatcherService.ACTION_SHOW, encoded) -> "shown"
            else -> "failed"
        }
    }
}
