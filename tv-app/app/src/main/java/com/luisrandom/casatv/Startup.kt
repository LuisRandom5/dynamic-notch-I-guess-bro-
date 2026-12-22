package com.luisrandom.casatv

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent

/** Al prender la tele o actualizar la app */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!Store(context).isSignedIn) return
        WatchdogJob.schedule(context)
        WatcherService.start(context)
    }
}

/** Si la tele cierra el servicio (limpiadores de memoria del fabricante), lo vuelve a abrir en máximo 15 minutos */
class WatchdogJob : JobService() {
    override fun onStartJob(params: JobParameters?): Boolean {
        if (Store(this).isSignedIn) WatcherService.start(this)
        return false
    }

    override fun onStopJob(params: JobParameters?) = false

    companion object {
        fun schedule(context: Context) {
            context.getSystemService(JobScheduler::class.java).schedule(
                JobInfo.Builder(1, ComponentName(context, WatchdogJob::class.java))
                    .setPeriodic(15 * 60 * 1000L).setPersisted(true).build())
        }
    }
}
