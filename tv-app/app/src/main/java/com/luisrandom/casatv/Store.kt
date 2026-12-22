package com.luisrandom.casatv

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Lo que se guarda en la tele. La contraseña va cifrada con una llave del Android Keystore, que no sale del aparato. */
class Store(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("casa", Context.MODE_PRIVATE)

    val email: String? get() = prefs.getString("email", null)
    val isSignedIn get() = email != null && prefs.contains("password")

    fun password(): String? = try {
        prefs.getString("password", null)?.let(::decrypt)
    } catch (_: Exception) {
        null
    }

    fun signIn(email: String, password: String) {
        val encrypted = encrypt(password)
        val corner = corner
        prefs.edit().clear().putString("email", email).putString("password", encrypted)
            .putInt("corner", corner).apply { testServer?.let { putString("testServer", it) } }.apply()
    }

    fun signOut() = prefs.edit().clear().apply()

    var engineState: EngineState
        get() = EngineState.fromJson(prefs.getString("engine", null))
        set(value) = prefs.edit().putString("engine", value.toJson()).apply()

    /** Esquina donde salen los avisos: la elegida en Dynamic Notch (los valores de TVNotifier.Corner) */
    var corner: Int
        get() = prefs.getInt("corner", 0)
        set(value) = prefs.edit().putInt("corner", value).apply()

    /** Última vez que ConnectLife contestó bien */
    var lastSuccessAt: Long
        get() = prefs.getLong("lastSuccessAt", 0)
        set(value) = prefs.edit().putLong("lastSuccessAt", value).apply()

    /** Sólo en compilaciones de desarrollo: servidor de prueba de la librería connectlife */
    var testServer: String?
        get() = if (BuildConfig.DEBUG) prefs.getString("testServer", null) else null
        set(value) { if (BuildConfig.DEBUG) prefs.edit().putString("testServer", value).apply() }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        }.generateKey()
    }

    private fun encrypt(text: String): String {
        val cipher = Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.ENCRYPT_MODE, key()) }
        return Base64.encodeToString(cipher.iv + cipher.doFinal(text.toByteArray()), Base64.NO_WRAP)
    }

    private fun decrypt(text: String): String {
        val data = Base64.decode(text, Base64.NO_WRAP)
        val cipher = Cipher.getInstance(TRANSFORMATION)
            .apply { init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, data, 0, IV_SIZE)) }
        return String(cipher.doFinal(data, IV_SIZE, data.size - IV_SIZE))
    }

    private companion object {
        const val ALIAS = "casa-tv"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val IV_SIZE = 12
    }
}
