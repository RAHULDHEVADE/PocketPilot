import 'dart:convert';

class AgentMessage {
  final String type, requestId;
  final String? sessionId;
  final Map<String, dynamic> payload;
  const AgentMessage({
    required this.type,
    required this.requestId,
    this.sessionId,
    required this.payload,
  });
  String encode() => jsonEncode({
    'version': 1,
    'type': type,
    'requestId': requestId,
    if (sessionId != null) 'sessionId': sessionId,
    'payload': payload,
  });
  factory AgentMessage.decode(String frame) {
    if (frame.length > 2097152) throw const FormatException('Frame too large');
    final m = jsonDecode(frame);
    if (m is! Map<String, dynamic> ||
        m['version'] != 1 ||
        m['type'] is! String ||
        m['requestId'] is! String ||
        (m['sessionId'] != null && m['sessionId'] is! String) ||
        m['payload'] is! Map<String, dynamic>) {
      throw const FormatException('Invalid v1 message');
    }
    return AgentMessage(
      type: m['type'],
      requestId: m['requestId'],
      sessionId: m['sessionId'],
      payload: m['payload'],
    );
  }
}

class AgentSession {
  final String id, name, shell, cwd, state;
  final int? pid, exitCode;
  final DateTime createdAt, updatedAt;
  bool get isRunning => state == 'running';
  const AgentSession({
    required this.id,
    required this.name,
    required this.shell,
    required this.cwd,
    required this.state,
    required this.pid,
    required this.exitCode,
    required this.createdAt,
    required this.updatedAt,
  });
  factory AgentSession.fromJson(Map<String, dynamic> data) {
    if (!const ['running', 'lost', 'exited'].contains(data['state']) ||
        !const ['cmd', 'powershell'].contains(data['shell'])) {
      throw const FormatException('Invalid session state');
    }
    try {
      return AgentSession(
        id: data['id'],
        name: data['name'],
        shell: data['shell'],
        cwd: data['cwd'],
        state: data['state'],
        pid: data['pid'],
        exitCode: data['exitCode'],
        createdAt: DateTime.fromMillisecondsSinceEpoch(data['createdAt']),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(data['updatedAt']),
      );
    } catch (_) {
      throw const FormatException('Malformed session');
    }
  }
}

class AgentProtocolException implements Exception {
  final String code, message;
  const AgentProtocolException(this.code, this.message);
  @override
  String toString() => message;
}
