package gallery.variable.lyrebird.lyrebird_android

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "lyrebird/playback_service"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        requestNotificationPermissionIfNeeded()
                        val title = call.argument<String>("title") ?: getString(R.string.app_name)
                        val subtitle = call.argument<String>("subtitle") ?: ""
                        val intent = Intent(this, LyrebirdPlaybackService::class.java).apply {
                            action = LyrebirdPlaybackService.ACTION_START
                            putExtra(LyrebirdPlaybackService.EXTRA_TITLE, title)
                            putExtra(LyrebirdPlaybackService.EXTRA_SUBTITLE, subtitle)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(null)
                    }
                    "stop" -> {
                        val intent = Intent(this, LyrebirdPlaybackService::class.java).apply {
                            action = LyrebirdPlaybackService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        if (isFinishing) {
            LyrebirdPlaybackService.stopAudioSafely()
            stopService(Intent(this, LyrebirdPlaybackService::class.java))
        }
        super.onDestroy()
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1002)
            }
        }
    }
}
