package studio.luma.breath.audio

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.ServiceInfo
import android.os.Binder
import android.os.Build
import android.os.IBinder

/** Keeps the user-approved MediaProjection session in a declared foreground-service state. */
class AudioProjectionService : Service() {
    private var foregroundReady = false
    private var foregroundFailed = false
    private val readinessCallbacks = mutableListOf<(Boolean) -> Unit>()
    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, "音频律动", NotificationManager.IMPORTANCE_LOW)
            )
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION") Notification.Builder(this)
        }.setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("光影动效正在响应音频")
            .setContentText("系统播放音频用于实时光影分析")
            .setOngoing(true)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            } else startForeground(NOTIFICATION_ID, notification)
            foregroundReady = true
        } catch (_: RuntimeException) {
            foregroundFailed = true
            stopSelf(startId)
        }
        readinessCallbacks.toList().also { readinessCallbacks.clear() }.forEach { it(foregroundReady) }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder = LocalBinder()

    inner class LocalBinder : Binder() {
        fun whenForegroundReady(callback: (Boolean) -> Unit) {
            when {
                foregroundReady -> callback(true)
                foregroundFailed -> callback(false)
                else -> readinessCallbacks += callback
            }
        }
    }

    companion object {
        private const val CHANNEL = "luma_audio_projection"
        private const val NOTIFICATION_ID = 8402

        fun startWhenReady(context: Context, onReady: () -> Unit, onError: (String) -> Unit) {
            val app = context.applicationContext
            val intent = Intent(app, AudioProjectionService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) app.startForegroundService(intent)
                else app.startService(intent)
            } catch (_: RuntimeException) {
                onError("无法启动屏幕共享前台服务")
                return
            }
            val connection = object : ServiceConnection {
                override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                    val binder = service as? AudioProjectionService.LocalBinder
                    if (binder == null) {
                        runCatching { app.unbindService(this) }
                        app.stopService(intent)
                        onError("屏幕共享服务初始化失败")
                    } else binder.whenForegroundReady { ready ->
                        runCatching { app.unbindService(this) }
                        if (ready) onReady() else {
                            app.stopService(intent)
                            onError("无法启动屏幕共享前台服务")
                        }
                    }
                }
                override fun onServiceDisconnected(name: ComponentName?) { onError("屏幕共享服务已断开") }
            }
            if (!app.bindService(intent, connection, Context.BIND_AUTO_CREATE)) {
                app.stopService(intent)
                onError("无法连接屏幕共享服务")
            }
        }

        fun stop(context: Context) { context.applicationContext.stopService(Intent(context, AudioProjectionService::class.java)) }
    }
}
