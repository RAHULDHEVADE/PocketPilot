import 'package:flutter/services.dart';

class NotificationBridge {
  static const MethodChannel _channel = MethodChannel(
    'dev.pocketpilot/notifications',
  );

  Future<bool> requestPermission() async {
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> notify({required String title, required String body}) async {
    try {
      await _channel.invokeMethod<void>('notify', {
        'title': title,
        'body': body,
      });
    } on PlatformException {
      // Notifications are optional and must not interrupt terminal work.
    } on MissingPluginException {
      // The native bridge may be unavailable on a test or unsupported device.
    }
  }
}
