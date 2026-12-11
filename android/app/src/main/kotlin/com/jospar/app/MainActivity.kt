package com.jospar.app

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.ByteArrayOutputStream

object CallNativeBridge {
    var channel: MethodChannel? = null
    var pendingOpen = false
    var serviceResult: MethodChannel.Result? = null
}
class MainActivity : FlutterActivity() {
    private val engineKey = "jospar_call_engine"
    private var notificationPermissionResult: MethodChannel.Result? = null
    override fun provideFlutterEngine(context: Context): FlutterEngine? = FlutterEngineCache.getInstance().get(engineKey)
    override fun shouldDestroyEngineWithHost(): Boolean = !CallForegroundService.running
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        FlutterEngineCache.getInstance().put(engineKey, flutterEngine)
        IncomingCallBridge.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        PushNotifications.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            messenger,
            "jospar/video_note_preview",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).setMethodCallHandler { call, result ->
            val path = call.arguments as? String
            if (call.method != "thumbnail" || path == null) {
                result.notImplemented()
            } else {
                result.success(videoNoteThumbnail(path))
            }
        }
        val app = applicationContext
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jospar/call_lifecycle")
        CallNativeBridge.channel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestNotifications" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        if (notificationPermissionResult != null) {
                            result.error("permission_request_pending", "Запрос разрешения уже открыт", null)
                        } else {
                            notificationPermissionResult = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7182)
                        }
                    } else { result.success(true) }
                }
                "start" -> {
                    val camera = call.argument<Boolean>("camera") == true
                    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED ||
                        (camera && checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED)) {
                        result.error("permission_denied", "Разрешите микрофон и камеру", null)
                    } else {
                        try {
                            if (CallNativeBridge.serviceResult != null) {
                                result.error("service_start_pending", "Запуск сервиса уже выполняется", null)
                                return@setMethodCallHandler
                            }
                            CallNativeBridge.serviceResult = result
                            val service = Intent(app, CallForegroundService::class.java)
                                .putExtra("camera", camera)
                                .putExtra("screenShare", call.argument<Boolean>("screenShare") == true)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) app.startForegroundService(service) else app.startService(service)
                        } catch (error: Exception) {
                            CallNativeBridge.serviceResult = null
                            result.error("call_service_unavailable", "Не удалось включить фоновый режим звонка", null)
                        }
                    }
                }
                "stop" -> { app.stopService(Intent(app, CallForegroundService::class.java)); result.success(null) }
                "consumePendingOpen" -> { result.success(CallNativeBridge.pendingOpen); CallNativeBridge.pendingOpen = false }
                else -> result.notImplemented()
            }
        }
        if (intent?.action == IncomingCallBridge.ANSWER) { IncomingCallBridge.handleAnswer(this, intent.getStringExtra("id")); intent.action = null }
        if (intent?.action == CallForegroundService.ACTION_OPEN) CallNativeBridge.pendingOpen = true
    }
    private fun videoNoteThumbnail(path: String): ByteArray? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(path)
            val frame = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                retriever.getScaledFrameAtTime(120_000, MediaMetadataRetriever.OPTION_CLOSEST, 320, 320)
                    ?: retriever.getScaledFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST, 320, 320)
            } else {
                retriever.getFrameAtTime(120_000, MediaMetadataRetriever.OPTION_CLOSEST)
                    ?: retriever.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST)
            } ?: return null
            val scale = minOf(1.0, 320.0 / maxOf(frame.width, frame.height))
            val thumbnail = if (scale < 1.0) {
                Bitmap.createScaledBitmap(
                    frame,
                    (frame.width * scale).toInt().coerceAtLeast(1),
                    (frame.height * scale).toInt().coerceAtLeast(1),
                    true
                )
            } else {
                frame
            }
            ByteArrayOutputStream().use { output ->
                if (thumbnail.compress(Bitmap.CompressFormat.JPEG, 78, output)) output.toByteArray() else null
            }
        } catch (_: Exception) {
            null
        } finally {
            runCatching { retriever.release() }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7182) {
            notificationPermissionResult?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            notificationPermissionResult = null
        }
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        PushNotifications.handleIntent(intent)
        if (intent.action == IncomingCallBridge.ANSWER) { IncomingCallBridge.handleAnswer(this, intent.getStringExtra("id")); intent.action = null }
        if (intent.action == CallForegroundService.ACTION_OPEN) {
            CallNativeBridge.pendingOpen = true
            CallNativeBridge.channel?.invokeMethod("openCall", null)
        }
    }
    override fun onDestroy() {
        notificationPermissionResult?.success(false)
        notificationPermissionResult = null
        if (!CallForegroundService.running) {
            CallNativeBridge.channel = null
            FlutterEngineCache.getInstance().remove(engineKey)
        }
        super.onDestroy()
    }
}
