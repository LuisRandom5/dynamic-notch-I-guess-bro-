package com.luisrandom.casatv

import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.spec.X509EncodedKeySpec
import java.util.Base64
import javax.crypto.Cipher

class InvalidCredentials : Exception("El correo o la contraseña no son correctos.")
class TermsNotAccepted : Exception("Abre la app ConnectLife, acepta los términos nuevos y vuelve a intentarlo.")

/**
 * Cliente de la nube de ConnectLife, sólo para leer (no manda comandos). Mismo flujo que ConnectLifeClient.swift:
 * Gigya (correo y contraseña) → JWT → código OAuth → token; cada petición al gateway va firmada. No es una API
 * pública: si Hisense la cambia hay que ajustar los dos. Se usa desde un solo hilo.
 */
class ConnectLifeClient(private val email: String, private val password: String, testServer: String? = null) {
    private val loginUrl = (testServer ?: "https://accounts.eu1.gigya.com") + "/accounts.login"
    private val jwtUrl = (testServer ?: "https://accounts.eu1.gigya.com") + "/accounts.getJWT"
    private val authorizeUrl = (testServer ?: "https://oauth.hijuconn.com") + "/oauth/authorize"
    private val tokenUrl = (testServer ?: "https://oauth.hijuconn.com") + "/oauth/token"
    private val redirectUri = (testServer ?: "https://api.connectlife.io") + "/swagger/oauth2-redirect.html"
    private val devicesUrl = (testServer ?: "https://clife-eu-gateway.hijuconn.com") + "/clife-svc/pu/get_device_status_list"

    private var accessToken: String? = null
    private var refreshToken: String? = null
    private var expiresAt = 0L

    fun appliances(): List<Appliance> {
        ensureToken()
        val list = gateway(devicesUrl, retry = true).getJSONArray("deviceList")
        return (0 until list.length()).mapNotNull { parseAppliance(list.getJSONObject(it)) }
    }

    private fun ensureToken() {
        if (accessToken != null && System.currentTimeMillis() < expiresAt) return
        refreshToken?.let { refresh ->
            try {
                storeToken(postForm(tokenUrl, mapOf("client_id" to CLIENT_ID, "client_secret" to CLIENT_SECRET,
                    "redirect_uri" to redirectUri, "grant_type" to "refresh_token", "refresh_token" to refresh)))
                return
            } catch (_: Exception) {
                refreshToken = null // se entra de nuevo
            }
        }
        login()
    }

    private fun login() {
        val login = postForm(loginUrl, mapOf("loginID" to email, "password" to password, "APIKey" to GIGYA_KEY))
        val error = login.optInt("errorCode")
        if (error != 0 || login.has("errorMessage")) {
            when {
                error == 206001 -> throw TermsNotAccepted()
                // 403042 usuario o contraseña, 403xxx cuenta bloqueada o desactivada, 400xxx datos inválidos
                error / 1000 == 403 && error != 403048 || error / 1000 == 400 -> throw InvalidCredentials()
                else -> throw Exception("ConnectLife no dejó entrar ($error)")
            }
        }
        val loginToken = login.getJSONObject("sessionInfo").getString("cookieValue")
        val idToken = postForm(jwtUrl, mapOf("APIKey" to GIGYA_KEY, "login_token" to loginToken)).getString("id_token")
        val authorize = JSONObject(mapOf("client_id" to CLIENT_ID, "redirect_uri" to redirectUri, "idToken" to idToken,
            "response_type" to "code", "thirdType" to "CDC", "thirdClientId" to login.getString("UID")))
        val code = request(authorizeUrl, "application/json", authorize.toString()).getString("code")
        storeToken(postForm(tokenUrl, mapOf("client_id" to CLIENT_ID, "client_secret" to CLIENT_SECRET,
            "redirect_uri" to redirectUri, "grant_type" to "authorization_code", "code" to code)))
    }

    private fun storeToken(body: JSONObject) {
        accessToken = body.getString("access_token")
        body.optString("refresh_token").takeIf { it.isNotEmpty() }?.let { refreshToken = it }
        // Se renueva 90 s antes de que venza
        expiresAt = System.currentTimeMillis() + ((body.optDouble("expires_in", 3600.0) - 90) * 1000).toLong()
    }

