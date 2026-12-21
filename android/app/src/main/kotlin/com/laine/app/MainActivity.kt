package com.laine.app

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.ComponentName
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Laine's native side. Everything here is offline except AppUpdater and PartnerRelay, which are
 * the only classes allowed to touch the network (CI enforces this).
 *
 * Channel "com.laine.app/native":
 *  - dial, sharePdf, saveFile, openFile: crisis dialer, report sharing, backup files (SAF)
 *  - permissions, appInfo, uptimeInfo: privacy monitor, installed version, monotonic clock
 *  - setDisguise / getDisguise: launcher alias swap ("Laine" <-> "Notes")
 *  - setScreenSecure: toggle FLAG_SECURE (forced on for API < 33, lock screen & recovery phrase)
 *  - clearExports / clearAllLocalArtifacts: wipe cached reports, updates, reminders & clipboard
 *  - requestNotifications, scheduleReminders, schedulePartnerReminder: local reminders
 *  - bioAvailable, bioEnroll, bioUnlock, bioClear: biometric unlock of the real vault
 * Channel "com.laine.app/updater" (+ EventChannel "com.laine.app/update_progress"): AppUpdater.
 * Channel "com.laine.app/partner_relay": PartnerRelay.
 */
class MainActivity : FlutterFragmentActivity() {
    private var pendingSave: Pair<ByteArray, MethodChannel.Result>? = null
    private var pendingOpen: MethodChannel.Result? = null
    private var pendingNotif: MethodChannel.Result? = null
    private lateinit var updater: AppUpdater
    private lateinit var biometrics: Biometrics
    private var relay: PartnerRelay? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AppUpdater.cleanStaleFiles(this)
        // A shared report is plain health data in the cache; keep it only briefly.
        clearReports(olderThanMs = 10 * 60 * 1000L)
        // Health data never appears in the recent-apps thumbnail: Android 13+ uses the dedicated
        // recents-hiding API; Android 12 and below enforce FLAG_SECURE unconditionally.
        if (Build.VERSION.SDK_INT >= 33) {
            setRecentsScreenshotEnabled(false)
        } else {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        updater = AppUpdater(this)
        biometrics = Biometrics(this)

        MethodChannel(messenger, "com.laine.app/native").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "dial" -> dial(call.arguments as? String, result)
                    "sharePdf" -> sharePdf(call.argument<ByteArray>("bytes"), call.argument<String>("name"), result)
                    "savePdf", "saveFile" -> saveFile(
                        call.argument<ByteArray>("bytes"),
                        call.argument<String>("name"),
                        call.argument<String>("mime") ?: "application/pdf",
                        result,
                    )
                    "openFile" -> openFile(result)
                    "permissions" -> result.success(permissions())
                    "appInfo" -> result.success(appInfo())
                    "uptimeInfo" -> result.success(uptimeInfo())
                    "setScreenSecure" -> {
                        setScreenSecure(call.arguments as? Boolean == true)
                        result.success(null)
                    }
                    "setDisguise" -> {
                        setDisguise(call.arguments as? Boolean == true)
                        result.success(null)
                    }
                    "getDisguise" -> result.success(isDisguised())
                    "clearExports" -> {
                        clearReports(0L)
                        result.success(null)
                    }
                    "clearAllLocalArtifacts" -> {
                        clearReports(0L)
                        AppUpdater.cleanStaleFiles(this)
                        Reminders.clearAll(this)
                        clearClipboard()
                        result.success(null)
                    }
                    "copySensitive" -> {
                        copySensitive(call.arguments as? String ?: "")
                        result.success(null)
                    }
                    "requestNotifications" -> requestNotifications(result)
                    "scheduleReminders" -> {
                        Reminders.replaceAll(this, call.arguments as? String ?: "[]")
                        result.success(null)
                    }
                    "schedulePartnerReminder" -> {
                        Reminders.replacePartner(this, call.arguments as? String ?: "[]")
                        result.success(null)
                    }
                    "shareText" -> shareText(call.arguments as? String, result)
                    "bioAvailable" -> result.success(biometrics.available())
                    "bioEnroll" -> biometrics.enroll(call.arguments as String, result)
                    "bioUnlock" -> biometrics.unlock(
                        call.argument<String>("iv")!!,
                        call.argument<String>("ct")!!,
                        call.argument<String>("alias"),
                        result,
                    )
                    "bioClear" -> {
                        biometrics.clear()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("native_error", e.message, null)
            }
        }

