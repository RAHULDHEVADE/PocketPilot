import 'package:flutter_test/flutter_test.dart';
import 'package:pocketpilot/core/network/agent_endpoint.dart';

void main() {
  group('AgentEndpoint', () {
    test(
      'converts the approved HTTPS origin to the fixed secure WebSocket path',
      () {
        final endpoint = AgentEndpoint.parse('https://machine.tailnet.ts.net');
        expect(endpoint.origin.toString(), 'https://machine.tailnet.ts.net');
        expect(
          endpoint.webSocketUri.toString(),
          'wss://machine.tailnet.ts.net/ws',
        );
      },
    );

    test('accepts a trailing slash but never preserves an alternate path', () {
      final endpoint = AgentEndpoint.parse('https://machine.tailnet.ts.net/');
      expect(endpoint.webSocketUri.path, '/ws');
    });

    test('rejects insecure, alternate-host and malformed origins', () {
      for (final value in [
        'http://machine.tailnet.ts.net',
        'https://example.com',
        'https://machine.tailnet.ts.net.evil.example',
        'https://user@machine.tailnet.ts.net',
        'https://machine.tailnet.ts.net:8443',
        'https://machine.tailnet.ts.net/other',
        'https://machine.tailnet.ts.net/?token=secret',
        'https://machine.tailnet.ts.net/#fragment',
        'not a URL',
      ]) {
        expect(
          () => AgentEndpoint.parse(value),
          throwsFormatException,
          reason: value,
        );
      }
    });
  });
}
