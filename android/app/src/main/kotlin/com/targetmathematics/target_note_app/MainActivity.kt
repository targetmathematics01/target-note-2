package com.targetmathematics.target_note_app

import android.app.Activity
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "target_note/platform_files"
    private val pickRequest = 4101
    private val saveRequest = 4102
    private val syncRequest = 4103
    private var pendingResult: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null
    private val worker = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        activeChannel=MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        NotebookJob.attach(activeChannel)
        activeChannel.setMethodCallHandler { call, result -> handle(call, result) }
    }

    private lateinit var activeChannel:MethodChannel
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine){
        if(::activeChannel.isInitialized) NotebookJob.detach(activeChannel)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getOcrKey", "setOcrKey" -> {
                try {
                    val prefs = getSharedPreferences("secrets",MODE_PRIVATE)
                    val alias="targetnote2-gemini"
                    val store=java.security.KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                    val enc=prefs.getString(alias,null)
                    if (call.method=="getOcrKey" && enc==null) {result.success("");return}
                    val key = store.getKey(alias,null) as? javax.crypto.SecretKey ?: run {
                        val gen=javax.crypto.KeyGenerator.getInstance("AES","AndroidKeyStore")
                        gen.init(android.security.keystore.KeyGenParameterSpec.Builder(alias,3)
                            .setBlockModes("GCM").setEncryptionPaddings("NoPadding").build())
                        gen.generateKey()
                    }
                    val cipher=javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
                    if(call.method=="getOcrKey"){
                        val data=android.util.Base64.decode(enc!!,2)
                        cipher.init(2,key,javax.crypto.spec.GCMParameterSpec(128,data,0,12))
                        result.success(String(cipher.doFinal(data,12,data.size-12),Charsets.UTF_8))
                    }else{
                        val value=call.argument<String>("value") ?: ""
                        cipher.init(1,key)
                        val out=android.util.Base64.encodeToString(cipher.iv+cipher.doFinal(value.toByteArray()),2)
                        check(prefs.edit().putString(alias,if (value.isEmpty()) null else out).commit())
                        result.success(true)
                    }
                }catch(e:Exception){result.error("keystore","Android Keystore unavailable",null)}
            }
            "installUpdate" -> {
                try {
                    val f=File(call.argument<String>("path") ?: "").canonicalFile
                    val root=File(filesDir,"TargetNoteV2/Updates").canonicalFile
                    require(f.parentFile==root && f.extension=="apk" && f.exists())
                    @Suppress("DEPRECATION")
                    val incoming=packageManager.getPackageArchiveInfo(f.path,android.content.pm.PackageManager.GET_SIGNATURES)
                    @Suppress("DEPRECATION")
                    val installed=packageManager.getPackageInfo(packageName,android.content.pm.PackageManager.GET_SIGNATURES)
                    @Suppress("DEPRECATION")
                    require(incoming!=null && incoming.packageName==packageName && incoming.versionCode>installed.versionCode &&
                        !incoming.signatures.isNullOrEmpty() && incoming.signatures.contentEquals(installed.signatures)) {
                        "The APK is not a newer release signed for this app."
                    }
                    val uri=androidx.core.content.FileProvider.getUriForFile(this,"$packageName.updates",f)
                    val view=Intent(Intent.ACTION_VIEW).setDataAndType(uri,"application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    startActivity(view)
                    result.success(null)
                } catch(e:Exception){result.error("install",e.message,null)}
            }
            "waitForSync" -> NotebookJob.whenFree(result)
            "scheduleSync" -> try {
                NotebookJob.schedule(this,call.argument<Boolean>("enabled")==true)
                result.success(null)
            } catch(e:Exception){result.error("schedule","Background jobs unavailable.",null)}
            "backupNotebook" -> syncTask(result){
                DeviceBackups.save(this,requireNotNull(call.argument<String>("id")),requireNotNull(call.argument<String>("hash")))
                null
            }
            "backupUsage" -> syncTask(result){ DeviceBackups.usage(this) }
            "offlineText" -> syncTask(result) { OfflineText.read(this, requireNotNull(call.argument<ByteArray>("bytes"))) }
            "getDocumentsPath" -> {
                result.success(filesDir.absolutePath)
            }
            "getClipboardImage" -> {
                try {
                    val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                    val item = cm?.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)
                    val uri = item?.uri
                    if (uri != null) {
                        val raw = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                        if (raw != null) {
                            val bmp = BitmapFactory.decodeByteArray(raw, 0, raw.size)
                            if (bmp != null) {
                                val out = ByteArrayOutputStream()
                                bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
                                bmp.recycle()
                                result.success(out.toByteArray())
                                return
                            }
                        }
                    }
                    result.success(null)
                } catch (_: Exception) {
                    result.success(null)
                }
            }
            "pickSyncLocation" -> {
                if (pendingResult != null) return result.error("busy", "Another file dialog is open", null)
                val mode = call.argument<String>("mode")
                val intent = when (mode) {
                    "folder" -> Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                    "create" -> Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        type = "application/octet-stream"
                        addCategory(Intent.CATEGORY_OPENABLE)
                        putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                    }
                    else -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        type = "*/*"
                        addCategory(Intent.CATEGORY_OPENABLE)
                    }
                }
                intent.addFlags(SyncDocuments.access or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                pendingResult = result
                try {
                    startActivityForResult(intent, syncRequest)
                } catch (e: Exception) {
                    pendingResult = null
                    result.error("picker", "No compatible document picker.", null)
                }
            }
            "listSyncFiles", "statSyncFolder", "readSyncFile", "writeSyncFile", "releaseSyncLocation" -> {
                syncTask(result) { SyncDocuments(contentResolver).handle(call) }
            }
            "pickFile" -> {
                if (pendingResult != null) {
                    result.error("busy", "Another file dialog is open", null); return
                }
                val exts = call.argument<List<String>>("extensions") ?: listOf("png", "jpg", "pdf")
                val mimes = exts.mapNotNull { MimeTypeMap.getSingleton().getMimeTypeFromExtension(it) }
                    .distinct().toTypedArray()
                pendingResult = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    if (!exts.contains("tmnotes") && mimes.isNotEmpty()) putExtra(Intent.EXTRA_MIME_TYPES, mimes)
                }
                startActivityForResult(intent, pickRequest)
            }
            "saveFile" -> {
                if (pendingResult != null) {
                    result.error("busy", "Another file dialog is open", null); return
                }
                val name = call.argument<String>("name") ?: "note.tmnotes"
                pendingSaveBytes = call.argument<ByteArray>("bytes")
                pendingResult = result
                val ext = name.substringAfterLast('.', "")
                val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "application/octet-stream"
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mime
                    putExtra(Intent.EXTRA_TITLE, name)
                }
                startActivityForResult(intent, saveRequest)
            }
            "pdfCount" -> {
                val bytes = call.argument<ByteArray>("bytes") ?: return result.error("pdf","Missing bytes",null)
                worker.execute {
                    val tmp = File.createTempFile("tn_count_", ".pdf",cacheDir)
                    try {
                        tmp.writeBytes(bytes)
                        val n=PdfRenderer(ParcelFileDescriptor.open(tmp,ParcelFileDescriptor.MODE_READ_ONLY)).use { it.pageCount }
                        runOnUiThread { result.success(n) }
                    } catch (e:Exception) {runOnUiThread {result.error("pdf",e.message,null)}} finally {tmp.delete()}
                }
            }
            "renderPdf" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val maxPages = call.argument<Int>("maxPages") ?: 60
                val width = (call.argument<Double>("width") ?: 1800.0).toInt()
                if (bytes == null) { result.error("args", "Missing PDF bytes", null); return }
                worker.execute {
                    try {
                        val pages = renderPdf(bytes, maxPages, width,call.argument<Int>("startPage") ?: 0)
                        runOnUiThread { result.success(pages) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("pdf", e.message, null) }
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun renderPdf(bytes: ByteArray, maxPages: Int, width: Int, start: Int): List<ByteArray> {
        val tmp = File.createTempFile("tnote_", ".pdf", cacheDir)
        try {
        tmp.writeBytes(bytes)
        val out = mutableListOf<ByteArray>()
        ParcelFileDescriptor.open(tmp, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            PdfRenderer(fd).use { renderer ->
                val count = minOf(renderer.pageCount, start+maxPages)
                for (i in start until count) {
                    renderer.openPage(i).use { page ->
                        val scale = minOf(width.toFloat() / page.width, 4096f / page.height)
                        val bmp = Bitmap.createBitmap(maxOf(1,(page.width*scale).toInt()), maxOf(1,(page.height * scale).toInt()), Bitmap.Config.ARGB_8888)
                        bmp.eraseColor(Color.WHITE)
                        page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        val stream = ByteArrayOutputStream()
                        bmp.compress(Bitmap.CompressFormat.PNG, 100, stream)
                        bmp.recycle()
                        out.add(stream.toByteArray())
                    }
                }
            }
        }
        return out
        } finally { tmp.delete() }
    }

    private fun syncTask(result: MethodChannel.Result, task: () -> Any?) {
        worker.execute {
            try {
                val value = task()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("sync", e.message ?: "Storage provider unavailable", null) }
            }
        }
    }

    private fun displayName(uri: Uri): String {
        contentResolver.query(uri, null, null, null, null)?.use { c ->
            val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (idx >= 0 && c.moveToFirst()) return c.getString(idx)
        }
        return uri.lastPathSegment ?: "file"
    }

    @Deprecated("Uses classic activity result API for zero extra dependencies")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val result = pendingResult ?: return
        if (requestCode != pickRequest && requestCode != saveRequest && requestCode != syncRequest) return
        pendingResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pendingSaveBytes = null
            result.success(null); return
        }
        if (requestCode == syncRequest) {
            syncTask(result) {
                val granted = data.flags and SyncDocuments.access
                require(granted == SyncDocuments.access) { "Choose a writable file or folder." }
                contentResolver.takePersistableUriPermission(uri, granted)
                val name = runCatching { displayName(uri) }.getOrNull() ?: "Selected folder"
                mapOf("path" to uri.toString(), "name" to name)
            }
            return
        }
        try {
            if (requestCode == pickRequest) {
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                result.success(mapOf("name" to displayName(uri), "bytes" to bytes, "path" to uri.toString()))
            } else {
                contentResolver.openOutputStream(uri)?.use { it.write(pendingSaveBytes ?: ByteArray(0)) }
                pendingSaveBytes = null
                result.success(uri.toString())
            }
        } catch (e: Exception) {
            result.error("io", e.message, null)
        }
    }
}
