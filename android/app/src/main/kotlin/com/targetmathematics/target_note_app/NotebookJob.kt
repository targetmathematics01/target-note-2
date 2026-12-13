package com.targetmathematics.target_note_app

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Run the same Dart merge logic on a scheduled wake-up. All lifecycle
 * ownership changes are serialized on the Android main thread. */
class NotebookJob : JobService() {
    companion object {
        private const val id=20751
        private var active: NotebookJob?=null
        private var foreground: MethodChannel?=null
        private val waiters=mutableListOf<MethodChannel.Result>()
        fun attach(channel:MethodChannel) { foreground=channel }
        fun detach(channel:MethodChannel) { if(foreground===channel)foreground=null }
        fun whenFree(result:MethodChannel.Result){
            if(active?.engine==null)result.success(null) else waiters.add(result)
        }
        fun schedule(context:Context, enabled:Boolean){
            val scheduler=context.getSystemService(JobScheduler::class.java)
            if(!enabled){scheduler.cancel(id);return}
            if(scheduler.getPendingJob(id)!=null)return
            val job=JobInfo.Builder(id,ComponentName(context,NotebookJob::class.java))
                .setPeriodic(15*60*1000L).setPersisted(true).build()
            check(scheduler.schedule(job)==JobScheduler.RESULT_SUCCESS)
        }
    }
    private var engine:FlutterEngine?=null
    private val handler=Handler(Looper.getMainLooper())
    private val worker=Executors.newSingleThreadExecutor()
    private var params:JobParameters?=null
    private val timeout=Runnable { finish(true) }

    override fun onStartJob(p:JobParameters):Boolean{
        if(active!=null || !File(filesDir,"TargetNoteV2/auto-sync.json").isFile) return false
        params=p
        active=this
        handler.postDelayed(timeout,60000L)
        val ui=foreground
        if(ui!=null){
            ui.invokeMethod("syncWake",null,object:MethodChannel.Result{
                override fun success(result:Any?){ finish(result!=true) }
                override fun error(code:String,msg:String?,details:Any?){finish(true)}
                override fun notImplemented(){finish(true)}
            })
        }else{
            try{
                val session=FlutterEngine(applicationContext)
                engine=session
                MethodChannel(session.dartExecutor.binaryMessenger,"target_note/platform_files").setMethodCallHandler { call,result ->
                    when(call.method){
                        "getDocumentsPath" -> result.success(filesDir.absolutePath)
                        "getOcrKey" -> result.success("")
                        "syncDone" -> { result.success(null);handler.post { finish(call.argument<Boolean>("retry")==true) } }
                        "listSyncFiles","statSyncFolder","readSyncFile","writeSyncFile","backupNotebook","backupUsage" ->
                            worker.execute {
                                try{
                                    val value=when(call.method){
                                        "backupNotebook" -> {DeviceBackups.save(this,requireNotNull(call.argument<String>("id")),requireNotNull(call.argument<String>("hash")));null}
                                        "backupUsage" -> DeviceBackups.usage(this)
                                        else -> SyncDocuments(contentResolver).handle(call)
                                    }
                                    handler.post{if(engine===session)result.success(value)}
                                }catch(e:Exception){handler.post{if(engine===session)result.error("provider","Storage unavailable",null)}}
                            }
                        else -> result.notImplemented()
                    }
                }
                session.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(
                    FlutterInjector.instance().flutterLoader().findAppBundlePath(),"syncWake"))
            }catch(e:Exception){ handler.post{finish(true)} }
        }
        return true
    }
    private fun finish(retry:Boolean, stopped:Boolean=false){
        val p=params?:return
        params=null
        handler.removeCallbacks(timeout)
        engine?.destroy()
        engine=null
        if(active===this)active=null
        waiters.forEach { it.success(null) }
        waiters.clear()
        if(!stopped)jobFinished(p,retry)
    }
    override fun onStopJob(p:JobParameters):Boolean {finish(true,true);return true}
    override fun onDestroy(){finish(true,true);worker.shutdown();super.onDestroy()}
}
