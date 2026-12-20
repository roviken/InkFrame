package com.inkframe.mobile

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_CODE_EXPORT_PNG = 0x4946
    }

    private var pendingExportResult: MethodChannel.Result? = null
    private var pendingExportBytes: ByteArray? = null
    private var pendingExportFileName: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inkframe/storage")
            .setMethodCallHandler { call, result ->
                if (call.method == "getAppDirectory") {
                    result.success(applicationContext.filesDir.absolutePath)
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inkframe/export")
            .setMethodCallHandler { call, result ->
                handleExportCall(call, result)
            }
    }

    private fun handleExportCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "savePng") {
            result.notImplemented()
            return
        }
        if (pendingExportResult != null) {
            result.error("EXPORT_IN_PROGRESS", "已有导出任务正在进行", null)
            return
        }

        val rawName = call.argument<String>("fileName")?.trim().orEmpty()
        val fileName = sanitizeFileName(rawName)
        val bytes = call.argument<ByteArray>("bytes")
        if (bytes == null || bytes.isEmpty()) {
            result.error("INVALID_ARGS", "PNG 数据为空，无法导出", null)
            return
        }

        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "image/png"
            putExtra(Intent.EXTRA_TITLE, fileName)
        }

        pendingExportResult = result
        pendingExportBytes = bytes
        pendingExportFileName = fileName

        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_CODE_EXPORT_PNG)
        } catch (_: ActivityNotFoundException) {
            clearPendingExport()
            result.error("EXPORT_UNSUPPORTED", "当前设备不支持系统保存对话框", null)
        } catch (e: Exception) {
            clearPendingExport()
            result.error("EXPORT_FAILED", e.message ?: "无法打开系统保存对话框", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST_CODE_EXPORT_PNG) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }

        val exportResult = pendingExportResult
        val bytes = pendingExportBytes
        val fallbackName = pendingExportFileName ?: "inkframe_export.png"
        clearPendingExport()

        if (exportResult == null) {
            return
        }

        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || bytes == null) {
            exportResult.success(mapOf("status" to "cancelled"))
            return
        }

        Thread {
            try {
                writeBytesToUri(uri, bytes)
                val displayName = resolveDisplayName(uri) ?: fallbackName
                runOnUiThread {
                    exportResult.success(
                        mapOf(
                            "status" to "saved",
                            "path" to displayName,
                            "uri" to uri.toString(),
                        ),
                    )
                }
            } catch (e: Exception) {
                try {
                    DocumentsContract.deleteDocument(contentResolver, uri)
                } catch (_: Exception) {
                    // Best-effort cleanup of empty/partial document created by SAF.
                }
                val message = e.message ?: "写入 PNG 文件失败"
                runOnUiThread {
                    exportResult.error("EXPORT_FAILED", message, null)
                }
            }
        }.start()
    }

    override fun onDestroy() {
        clearPendingExport()
        super.onDestroy()
    }

    private fun clearPendingExport() {
        pendingExportResult = null
        pendingExportBytes = null
        pendingExportFileName = null
    }

    private fun writeBytesToUri(uri: Uri, bytes: ByteArray) {
        val stream = try {
            contentResolver.openOutputStream(uri, "wt")
        } catch (_: IllegalArgumentException) {
            contentResolver.openOutputStream(uri)
        } ?: throw IOException("无法打开目标文件写入流")

        stream.use { out ->
            out.write(bytes)
            out.flush()
        }
    }

    private fun resolveDisplayName(uri: Uri): String? {
        return try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) cursor.getString(idx) else null
                } else {
                    null
                }
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun sanitizeFileName(raw: String): String {
        val leaf = raw.replace('\\', '/').substringAfterLast('/')
        val cleaned = leaf
            .replace(Regex("[<>:\"/\\\\|?*\\x00-\\x1F]"), "_")
            .trim(' ', '.')
        if (cleaned.isEmpty() || cleaned.equals(".png", ignoreCase = true)) {
            return "inkframe_export.png"
        }
        return if (cleaned.lowercase().endsWith(".png")) cleaned else "$cleaned.png"
    }
}
