package com.laine.app

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Laine's only native code: one MethodChannel, no plugins and no network.
 *  - dial:        opens the dialer with a crisis number filled in (ACTION_DIAL, no permission).
 *  - sharePdf:    shares the doctor report through a FileProvider content:// URI.
 *  - savePdf:     lets the user pick where to save it (Storage Access Framework, no permission).
 *  - permissions: lists the permissions this installed app declares, for the privacy monitor.
 */
class MainActivity : FlutterActivity() {
    private var pendingSave: Pair<ByteArray, MethodChannel.Result>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.laine.app/native")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "dial" -> dial(call.arguments as? String, result)
                        "sharePdf" -> sharePdf(call.argument<ByteArray>("bytes"), call.argument<String>("name"), result)
                        "savePdf" -> savePdf(call.argument<ByteArray>("bytes"), call.argument<String>("name"), result)
                        "permissions" -> result.success(permissions())
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("native_error", e.message, null)
                }
            }
    }

    private fun dial(raw: String?, result: MethodChannel.Result) {
        val number = raw?.filter { it.isDigit() || it == '+' }
        if (number.isNullOrEmpty()) {
            result.error("bad_number", "No number", null)
            return
        }
        startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$number")))
        result.success(null)
    }

    private fun safeName(name: String?): String {
        val cleaned = (name ?: "Laine-report.pdf").replace(Regex("[^A-Za-z0-9._ -]"), "")
        return if (cleaned.endsWith(".pdf")) cleaned else "$cleaned.pdf"
    }

    private fun sharePdf(bytes: ByteArray?, name: String?, result: MethodChannel.Result) {
        if (bytes == null || bytes.isEmpty()) {
            result.error("no_bytes", "Empty PDF", null)
            return
        }
        // Reports live only in the app's private cache; older ones are removed first.
        val dir = File(cacheDir, "reports").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val file = File(dir, safeName(name))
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

    private fun savePdf(bytes: ByteArray?, name: String?, result: MethodChannel.Result) {
        if (bytes == null || bytes.isEmpty()) {
            result.error("no_bytes", "Empty PDF", null)
            return
        }
        pendingSave?.second?.success(false)
        pendingSave = Pair(bytes, result)
        val create = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/pdf"
            putExtra(Intent.EXTRA_TITLE, safeName(name))
        }
        @Suppress("DEPRECATION")
        startActivityForResult(create, SAVE_REQUEST)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != SAVE_REQUEST) return
        val pending = pendingSave ?: return
        pendingSave = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending.second.success(false)
            return
        }
        try {
            contentResolver.openOutputStream(uri)?.use { it.write(pending.first) }
            pending.second.success(true)
        } catch (e: Exception) {
            pending.second.error("save_failed", e.message, null)
        }
    }

    private fun permissions(): Map<String, Any> {
        val info = if (Build.VERSION.SDK_INT >= 33) {
            packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong()))
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, PackageManager.GET_PERMISSIONS)
        }
        val debuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        return mapOf(
            "permissions" to (info.requestedPermissions?.toList() ?: emptyList<String>()),
            "debuggable" to debuggable,
        )
    }

    companion object {
        private const val SAVE_REQUEST = 4207
    }
}