        MethodChannel(messenger, "com.laine.app/updater").setMethodCallHandler { call, result ->
            updater.handle(call, result)
        }
        EventChannel(messenger, "com.laine.app/update_progress").setStreamHandler(updater)

        val partnerRelay = PartnerRelay()
        relay = partnerRelay
        MethodChannel(messenger, "com.laine.app/partner_relay").setMethodCallHandler { call, result ->
            partnerRelay.handle(call, result)
        }
    }

    /** Android share sheet for a plain-text message (the partner invite). */
    private fun shareText(text: String?, result: MethodChannel.Result) {
        if (text.isNullOrBlank()) {
            result.error("bad_args", "Nothing to share", null)
            return
        }
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
        }
        startActivity(Intent.createChooser(send, null))
        result.success(true)
    }

    override fun onResume() {
        super.onResume()
        if (::updater.isInitialized) updater.onResume()
    }

    override fun onDestroy() {
        if (::updater.isInitialized) updater.shutdown()
        relay?.shutdown()
        super.onDestroy()
    }

    private fun uptimeInfo(): Map<String, Any> {
        val bootCount = try {
            Settings.Global.getInt(contentResolver, Settings.Global.BOOT_COUNT, 0)
        } catch (_: Exception) {
            0
        }
        return mapOf(
            "uptimeMs" to SystemClock.elapsedRealtime(),
            "bootCount" to bootCount,
        )
    }

    private fun setScreenSecure(on: Boolean) {
        runOnUiThread {
            if (on || Build.VERSION.SDK_INT < 33) {
                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }

    private fun clearClipboard() {
        try {
            val cm = getSystemService(android.content.ClipboardManager::class.java) ?: return
            if (Build.VERSION.SDK_INT >= 28) {
                cm.clearPrimaryClip()
            } else {
                cm.setPrimaryClip(ClipData.newPlainText("", ""))
            }
        } catch (_: Exception) {
            // Best-effort clipboard wipe.
        }
    }

    // ---- Dialer, report sharing, files -------------------------------------

    private fun dial(raw: String?, result: MethodChannel.Result) {
        val number = raw?.filter { it.isDigit() || it == '+' }
        if (number.isNullOrEmpty()) {
            result.error("bad_number", "No number", null)
            return
        }
        startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$number")))
        result.success(null)
    }

    private fun safeName(name: String?, ext: String): String {
        val cleaned = (name ?: "Laine.$ext").replace(Regex("[^A-Za-z0-9._ -]"), "")
        return if (cleaned.endsWith(".$ext")) cleaned else "$cleaned.$ext"
    }

    private fun sharePdf(bytes: ByteArray?, name: String?, result: MethodChannel.Result) {
        if (bytes == null || bytes.isEmpty()) {
            result.error("no_bytes", "Empty PDF", null)
            return
        }
        val dir = File(cacheDir, "reports").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val file = File(dir, safeName(name, "pdf"))
        file.writeBytes(bytes)
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "application/pdf"
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newRawUri(file.name, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(send, "Save or share your report"))
        result.success(null)
    }

    private fun saveFile(bytes: ByteArray?, name: String?, mime: String, result: MethodChannel.Result) {
        if (bytes == null || bytes.isEmpty()) {
            result.error("no_bytes", "Empty file", null)
            return
        }
        pendingSave?.second?.success(false)
        pendingSave = Pair(bytes, result)
        val ext = if (mime == "application/pdf") "pdf" else "laine"
        val create = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mime
            putExtra(Intent.EXTRA_TITLE, safeName(name, ext))
        }
        @Suppress("DEPRECATION")
        startActivityForResult(create, SAVE_REQUEST)
    }

    private fun openFile(result: MethodChannel.Result) {
        pendingOpen?.success(null)
        pendingOpen = result
        val open = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        @Suppress("DEPRECATION")
        startActivityForResult(open, OPEN_REQUEST)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        val uri = data?.data
        when (requestCode) {
            SAVE_REQUEST -> {
                val pending = pendingSave ?: return
                pendingSave = null
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    pending.second.success(false)
                    return
                }
                try {
                    contentResolver.openOutputStream(uri, "wt")?.use { it.write(pending.first) }
                    pending.second.success(true)
                } catch (e: Exception) {
                    pending.second.error("save_failed", e.message, null)
                }
            }
            OPEN_REQUEST -> {
                val pending = pendingOpen ?: return
                pendingOpen = null
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    pending.success(null)
                    return
                }
                try {
                    val bytes = contentResolver.openInputStream(uri)?.use { input ->
                        // Backups are small; refuse anything absurdly large.
                        val out = java.io.ByteArrayOutputStream()
                        val buf = ByteArray(16 * 1024)
                        var total = 0
                        while (true) {
                            val n = input.read(buf)
                            if (n < 0) break
                            total += n
                            if (total > MAX_BACKUP_BYTES) throw IllegalStateException("File too large")
                            out.write(buf, 0, n)
                        }
                        out.toByteArray()
                    }
                    pending.success(bytes)
                } catch (e: Exception) {
                    pending.error("open_failed", e.message, null)
                }
            }
        }
    }

    // ---- Privacy monitor and version ---------------------------------------

    private fun packageInfo(flags: Int) = if (Build.VERSION.SDK_INT >= 33) {
        packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(flags.toLong()))
    } else {
        @Suppress("DEPRECATION")
        packageManager.getPackageInfo(packageName, flags)
    }

    private fun permissions(): Map<String, Any> {
        val info = packageInfo(PackageManager.GET_PERMISSIONS)
        val debuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        return mapOf(
            "permissions" to (info.requestedPermissions?.toList() ?: emptyList<String>()),
            "debuggable" to debuggable,
        )
    }

    private fun appInfo(): Map<String, Any> {
        val info = packageInfo(0)
        val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
        return mapOf("versionName" to (info.versionName ?: "0"), "versionCode" to code)
    }

    // ---- Disguise ------------------------------------------------------------

    private fun alias(name: String) = ComponentName(this, "$packageName.$name")

    private fun isDisguised(): Boolean =
        packageManager.getComponentEnabledSetting(alias("MainActivityDisguised")) ==
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED

    private fun setDisguise(on: Boolean) {
        val enabled = PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        val disabled = PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        // Enable the new entry first so the app always has a launcher icon.
        packageManager.setComponentEnabledSetting(
            alias(if (on) "MainActivityDisguised" else "MainActivityDefault"), enabled, PackageManager.DONT_KILL_APP,
        )
        packageManager.setComponentEnabledSetting(
            alias(if (on) "MainActivityDefault" else "MainActivityDisguised"), disabled, PackageManager.DONT_KILL_APP,
        )
    }

    // ---- Notifications permission (Android 13+) ----------------------------

    private fun requestNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        pendingNotif?.success(false)
        pendingNotif = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIF_REQUEST)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NOTIF_REQUEST) {
            pendingNotif?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingNotif = null
        }
    }

    companion object {
        private const val SAVE_REQUEST = 4207
        private const val OPEN_REQUEST = 4208
        private const val NOTIF_REQUEST = 4209
        private const val MAX_BACKUP_BYTES = 50 * 1024 * 1024
    }

    /**
     * Puts health text on the clipboard marked sensitive: Android 13+ hides it in the
     * clipboard preview, and keyboards that honour the flag (such as Gboard) keep it out of
     * clipboard history.
     */
    private fun copySensitive(text: String) {
        val cm = getSystemService(android.content.ClipboardManager::class.java) ?: return
        val clip = ClipData.newPlainText("Laine", text)
        clip.description.extras = android.os.PersistableBundle().apply {
            putBoolean(if (Build.VERSION.SDK_INT >= 33) android.content.ClipDescription.EXTRA_IS_SENSITIVE else "android.content.extra.IS_SENSITIVE", true)
        }
        cm.setPrimaryClip(clip)
    }

    /** Deletes shared report PDFs in the cache that are older than [olderThanMs]. */
    private fun clearReports(olderThanMs: Long) {
        val cutoff = System.currentTimeMillis() - olderThanMs
        File(cacheDir, "reports").listFiles()?.forEach { if (it.lastModified() <= cutoff) it.delete() }
    }
}