    private fun gateway(url: String, retry: Boolean): JSONObject {
        val nonce = ByteArray(16).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it) }
        val params = gatewayParameters(accessToken!!, System.currentTimeMillis().toString(), nonce)
        val response = request("$url?${formEncode(params)}", null, null).getJSONObject("response")
        if (response.optString("resultCode", "0") == "0") return response
        val error = response.optInt("errorCode", -1)
        if (retry && error == 100026) { // token rechazado
            accessToken = null
            refreshToken = null
            ensureToken()
            return gateway(url, retry = false)
        }
        if (retry && error == 101005) return gateway(url, retry = false) // nonce repetido
        throw Exception("ConnectLife respondió con el error $error")
    }

    private fun postForm(url: String, fields: Map<String, String>) =
        request(url, "application/x-www-form-urlencoded", formEncode(fields))

    private fun request(url: String, contentType: String?, body: String?): JSONObject {
        val connection = URL(url).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 15_000
            connection.readTimeout = 30_000
            connection.setRequestProperty("User-Agent", "connectlife/0.14.0")
            if (body != null) {
                connection.requestMethod = "POST"
                connection.doOutput = true
                connection.setRequestProperty("Content-Type", contentType)
                connection.outputStream.use { it.write(body.toByteArray()) }
            }
            val status = connection.responseCode
            // La dirección lleva el token: en los errores sólo se dice la ruta
            if (status != 200) throw Exception("ConnectLife respondió HTTP $status en ${URL(url).path}")
            return JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
        } finally {
            connection.disconnect()
        }
    }

    companion object {
        // Identidad de la app ConnectLife (públicas: vienen dentro de la app)
        private const val GIGYA_KEY = "4_yhTWQmHFpZkQZDSV1uV-_A"
        private const val CLIENT_ID = "5065059336212"
        private const val CLIENT_SECRET = "07swfKgvJhC3ydOUS9YV_SwVz0i4LKqlOLGNUukYHVMsJRF1b-iWeUGcNlXyYCeK"
        private const val APP_ID = "47110565134383"
        private const val APP_SECRET = "yOzhz6junYno-nmULM3Wr7PU_dpSZN22ZdluvVWZ4uW5ZwwG8fIGCHTbrhcnU-iv"
        private const val SIGN_SUFFIX = "D9519A4B756946F081B7BB5B5E8D1197"
        private const val PUBLIC_KEY =
            "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAyyWrNG6q475HIHu7sMVu" +
            "vHof6vlgPeixmxa4EL/UsvVvHPz33NnWoQetQqit9TBNzUjMXw0KlY9PXM4iqHUU" +
            "U+dSyNDq1jZWIiJ2C2FccppswJtIKL3NRMFvT9PFh6NlP/4FUcQKojgKFbF7Kacc" +
            "JPKYHlwaO7qgoIjLxAHlSOXGpucJcOkPzT2EqsSVnW8sn8kenvNmghXDayhgxsh6" +
            "AyxK4kehJplEnmX/iYCfNoFXknGcLqFWYccgBz3fybvx30C/0IgU1980L8QsUAv5" +
            "esZmN8ugnbRgLRxKRlkQQLxQAiZMZdKTAx665YflT3YMHJvEFE8c2XFgoxHzSMc4" +
            "BwIDAQAB"

        fun gatewayParameters(token: String, timestamp: String, nonce: String): Map<String, String> {
            val params = mapOf("accessToken" to token, "appId" to APP_ID, "appSecret" to APP_SECRET, "languageId" to "12",
                "randStr" to nonce, "timeStamp" to timestamp, "timezone" to "1.0", "version" to "5.0")
            return params + ("sign" to sign(signingString(params)))
        }

        fun signingString(params: Map<String, String>) =
            params.toSortedMap().map { "${it.key}=${it.value}" }.joinToString("&") + SIGN_SUFFIX

        private fun sign(text: String): String {
            val key = KeyFactory.getInstance("RSA")
                .generatePublic(X509EncodedKeySpec(Base64.getDecoder().decode(PUBLIC_KEY)))
            val cipher = Cipher.getInstance("RSA/ECB/PKCS1Padding").apply { init(Cipher.ENCRYPT_MODE, key) }
            val digest = MessageDigest.getInstance("SHA-256").digest(text.toByteArray())
            return Base64.getEncoder().encodeToString(cipher.doFinal(digest))
        }

        /** Codificación estricta: `+`, `/` y `=` de la firma tienen que viajar escapados, y el espacio como %20 */
        fun formEncode(fields: Map<String, String>) = fields.toSortedMap().map { "${encode(it.key)}=${encode(it.value)}" }
            .joinToString("&")

        private fun encode(text: String) = buildString {
            for (byte in text.toByteArray()) {
                val c = byte.toInt().toChar()
                if (c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c in "-._~") append(c) else append("%%%02X".format(byte))
            }
        }

        fun parseAppliance(raw: JSONObject): Appliance? {
            if (!raw.has("deviceId")) return null
            val list = raw.optJSONObject("statusList")
            val status = list?.keys()?.asSequence()?.associateWith { list.get(it).toString() } ?: emptyMap()
            return Appliance(
                typeCode = raw.optString("deviceTypeCode"),
                nickname = if (raw.isNull("deviceNickName")) "" else raw.optString("deviceNickName"),
                isOnline = raw.optInt("offlineState", 1) != 0, // 1 = en línea
                status = status,
            )
        }
    }
}
