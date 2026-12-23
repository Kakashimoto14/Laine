package com.laine.app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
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
import java.io.FileOutputStream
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
 *
 * A download that is interrupted keeps what it has (`laine-<versionCode>-<sha256>.apk.part`) and
 * continues from there. The finished file must match the manifest's SHA-256, then be a newer Laine
 * signed with the same key, before it is renamed to `.apk` and offered to Android's installer,
 * which checks the signature again.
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

        /** Room Android needs to unpack and install, on top of the download itself. */
        private const val INSTALL_HEADROOM_BYTES = 60L * 1024 * 1024
        private const val MAX_RETRIES = 4
        private const val MAX_AGE_MS = 7 * 24 * 60 * 60 * 1000L
        private val SHA = Regex("^[0-9a-f]{64}$")
        private val FILE_NAME = Regex("^laine-(\\d+)-[0-9a-f]{64}\\.apk(\\.part)?$")

        fun updatesDir(context: Context) = File(context.cacheDir, "updates")

        fun codeOf(info: PackageInfo): Long =
            if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }

        /** Removes downloads that are already installed, older than a week, or not ours. */
        fun cleanStaleFiles(context: Context) {
            val installed = try {
                codeOf(context.packageManager.getPackageInfo(context.packageName, 0))
            } catch (_: Exception) {
                Long.MAX_VALUE
            }
            val oldest = System.currentTimeMillis() - MAX_AGE_MS
            updatesDir(context).listFiles()?.forEach { f ->
                val code = FILE_NAME.find(f.name)?.groupValues?.get(1)?.toLongOrNull()
                if (code == null || code <= installed || f.lastModified() < oldest) f.delete()
            }
        }

        /** Removes every download ("Delete everything"). */
        fun deleteAll(context: Context) {
            updatesDir(context).listFiles()?.forEach { it.delete() }
        }
    }

    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val cancelled = AtomicBoolean(false)
    private var events: EventChannel.EventSink? = null
    private var pendingInstall: File? = null
    private var pendingInstallResult: MethodChannel.Result? = null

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
            "prepared" -> {
                val a = target(call) ?: return result.error("bad_args", "target", null)
                io.execute { prepared(a, result) }
            }
            "download" -> {
                val a = target(call) ?: return result.error("bad_args", "target", null)
                val url = call.argument<String>("url") ?: return result.error("bad_args", "url", null)
                cancelled.set(false)
                io.execute { download(url, a, result) }
            }
            "cancel" -> {
                cancelled.set(true)
                result.success(null)
            }
            "install" -> {
                val a = target(call) ?: return result.error("bad_args", "target", null)
                install(a, result)
            }
            else -> result.notImplemented()
        }
    }

    /** One exact build: the version, digest and size its manifest promised. */
    private class Target(val code: Long, val sha: String, val size: Long)

    private fun target(call: MethodCall): Target? {
        val sha = call.argument<String>("sha256")?.lowercase() ?: return null
        val code = call.argument<Number>("versionCode")?.toLong() ?: return null
        val size = call.argument<Number>("sizeBytes")?.toLong() ?: return null
        if (!SHA.matches(sha) || code <= 0 || size <= 0 || size > MAX_APK_BYTES) return null
        return Target(code, sha, size)
    }

    private fun readyFile(a: Target) = File(updatesDir(activity), "laine-${a.code}-${a.sha}.apk")
    private fun partFile(a: Target) = File(updatesDir(activity), "laine-${a.code}-${a.sha}.apk.part")

    private fun post(block: () -> Unit) = main.post(block)

    private class HttpError(val code: Int) : IOException("HTTP $code")

    /** The release was replaced after its manifest was read, so the file is a different one. */
    private class StaleError : Exception("The release changed")

    /** Opens [start] (from byte [from] on), following up to 5 redirects, each of which must stay on the allowlist. */
    private fun open(start: String, requireRepoOnFirstHop: Boolean = false, from: Long = 0): HttpURLConnection {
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
            if (from > 0) c.setRequestProperty("Range", "bytes=$from-")
            // Compressed transfer would make the byte offsets meaningless.
            c.setRequestProperty("Accept-Encoding", "identity")
            val code = c.responseCode
            if (code in 300..399) {
                val location = c.getHeaderField("Location") ?: throw IOException("Redirect without location")
                c.disconnect()
                url = URL(url, location)
                return@repeat
            }
            if (code != 200 && !(code == 206 && from > 0)) {
                c.disconnect()
                throw HttpError(code)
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

    /** What is already on this phone for [a]: a verified file, part of one, or nothing. */
    private fun prepared(a: Target, result: MethodChannel.Result) {
        val ready = readyFile(a)
        val ok = try {
            ready.length() == a.size && sha256Of(ready) == a.sha
        } catch (_: Exception) {
            false
        }
        if (!ok) ready.delete()
        val part = partFile(a).length().coerceAtMost(a.size)
        post { result.success(mapOf("ready" to ok, "received" to (if (ok) a.size else part))) }
    }

    private fun report(received: Long, total: Long, retrying: Boolean = false) =
        post { events?.success(mapOf("received" to received, "total" to total, "retrying" to retrying)) }

    private fun checkCancelled() {
        if (cancelled.get()) throw InterruptedException("Cancelled")
    }

    /** Appends to [part] from where it stopped. Throws IOException when the connection drops. */
    private fun transfer(url: String, part: File, a: Target) {
        var have = part.length()
        if (have > a.size) {
            part.delete()
            have = 0
        }
        if (have == a.size) return
        val c = open(url, requireRepoOnFirstHop = true, from = have)
        try {
            val resumes = c.responseCode == 206 &&
                c.getHeaderField("Content-Range")?.trim()?.startsWith("bytes $have-") == true
            if (c.responseCode == 206 && !resumes) {
                part.delete()
                throw IOException("Unexpected range")
            }
            // A plain 200 means the server sent the whole file, so start the file again too.
            if (!resumes) have = 0
            if (c.contentLengthLong > 0 && have + c.contentLengthLong != a.size) {
                part.delete()
                throw StaleError()
            }
            var lastSent = have
            report(have, a.size)
            c.inputStream.use { input ->
                FileOutputStream(part, resumes).use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        checkCancelled()
                        val n = input.read(buf)
                        if (n < 0) break
                        have += n
                        if (have > a.size) throw SecurityException("Larger than the manifest says")
                        out.write(buf, 0, n)
                        if (have - lastSent > 256 * 1024) {
                            lastSent = have
                            report(have, a.size)
                        }
                    }
                }
            }
            if (have < a.size) throw IOException("Connection closed early")
        } finally {
            c.disconnect()
        }
    }

    private fun download(url: String, a: Target, result: MethodChannel.Result) {
        val dir = updatesDir(activity).apply { mkdirs() }
        val part = partFile(a)
        val ready = readyFile(a)
        dir.listFiles()?.forEach { if (it != part && it != ready) it.delete() }
        try {
            if (!(ready.length() == a.size && sha256Of(ready) == a.sha)) {
                ready.delete()
                val missing = a.size - part.length().coerceAtMost(a.size)
                if (dir.usableSpace < missing + a.size + INSTALL_HEADROOM_BYTES) {
                    post { result.error("storage", "Not enough space", null) }
                    return
                }
                var failures = 0
                while (true) {
                    checkCancelled()
                    val before = part.length()
                    try {
                        transfer(url, part, a)
                        break
                    } catch (e: IOException) {
                        // Refused outright (gone, forbidden): asking again will not help. 416 means
                        // the partial file no longer fits, so drop it and start over.
                        if (e is HttpError && e.code == 416) part.delete()
                        else if (e is HttpError && e.code in 400..499 && e.code != 408 && e.code != 429) throw e
                        // Only failures in a row count; a slow connection that keeps moving may finish.
                        failures = if (part.length() > before) 1 else failures + 1
                        if (failures > (if (e is UnknownHostException) 1 else MAX_RETRIES)) throw e
                        if (e.message?.contains("ENOSPC") == true) throw e
                        report(part.length(), a.size, retrying = true)
                        repeat((1 shl (failures - 1)) * 10) {
                            checkCancelled()
                            Thread.sleep(100)
                        }
                    }
                }
                if (sha256Of(part) != a.sha) {
                    part.delete()
                    post { result.error("checksum", "SHA-256 mismatch", null) }
                    return
                }
                if (!part.renameTo(ready)) throw IOException("Could not keep the download")
            }
            if (!isNewerLaine(ready)) {
                ready.delete()
                post { result.error("not_laine", "Not a newer Laine signed with the same key", null) }
                return
            }
            report(a.size, a.size)
            post { result.success("ready") }
        } catch (e: InterruptedException) {
            // Pausing keeps the part that arrived; the next try continues from it.
            post { result.error("cancelled", "Cancelled", null) }
        } catch (e: SecurityException) {
            part.delete()
            post { result.error("blocked", e.message, null) }
        } catch (e: StaleError) {
            post { result.error("stale", e.message, null) }
        } catch (e: HttpError) {
            post { result.error("failed", e.message, null) }
        } catch (e: IOException) {
            val full = e.message?.contains("ENOSPC") == true
            post { result.error(if (full) "storage" else "offline", e.message, null) }
        } catch (e: Exception) {
            post { result.error("failed", e.message, null) }
        }
    }

    private fun signers(info: PackageInfo?): Set<Signature> {
        if (info == null) return emptySet()
        if (Build.VERSION.SDK_INT >= 28) {
            val s = info.signingInfo
            if (s != null) {
                val certs = if (s.hasMultipleSigners()) s.apkContentsSigners else s.signingCertificateHistory
                if (!certs.isNullOrEmpty()) return certs.toSet()
            }
        }
        @Suppress("DEPRECATION")
        return info.signatures?.filterNotNull()?.toSet() ?: emptySet()
    }

    /**
     * The file must be this app, a higher version, and share a signing certificate with the
     * installed copy. Some Android versions cannot report a file's certificates; then only the name
     * and version are checked here, and Android's installer still refuses a different key.
     */
    @Suppress("DEPRECATION")
    private fun isNewerLaine(file: File): Boolean {
        val pm = activity.packageManager
        val flags = PackageManager.GET_SIGNATURES or
            (if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else 0)
        val mine = pm.getPackageInfo(activity.packageName, flags)
        val theirs = pm.getPackageArchiveInfo(file.absolutePath, flags)
            ?: pm.getPackageArchiveInfo(file.absolutePath, 0)
            ?: return false
        if (theirs.packageName != activity.packageName) return false
        if (codeOf(theirs) <= codeOf(mine)) return false
        val a = signers(mine)
        val b = signers(theirs)
        return a.isEmpty() || b.isEmpty() || a.any { it in b }
    }

    private fun canInstall(): Boolean =
        Build.VERSION.SDK_INT < 26 || activity.packageManager.canRequestPackageInstalls()

    private fun install(a: Target, result: MethodChannel.Result) {
        io.execute {
            val file = readyFile(a)
            val ok = try {
                file.length() == a.size && sha256Of(file) == a.sha
            } catch (_: Exception) {
                false
            }
            if (!ok) {
                file.delete()
                post { result.error("missing", "No verified update", null) }
                return@execute
            }
            post {
                try {
                    if (!canInstall()) {
                        activity.startActivity(
                            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}")),
                        )
                        pendingInstall = file
                        pendingInstallResult = result
                        return@post
                    }
                    launchInstaller(file)
                    result.success("started")
                } catch (e: Exception) {
                    result.error("failed", e.message, null)
                }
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
            try {
                launchInstaller(file)
                result?.success("started")
            } catch (e: Exception) {
                result?.error("failed", e.message, null)
            }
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
