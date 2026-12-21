package com.laine.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.UnknownHostException
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Isolated in-app updater (one of only two networking classes in Laine, alongside PartnerRelay.kt).
 * Downloads updates from GitHub Releases and nothing else: no health data, no identifiers, no
 * analytics. Every request, including each redirect hop, must be HTTPS to an allowlisted GitHub
 * host on port 443 with no userInfo, or it is refused.
 */
class AppUpdater(private val activity: Activity) : EventChannel.StreamHandler {
    companion object {
        const val MANIFEST_URL = "https://github.com/Kakashimoto14/Laine/releases/latest/download/update-manifest.json"
        val ALLOWED_HOSTS = setOf("github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com")
        private const val REPO_PREFIX = "/Kakashimoto14/Laine/releases/"
        private const val MAX_REDIRECTS = 5
        private const val MAX_MANIFEST_BYTES = 64 * 1024
        private const val MAX_APK_BYTES = 150L * 1024 * 1024

        fun isAllowed(url: URL, requireRepoPath: Boolean = false): Boolean {
            if (url.protocol != "https") return false
            if (url.userInfo != null) return false
            if (url.port != -1 && url.port != 443) return false
            val host = url.host.lowercase()
            if (host !in ALLOWED_HOSTS) return false
            if (requireRepoPath && (host != "github.com" || !url.path.startsWith(REPO_PREFIX))) return false
            return true
        }

        fun updatesDir(activity: Activity) = File(activity.cacheDir, "updates")

        /** Removes leftover downloads from earlier runs. */
        fun cleanStaleFiles(activity: Activity) {
            updatesDir(activity).listFiles()?.forEach { it.delete() }
        }
    }

    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val cancelled = AtomicBoolean(false)
    private var events: EventChannel.EventSink? = null
    private var pendingInstall: File? = null
    private var pendingInstallResult: MethodChannel.Result? = null
    @Volatile
    private var lastVerifiedSha: String? = null

