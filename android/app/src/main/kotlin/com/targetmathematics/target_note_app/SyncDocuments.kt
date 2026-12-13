package com.targetmathematics.target_note_app

import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract as Documents
import io.flutter.plugin.common.MethodCall
import java.security.MessageDigest

/** Only the file or tree explicitly granted through the system picker. */
internal class SyncDocuments(private val resolver: ContentResolver) {
    companion object {
        private const val toolsFile = "Target-Note-Tools.json"
        const val access = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }

    private fun children(tree: Uri, stamps: MutableMap<String, String?>? = null, includeTools: Boolean = false): Map<String, Uri> {
        val uri = Documents.buildChildDocumentsUriUsingTree(tree, Documents.getTreeDocumentId(tree))
        val columns = arrayOf(Documents.Document.COLUMN_DOCUMENT_ID,
            Documents.Document.COLUMN_DISPLAY_NAME, Documents.Document.COLUMN_MIME_TYPE,
            Documents.Document.COLUMN_LAST_MODIFIED, Documents.Document.COLUMN_SIZE)
        val result = mutableMapOf<String, Uri>()
        val cursor = resolver.query(uri, columns, null, null, null)
            ?: error("Cannot access this folder.")
        cursor.use {
            check(!it.extras.getBoolean(Documents.EXTRA_LOADING)) { "Folder is still loading." }
            check(it.extras.getString(Documents.EXTRA_ERROR) == null) { "Folder unavailable." }
            while (it.moveToNext()) {
                val name = it.getString(1) ?: continue
                if ((!name.endsWith(".tmnotes", true) && !(includeTools && name == toolsFile)) || it.getString(2) == Documents.Document.MIME_TYPE_DIR) continue
                check(name !in result) { "The folder contains duplicate file names." }
                if (stamps != null) {
                    val time = it.getColumnIndex(Documents.Document.COLUMN_LAST_MODIFIED)
                    val size = it.getColumnIndex(Documents.Document.COLUMN_SIZE)
                    val modified = if (time < 0 || it.isNull(time)) 0L else it.getLong(time)
                    val length = if (size < 0 || it.isNull(size)) 0L else it.getLong(size)
                    stamps[name] = if (modified > 0 && length > 0) "${it.getString(0)}:$modified:$length" else null
                }
                result[name] = Documents.buildDocumentUriUsingTree(tree, it.getString(0))
            }
        }
        return result
    }

    private fun bytes(uri: Uri): ByteArray =
        resolver.openInputStream(uri)?.use { it.readBytes() } ?: error("Document unavailable.")

    fun handle(call: MethodCall): Any? {
        val root = Uri.parse(requireNotNull(call.argument<String>("path")))
        require(root.scheme == "content")
        if (call.method == "releaseSyncLocation") {
            resolver.releasePersistableUriPermission(root, access)
            return null
        }
        val folder = call.argument<Boolean>("folder") == true
        if (call.method == "statSyncFolder") {
            require(folder)
            val stamps = mutableMapOf<String, String?>()
            children(root, stamps)
            return stamps
        }
        if (call.method == "listSyncFiles") return children(root).keys.toList()
        val name = requireNotNull(call.argument<String>("name"))
        val file = if (folder) children(root, includeTools = name == toolsFile)[name] else root
        if (call.method == "readSyncFile") return file?.let { bytes(it) }
        require(call.method == "writeSyncFile")
        val data = requireNotNull(call.argument<ByteArray>("bytes"))
        val expected = call.argument<String>("expected")
        val actual = file?.let {
            MessageDigest.getInstance("SHA-256").digest(bytes(it)).joinToString("") { b -> "%02x".format(b) }
        }
        check(actual == expected) { "Document changed. Retrying later." }
        val destination = file ?: run {
            require(folder && (name == toolsFile || name.matches(Regex("[A-Za-z0-9_-]{1,128}\\.tmnotes"))))
            val parent = Documents.buildDocumentUriUsingTree(root, Documents.getTreeDocumentId(root))
            Documents.createDocument(resolver, parent, "application/octet-stream", name)
                ?: error("Cannot create a notebook here.")
        }
        val stream = resolver.openOutputStream(destination, "wt") ?: error("Cannot write to this location.")
        stream.use { it.write(data) }
        return null
    }
}
