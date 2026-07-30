import 'package:flutter/services.dart';

/// GPX files handed to us by the OS - tapping a .gpx in Files, an email
/// attachment, the share sheet. The native side reads the file and sends the
/// XML across; see MainActivity.kt.
///
/// Android only for now: other platforms simply never deliver anything.
class IncomingGpx {
  static const _channel =
      MethodChannel('tech.sailstudio.gpx_nav/incoming_gpx');

  /// The file the app was launched with, if any. Returns it once - a second
  /// call gets null, so a hot restart doesn't reload the same route.
  static Future<String?> takeLaunchFile() async {
    try {
      return await _channel.invokeMethod<String>('takeInitialGpx');
    } on MissingPluginException {
      return null; // platform doesn't implement the channel
    }
  }

  /// Files opened while the app is already running.
  static void listen(void Function(String gpxXml) onFile) {
    _channel.setMethodCallHandler((call) async {
      final xml = call.arguments;
      if (call.method == 'gpxOpened' && xml is String) onFile(xml);
    });
  }
}
