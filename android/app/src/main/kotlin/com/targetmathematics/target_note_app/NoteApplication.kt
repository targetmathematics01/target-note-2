package com.targetmathematics.target_note_app

import android.app.Application
import java.io.File

class NoteApplication : Application(){
    override fun onCreate(){
        super.onCreate()
        val original=Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            runCatching{
                val log=File(filesDir,"TargetNoteV2/android-events.log")
                log.parentFile?.mkdirs()
                val row="${java.util.Date()} ${error.javaClass.simpleName} "+error.stackTrace.take(8).joinToString(" ") { "${it.className}.${it.methodName}:${it.lineNumber}" }+"\n"
                if(log.length()>65536)log.writeText(row) else log.appendText(row)
            }
            original?.uncaughtException(thread,error)
        }
    }
}
