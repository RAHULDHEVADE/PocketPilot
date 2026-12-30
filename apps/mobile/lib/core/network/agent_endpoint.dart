import 'package:flutter/foundation.dart';

class AgentEndpoint {
  const AgentEndpoint._(this.origin, this.webSocketUri);
  final Uri origin;
  final Uri webSocketUri;

  static AgentEndpoint parse(String value) {
    final text = value.trim();
    if (kDebugMode &&
        const bool.fromEnvironment('PILOT_USB_TEST') &&
        text == 'http://127.0.0.1:7722') {
      return AgentEndpoint._(
        Uri.parse(text),
        Uri.parse('ws://127.0.0.1:7722/ws'),
      );
    }
    final domain = RegExp(
      r'^https://([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.ts\.net)/?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (domain == null) {
      throw const FormatException(
        'Enter the HTTPS address shown by Tailscale Serve on your laptop.',
      );
    }
    final host = domain.group(1)!.toLowerCase();
    return AgentEndpoint._(
      Uri.https(host),
      Uri(scheme: 'wss', host: host, path: '/ws'),
    );
  }
}