    fun shutdown() {
        cancelled.set(true)
        io.shutdownNow()
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
        events = sink
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "check" -> io.execute { check(result) }
            "download" -> {
                cancelled.set(false)
                val url = call.argument<String>("url") ?: return result.error("bad_args", "url", null)
                val sha = call.argument<String>("sha256") ?: return result.error("bad_args", "sha256", null)
                val size = (call.argument<Number>("sizeBytes") ?: 0).toLong()
                io.execute { download(url, sha.lowercase(), size, result) }
            }
            "cancel" -> {
                cancelled.set(true)
                result.success(null)
            }
            "install" -> install(result)
            else -> result.notImplemented()
        }
    }

    private fun post(block: () -> Unit) = main.post(block)

    /** Opens [start], following up to 5 redirects, each of which must stay on the allowlist. */
    private fun open(start: String, requireRepoOnFirstHop: Boolean = false): HttpURLConnection {
        var url = URL(start)
        repeat(MAX_REDIRECTS + 1) { hop ->
            if (!isAllowed(url, requireRepoPath = requireRepoOnFirstHop && hop == 0)) {
                throw SecurityException("Blocked host: ${url.host}")
            }
            val c = url.openConnection() as HttpURLConnection
            c.instanceFollowRedirects = false
            c.connectTimeout = 10_000
            c.readTimeout = 20_000
            c.setRequestProperty("User-Agent", "Laine-Updater")
            c.setRequestProperty("Accept", "application/octet-stream, application/json")
            val code = c.responseCode
            if (code in 300..399) {
                val location = c.getHeaderField("Location") ?: throw IOException("Redirect without location")
                c.disconnect()
                url = URL(url, location)
                return@repeat
            }
            if (code != 200) {
                c.disconnect()
                throw IOException("HTTP $code")
            }
            return c
        }
        throw IOException("Too many redirects")
    }

    private fun readBounded(input: java.io.InputStream, maxBytes: Int): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        val buf = ByteArray(8 * 1024)
        var total = 0
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            total += n
            if (total > maxBytes) throw IOException("Manifest too large")
            out.write(buf, 0, n)
        }
        return out.toByteArray()
    }

    private fun sha256Of(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buf = ByteArray(64 * 1024)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                digest.update(buf, 0, n)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun check(result: MethodChannel.Result) {
        try {
            val c = open(MANIFEST_URL, requireRepoOnFirstHop = true)
            val text = c.inputStream.use { input ->
                String(readBounded(input, MAX_MANIFEST_BYTES), Charsets.UTF_8)
            }
            c.disconnect()
            post { result.success(text) }
        } catch (e: UnknownHostException) {
            post { result.error("offline", "No connection", null) }
        } catch (e: java.net.SocketTimeoutException) {
            post { result.error("offline", "Timed out", null) }
        } catch (e: java.net.ConnectException) {
            post { result.error("offline", "No connection", null) }
        } catch (e: SecurityException) {
            post { result.error("blocked", e.message, null) }
        } catch (e: Exception) {
            post { result.error("failed", e.message, null) }
        }
    }

    private fun download(url: String, expectedSha: String, expectedSize: Long, result: MethodChannel.Result) {
        val dir = updatesDir(activity).apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        lastVerifiedSha = null
        val file = File(dir, "laine-update.apk")
        try {
            if (!Regex("^[0-9a-f]{64}$").matches(expectedSha)) throw SecurityException("Bad checksum format")
            val c = open(url, requireRepoOnFirstHop = true)
            val total = if (c.contentLengthLong > 0) c.contentLengthLong else expectedSize
            if (total > MAX_APK_BYTES) throw IOException("Update too large")
            val digest = MessageDigest.getInstance("SHA-256")
            var received = 0L
            var lastSent = 0L
            c.inputStream.use { input ->
                file.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        if (cancelled.get()) throw InterruptedException("Cancelled")
                        val n = input.read(buf)
                        if (n < 0) break
                        received += n
                        if (received > MAX_APK_BYTES) throw IOException("Update too large")
                        digest.update(buf, 0, n)
                        out.write(buf, 0, n)
                        if (received - lastSent > 256 * 1024) {
                            lastSent = received
                            val r = received
                            post { events?.success(mapOf("received" to r, "total" to total)) }
                        }
                    }
                }
            }
            c.disconnect()
            val actual = digest.digest().joinToString("") { "%02x".format(it) }
            if (actual != expectedSha || (expectedSize > 0 && received != expectedSize)) {
                file.delete()
                post { result.error("checksum", "SHA-256 mismatch", null) }
                return
            }
            lastVerifiedSha = actual
            val r = received
            post {
                events?.success(mapOf("received" to r, "total" to r))
                result.success(file.absolutePath)
            }
        } catch (e: InterruptedException) {
            file.delete()
            post { result.error("cancelled", "Cancelled", null) }
        } catch (e: UnknownHostException) {
            file.delete()
            post { result.error("offline", "No connection", null) }
        } catch (e: SecurityException) {
            file.delete()
            post { result.error("blocked", e.message, null) }
        } catch (e: Exception) {
            file.delete()
            post { result.error("failed", e.message, null) }
        }
    }

    private fun canInstall(): Boolean =
        Build.VERSION.SDK_INT < 26 || activity.packageManager.canRequestPackageInstalls()

    private fun install(result: MethodChannel.Result) {
        val file = File(updatesDir(activity), "laine-update.apk")
        val expected = lastVerifiedSha
        if (!file.exists() || expected == null) {
            result.error("missing", "No verified update", null)
            return
        }
        io.execute {
            val ok = try {
                sha256Of(file) == expected
            } catch (_: Exception) {
                false
            }
            if (!ok) {
                file.delete()
                lastVerifiedSha = null
                post { result.error("checksum", "Update checksum check failed", null) }
                return@execute
            }
            post {
                if (!canInstall()) {
                    pendingInstall = file
                    pendingInstallResult = result
                    activity.startActivity(
                        Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}")),
                    )
                    return@post
                }
                launchInstaller(file)
                result.success("started")
            }
        }
    }

    /** Called from MainActivity.onResume: finishes an install once permission was granted. */
    fun onResume() {
        val file = pendingInstall ?: return
        val result = pendingInstallResult
        pendingInstall = null
        pendingInstallResult = null
        if (canInstall()) {
            launchInstaller(file)
            result?.success("started")
        } else {
            result?.success("needs_permission")
        }
    }

    private fun launchInstaller(file: File) {
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.fileprovider", file)
        val view = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(view)
    }
}
