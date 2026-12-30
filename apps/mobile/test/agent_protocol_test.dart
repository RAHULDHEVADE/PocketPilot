import 'package:flutter_test/flutter_test.dart';
import 'package:pocketpilot/core/network/agent_protocol.dart';

void main() {
  group('AgentMessage', () {
    test('encodes the versioned envelope and optional session identifier', () {
      const message = AgentMessage(
        type: 'terminal.input',
        requestId: 'request-1',
        sessionId: 'session-1',
        payload: {'data': 'hello\r'},
      );
      final decoded = AgentMessage.decode(message.encode());
      expect(decoded.type, 'terminal.input');
      expect(decoded.requestId, 'request-1');
      expect(decoded.sessionId, 'session-1');
      expect(decoded.payload['data'], 'hello\r');
    });

    test('rejects unsupported versions and malformed envelopes', () {
      expect(() => AgentMessage.decode('{"version":2}'), throwsFormatException);
      expect(
        () => AgentMessage.decode(
          '{"version":1,"type":3,"requestId":"x","payload":{}}',
        ),
        throwsFormatException,
      );
      expect(
        () => AgentMessage.decode(
          '{"version":1,"type":"agent.ping","requestId":"x","payload":[],"sessionId":7}',
        ),
        throwsFormatException,
      );
      expect(() => AgentMessage.decode('not json'), throwsFormatException);
    });
  });

  group('AgentSession', () {
    test('parses millisecond timestamps and session lifecycle fields', () {
      final session = AgentSession.fromJson({
        'id': 'session-id',
        'name': 'Build',
        'shell': 'powershell',
        'cwd': 'workspace',
        'pid': 4120,
        'state': 'running',
        'createdAt': 1700000000000,
        'updatedAt': 1700000001000,
        'exitCode': null,
      });
      expect(session.id, 'session-id');
      expect(session.pid, 4120);
      expect(session.isRunning, isTrue);
      expect(session.createdAt.millisecondsSinceEpoch, 1700000000000);
    });

    test('rejects unknown states and invalid timestamps', () {
      final invalid = {
        'id': 'id',
        'name': 'name',
        'shell': 'cmd',
        'cwd': '',
        'state': 'sleeping',
        'createdAt': 1,
        'updatedAt': 2,
      };
      expect(() => AgentSession.fromJson(invalid), throwsFormatException);
      invalid['state'] = 'running';
      invalid['createdAt'] = 'yesterday';
      expect(() => AgentSession.fromJson(invalid), throwsFormatException);
    });
  });
}
