package tech.sailstudio.gpx_nav

import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Receives GPX files the OS hands us - tapping a .gpx in Files, an email
 * attachment, a share sheet - and passes their contents to Dart.
 *
 * A cold start reaches [configureFlutterEngine] long before Dart is listening,
 * so the file waits in [pendingGpx] until Dart asks for it. Once the app is
 * running, [onNewIntent] can push it straight down the channel instead.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pendingGpx: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeInitialGpx" -> result.success(pendingGpx.also { pendingGpx = null })
                    else -> result.notImplemented()
                }
            }
        }

        pendingGpx = readGpx(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)

        val gpx = readGpx(intent) ?: return
        val sink = channel
        if (sink == null) pendingGpx = gpx else sink.invokeMethod("gpxOpened", gpx)
    }

    private fun readGpx(intent: Intent?): String? {
        val uri: Uri? = when (intent?.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> intent.getParcelableExtra(Intent.EXTRA_STREAM)
            else -> null
        }
        if (uri == null) return null

        return try {
            contentResolver.openInputStream(uri)?.use { it.reader().readText() }
        } catch (e: Exception) {
            // A file we can't read is the same as no file as far as the UI is
            // concerned. Anything readable but malformed fails later, in the
            // parser, where the user gets told about it.
            null
        }
    }

    private companion object {
        const val CHANNEL = "tech.sailstudio.gpx_nav/incoming_gpx"
    }
}
