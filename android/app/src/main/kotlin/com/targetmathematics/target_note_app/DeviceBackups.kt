package com.targetmathematics.target_note_app

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.File
import java.security.MessageDigest

/** Publish only a complete, read-back verified file. Keep the previous revision. */
internal object DeviceBackups {
    private val relative = Environment.DIRECTORY_DOWNLOADS + "/Target Note Backups/"
    private fun digest(context: Context, uri: Uri): String {
        val md=MessageDigest.getInstance("SHA-256")
        requireNotNull(context.contentResolver.openInputStream(uri)).use { input ->
            val buffer=ByteArray(65536)
            while(true) {
                val n=input.read(buffer)
                if(n<0)break
                md.update(buffer,0,n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }
    private fun own(context:Context, uri:Uri, id:String):Boolean {
        if (Build.VERSION.SDK_INT < 29 || uri.authority != MediaStore.AUTHORITY) return false
        return runCatching {
            context.contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.RELATIVE_PATH,
                MediaStore.MediaColumns.DISPLAY_NAME, MediaStore.MediaColumns.OWNER_PACKAGE_NAME), null,null,null)?.use {
                it.moveToFirst() && it.getString(0)==relative &&
                    it.getString(1).startsWith("$id-") && it.getString(2)==context.packageName
            }==true
        }.getOrDefault(false)
    }
    @Synchronized fun save(context:Context, id:String, hash:String) {
        require(id.matches(Regex("[A-Za-z0-9_-]{1,128}")))
        check(Build.VERSION.SDK_INT>=29) { "Choose a folder through Back up to folder on Android 9 or earlier." }
        val input=File(context.filesDir,"TargetNoteV2/$id.tmnotes")
        val prefs=context.getSharedPreferences("external-backups", Context.MODE_PRIVATE)
        val prev=prefs.getString("latest:$id",null)?.let { Uri.parse(it) }
        if(prev!=null && own(context,prev,id) && digest(context,prev)==hash) return
        val old=prefs.getString("prior:$id",null)?.let { Uri.parse(it) }
        val resolver=context.contentResolver
        val attrs=ContentValues().apply {
            put(MediaStore.MediaColumns.RELATIVE_PATH, relative)
            put(MediaStore.MediaColumns.MIME_TYPE,"application/octet-stream")
            put(MediaStore.MediaColumns.DISPLAY_NAME,"$id-${System.currentTimeMillis()}.tmnotes")
            put(MediaStore.MediaColumns.IS_PENDING,1)
        }
        val uri=requireNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI,attrs))
        try{
            input.inputStream().use { src -> requireNotNull(resolver.openOutputStream(uri,"w")).use { src.copyTo(it) } }
            check(digest(context,uri)==hash)
            check(resolver.update(uri,ContentValues().apply {put(MediaStore.MediaColumns.IS_PENDING,0)},null,null)==1)
        }catch(e:Exception){
            runCatching {resolver.delete(uri,null,null)}
            throw e
        }
        check(prefs.edit().putString("latest:$id",uri.toString()).putString("prior:$id",prev?.toString()).commit())
        if(old!=null && old!=prev && own(context,old,id))runCatching{resolver.delete(old,null,null)}
    }
    fun usage(context:Context):Long{
        if(Build.VERSION.SDK_INT<29)return 0
        var total=0L
        context.contentResolver.query(MediaStore.Downloads.EXTERNAL_CONTENT_URI,arrayOf(MediaStore.MediaColumns.SIZE),
            "${MediaStore.MediaColumns.RELATIVE_PATH}=? AND ${MediaStore.MediaColumns.OWNER_PACKAGE_NAME}=?",arrayOf(relative,context.packageName),null)?.use{
            while(it.moveToNext())total+=it.getLong(0)
        }
        return total
    }
}
