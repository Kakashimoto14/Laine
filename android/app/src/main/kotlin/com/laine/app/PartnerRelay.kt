package com.laine.app

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.UnknownHostException
import java.util.concurrent.Executors

/**
 * Partner Mode's relay client: the only other networking code in Laine besides AppUpdater.
 *
 * It talks to ONE host, the Supabase relay configured at build time (LAINE_RELAY_URL), over
 * HTTPS, without following redirects, and only calls the five Partner Mode functions. It is
 * called only after the person links a partner. Everything it carries was encrypted on the
 * phone first (AES-256-GCM): the relay stores ciphertext it cannot read.
 */
class PartnerRelay {
    companion object {
        private val FUNCTIONS = setOf(
            "create_pairing", "claim_pairing", "push_partner_blob", "pull_partner_blob", "revoke_partner_room",
        )
        private const val MAX_BODY_BYTES = 64 * 1024
        private const val MAX_RESPONSE_BYTES = 128 * 1024

        /** The configured relay base, or null when Partner sync is not set up in this build. */
        fun base(): URL? {
            val raw = BuildConfig.LAINE_RELAY_URL.trim().trimEnd('/')
            if (raw.isEmpty() || BuildConfig.LAINE_RELAY_ANON_KEY.isBlank()) return null
            return try {
                val u = URL(raw)
                if (u.protocol == "https" && u.host.isNotEmpty() && u.userInfo == null) u else null
            } catch (e: Exception) {
                null
            }
        }
    }

    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    fun shutdown() {
        io.shutdownNow()
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "configured" -> result.success(base() != null)
            "host" -> result.success(base()?.host)
            "rpc" -> {
                val fn = call.argument<String>("fn")
                val body = call.argument<String>("body") ?: "{}"
                if (fn == null || fn !in FUNCTIONS) {
                    result.error("blocked", "Unknown relay function", null)
                    return
                }
                if (body.toByteArray(Charsets.UTF_8).size > MAX_BODY_BYTES) {
                    result.error("failed", "Request too large", null)
                    return
                }
                io.execute { rpc(fn, body, result) }
            }
            else -> result.notImplemented()
        }
    }

    private fun rpc(fn: String, body: String, result: MethodChannel.Result) {
        val base = base()
        if (base == null) {
            main.post { result.error("not_configured", "Partner sync is not set up in this build", null) }
            return
        }
        var conn: HttpURLConnection? = null
        try {
            val url = URL("${base.protocol}://${base.host}${if (base.port > 0) ":" + base.port else ""}/rest/v1/rpc/$fn")
            if (url.host != base.host || url.protocol != "https") throw SecurityException("blocked")
            conn = (url.openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 10_000
                readTimeout = 15_000
                requestMethod = "POST"
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("Accept", "application/json")
                setRequestProperty("apikey", BuildConfig.LAINE_RELAY_ANON_KEY)
                setRequestProperty("Authorization", "Bearer ${BuildConfig.LAINE_RELAY_ANON_KEY}")
            }
            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val bytes = stream?.use { s ->
                val out = java.io.ByteArrayOutputStream()
                val buf = ByteArray(8 * 1024)
                while (true) {
                    val n = s.read(buf)
                    if (n < 0) break
                    out.write(buf, 0, n)
                    if (out.size() > MAX_RESPONSE_BYTES) throw IOException("Response too large")
                }
                out.toByteArray()
            } ?: ByteArray(0)
            val text = String(bytes, Charsets.UTF_8)
            main.post {
                when {
                    code in 200..299 -> result.success(text)
                    code == 401 || code == 403 || (code == 400 && text.contains("forbidden", ignoreCase = true)) ->
                        result.error("forbidden", "Relay refused the request", null)
                    code in 300..399 -> result.error("blocked", "Relay tried to redirect", null)
                    else -> result.error("failed", "Relay error $code", null)
                }
            }
        } catch (e: UnknownHostException) {
            main.post { result.error("offline", "No connection", null) }
        } catch (e: IOException) {
            main.post { result.error("offline", e.message ?: "No connection", null) }
        } catch (e: SecurityException) {
            main.post { result.error("blocked", "Blocked by the relay allowlist", null) }
        } catch (e: Exception) {
            main.post { result.error("failed", "Relay error", null) }
        } finally {
            conn?.disconnect()
        }
    }
}
