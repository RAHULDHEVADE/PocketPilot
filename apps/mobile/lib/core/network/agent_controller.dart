import 'dart:async';
import 'dart:math';
import 'dart:convert';

import '../notifications/notification_bridge.dart';

import 'package:flutter/foundation.dart';
import 'package:xterm_plus/xterm_plus.dart' show Terminal;

import 'agent_endpoint.dart';
import 'agent_protocol.dart';
import 'agent_socket.dart';
import 'credential_store.dart';

class AgentController extends ChangeNotifier {
  AgentController({AgentSocket? socket, CredentialStore? credentials})
    : _socket = socket ?? AgentSocket(),
      _credentials = credentials ?? CredentialStore();

  final AgentSocket _socket;
  final CredentialStore _credentials;
  final Random _random = Random.secure();
  StreamSubscription<AgentMessage>? _messageSubscription;
  StreamSubscription<Object>? _errorSubscription;
  StreamSubscription<void>? _disconnectSubscription;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  Completer<void>? _authentication;
  final StreamController<TerminalChunk> _terminalChunks =
      StreamController<TerminalChunk>.broadcast(sync: true);
  final latencyMs = ValueNotifier<int?>(null);
  final _pingClock = Stopwatch();
  String? _pingId;
  bool _compactReplay = false;
  ({String id, Terminal terminal, int sequence})? _cachedScreen;
  AgentEndpoint? _endpoint;
  String? _token;
  String? _deviceId;
  String? _hostname;
  String? _activeSessionId;
  bool _disposed = false;
  bool _manualDisconnect = false;
  bool _connecting = false;
  bool _authenticated = false;
  bool _reconnecting = false;
  bool _autoReconnect = true;
  int _reconnectAttempt = 0;
  String? _error;
  List<AgentSession> _sessions = [];
  final _notifications = NotificationBridge();
  bool notifyExit = false, notifyConnection = false, highContrast = false;
  double fontSize = 13;
  String get origin => _endpoint?.origin.toString() ?? '';
  bool _attached = false;
  bool get attached => _attached && isConnected;
  int _cols = 80, _rows = 24;
  int _replayTo = 0;
  String? _attachRequest;
  bool _redrawOnAttach = false;
  Timer? _noticeTimer;
  Timer? _redrawTimer;
  bool get replaying => attached && _latestSequence < _replayTo;
  Future<void> savePreferences() async {
    notifyListeners();
    try {
      await _credentials.writePreferences(
        jsonEncode({
          'auto': _autoReconnect,
          'exit': notifyExit,
          'connection': notifyConnection,
          'contrast': highContrast,
          'size': fontSize,
        }),
      );
    } catch (_) {
      _error = 'Could not save preferences.';
      if (!_disposed) notifyListeners();
    }
  }

  void _alert(String body, bool enabled) {
    if (enabled) {
      unawaited(_notifications.notify(title: 'PocketPilot', body: body));
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  void resume() {
    if (isConnected) {
      _ping();
      if (_activeSessionId == null) requestSessionList();
    } else if (!_manualDisconnect &&
        !_connecting &&
        _autoReconnect &&
        hasSavedCredentials) {
      unawaited(connectSaved().catchError((_) {}));
    }
  }

  int _latestSequence = 0;
  bool _replayTruncated = false;

  bool get isConnected => _authenticated && _socket.isConnected;
  bool get isConnecting => _connecting;
  bool get isReconnecting => _reconnecting;
  bool get autoReconnect => _autoReconnect;
  bool get hasSavedCredentials => _token != null && _endpoint != null;
  String? get error => _error;
  String? get hostname => _hostname;
  String? get deviceId => _deviceId;
  String? get activeSessionId => _activeSessionId;
  List<AgentSession> get sessions => List.unmodifiable(_sessions);
  Stream<TerminalChunk> get terminalChunks => _terminalChunks.stream;
  int get latestSequence => _latestSequence;
  bool get replayTruncated => _replayTruncated;

  String _requestId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32)}';

  Future<void> initialize() async {
    try {
      final prefs = jsonDecode(await _credentials.preferences() ?? '{}');
      _autoReconnect = prefs['auto'] != false;
      notifyExit = prefs['exit'] == true;
      notifyConnection = prefs['connection'] == true;
      highContrast = prefs['contrast'] == true;
      fontSize = (prefs['size'] as num? ?? 13).clamp(10, 22).toDouble();
      final record = await _credentials.read();
      _token = record?.token;
      if (record != null) _endpoint = AgentEndpoint.parse(record.origin);
      if (_token == null || _endpoint == null) {
        _token = null;
        _endpoint = null;
      }
    } catch (_) {
      _token = null;
      _endpoint = null;
    }
    notifyListeners();
  }

  Future<void> pair({
    required String origin,
    required String pairingCode,
    required String deviceName,
  }) async {
    final endpoint = AgentEndpoint.parse(origin);
    if (!RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(pairingCode.trim()) ||
        deviceName.trim().isEmpty ||
        deviceName.trim().length > 64) {
      throw ArgumentError('Enter the pairing code and a device name.');
    }
    if (_connecting || isConnected) return;
    _cachedScreen = null;
    _sessions = [];
    _activeSessionId = null;
    _manualDisconnect = false;
    _token = null;
    _endpoint = endpoint;
    await _connectAndAuthenticate(
      pairingCode: pairingCode.trim(),
      deviceName: deviceName.trim(),
    );
  }

  Future<void> connectSaved() async {
    if (!hasSavedCredentials) {
      throw StateError('Pair this device before connecting.');
    }
    _manualDisconnect = false;
    await _connectAndAuthenticate(token: _token);
  }

  Future<void> _connectAndAuthenticate({
    String? token,
    String? pairingCode,
    String? deviceName,
  }) async {
    if (_disposed || _connecting || isConnected) return;
    _reconnectTimer?.cancel();
    _connecting = true;
    _compactReplay = false;
    _pingId = null;
    latencyMs.value = null;
    _reconnecting = token != null && _reconnectAttempt > 0;
    _error = null;
    _authentication = Completer<void>();
    notifyListeners();
    try {
      await _messageSubscription?.cancel();
      await _errorSubscription?.cancel();
      await _disconnectSubscription?.cancel();
      await _socket.connect(_endpoint!);
      if (_disposed || _manualDisconnect) {
        await _socket.disconnect();
        return;
      }
      _messageSubscription = _socket.messages.listen((m) {
        try {
          _handleMessage(m);
        } catch (_) {
          _error = 'Unexpected agent message.';
          notifyListeners();
        }
      });
      _errorSubscription = _socket.errors.listen((error) {
        _error = 'Connection error: $error';
        notifyListeners();
      });
      _disconnectSubscription = _socket.disconnects.listen((_) {
        _attached = false;
        _authenticated = false;
        if (_connecting) {
          if (_authentication?.isCompleted == false) {
            _authentication!.completeError(StateError('Connection closed'));
          }
          return;
        }
        _alert('Laptop disconnected', notifyConnection);
        _pingTimer?.cancel();
        _error = 'Connection to laptop was interrupted.';
        notifyListeners();
        _scheduleReconnect();
      });
      _socket.send(
        AgentMessage(
          type: 'auth.authenticate',
          requestId: _requestId(),
          payload: token != null
              ? {'token': token}
              : {'pairingCode': pairingCode, 'deviceName': deviceName},
        ),
      );
      await _authentication!.future.timeout(const Duration(seconds: 12));
      if (_disposed || _manualDisconnect) return;
      if (!_socket.isConnected) throw StateError('Disconnected');
      if (token == null) {
        if (_token == null) throw StateError('Missing device token');
        await _credentials.save(token: _token!, origin: origin);
      }
      if (_reconnecting) _alert('Laptop reconnected', notifyConnection);
      _authenticated = true;
      _connecting = false;
      _reconnecting = false;
      _reconnectAttempt = 0;
      _startPing();
      if (_activeSessionId != null) {
        _requestAttach(_latestSequence);
      } else {
        requestSessionList();
      }
      notifyListeners();
    } catch (error) {
      if (_disposed || _manualDisconnect) return;
      _connecting = false;
      _reconnecting = false;
      _authenticated = false;
      if (error is AgentProtocolException &&
          error.code == 'INVALID_CREDENTIALS') {
        _token = null;
        await _credentials.forget();
      }
      _error = error is AgentProtocolException
          ? error.message
          : 'Check Tailscale, laptop address and agent status.';
      await _socket.disconnect();
      notifyListeners();
      _scheduleReconnect();
      rethrow;
    }
  }

  void _handleMessage(AgentMessage message) {
    switch (message.type) {
      case 'auth.success':
        if (_authentication?.isCompleted != false) return;
        _compactReplay = message.payload['compactReplay'] == true;
        if (_deviceId != message.payload['deviceId']) _cachedScreen = null;
        _deviceId = message.payload['deviceId'] as String?;
        _hostname = message.payload['hostname'] as String?;
        final returnedToken = message.payload['token'];
        if (returnedToken is String &&
            returnedToken.isNotEmpty &&
            _endpoint != null) {
          _token = returnedToken;
        }
        if (_authentication != null && !_authentication!.isCompleted) {
          _authentication!.complete();
        }
        _error = null;
        notifyListeners();
        break;
      case 'auth.failure':
        _cachedScreen = null;
        final error = AgentProtocolException(
          message.payload['code'] as String? ?? 'AUTH_FAILED',
          message.payload['message'] as String? ?? 'Authentication failed.',
        );
        _authenticated = false;
        if (_authentication != null && !_authentication!.isCompleted) {
          _authentication!.completeError(error);
        }
        _error = error.toString();
        notifyListeners();
        break;
      case 'terminal.error':
        _alert('Terminal request failed', notifyExit);
        _error =
            '${message.payload['code'] ?? 'TERMINAL_ERROR'}: ${message.payload['message'] ?? 'Terminal error'}';
        notifyListeners();
        break;
      case 'session.list.result':
        final raw = message.payload['sessions'];
        if (raw is List) {
          _sessions = raw
              .whereType<Map<String, dynamic>>()
              .map(AgentSession.fromJson)
              .toList();
          notifyListeners();
        }
        break;
      case 'session.created':
        final raw = message.payload['session'];
        if (raw is Map<String, dynamic>) {
          _upsertSession(AgentSession.fromJson(raw));
        }
        break;
      case 'session.renamed':
        final raw = message.payload['session'];
        if (raw is Map<String, dynamic>) {
          _upsertSession(AgentSession.fromJson(raw));
        } else {
          requestSessionList();
        }
        break;
      case 'session.closed':
      case 'terminal.exit':
        if (message.sessionId == _cachedScreen?.id) _cachedScreen = null;
        if (message.sessionId == _activeSessionId) _attached = false;
        _alert('A terminal session ended', notifyExit);
        requestSessionList();
        notifyListeners();
        break;
      case 'session.attached':
        if (message.sessionId != _activeSessionId ||
            message.requestId != _attachRequest) {
          return;
        }
        _attachRequest = null;
        _attached = true;
        _replayTo = message.payload['latestSeq'] as int;
        final raw = message.payload['session'];
        final running =
            raw is! Map<String, dynamic> || raw['state'] == 'running';
        if (raw is Map<String, dynamic>) {
          _upsertSession(AgentSession.fromJson(raw));
        }
        _noticeTimer?.cancel();
        _replayTruncated = message.payload['truncated'] == true;
        final oldest = message.payload['oldestSeq'];
        if (_replayTruncated && oldest is int) {
          _latestSequence = oldest - 1;
          _terminalChunks.add(
            const TerminalChunk(sequence: 0, data: '\x1bc', replayed: true),
          );
        }
        if (running) {
          if (_redrawOnAttach || _replayTruncated) {
            _requestRedraw();
          } else {
            resizeTerminal(_cols, _rows);
          }
        }
        _redrawOnAttach = false;
        if (!replaying) _finishReplay();
        notifyListeners();
        break;
      case 'terminal.output':
        if (message.sessionId != _activeSessionId || !_attached) return;
        final sequence = message.payload['seq'];
        final data = message.payload['data'];
        if (sequence is num &&
            data is String &&
            sequence.toInt() > _latestSequence) {
          _latestSequence = sequence.toInt();
          _terminalChunks.add(
            TerminalChunk(
              sequence: _latestSequence,
              data: data,
              replayed: _latestSequence <= _replayTo,
              lastReplay: _latestSequence == _replayTo,
            ),
          );
          if (_latestSequence == _replayTo) {
            _finishReplay();
            notifyListeners();
          }
        }
        break;
      case 'agent.pong':
        if (message.requestId == _pingId) {
          _pingId = null;
          latencyMs.value = _pingClock.elapsedMilliseconds;
        }
        break;
      case 'agent.status':
        _hostname = message.payload['hostname'] as String? ?? _hostname;
        notifyListeners();
        break;
    }
  }

  void _upsertSession(AgentSession session) {
    final index = _sessions.indexWhere((item) => item.id == session.id);
    if (index < 0) {
      _sessions = [..._sessions, session];
    } else {
      final updated = [..._sessions];
      updated[index] = session;
      _sessions = updated;
    }
    notifyListeners();
  }

  void requestSessionList() => _send('session.list', const {});

  void createSession({
    required String name,
    required String shell,
    String? cwd,
  }) => _send('session.create', {
    'name': name.trim(),
    'shell': shell,
    if (cwd != null && cwd.trim().isNotEmpty) 'cwd': cwd.trim(),
  });

  void renameSession(String sessionId, String name) =>
      _send('session.rename', {'name': name.trim()}, sessionId: sessionId);
  void closeSession(String sessionId) {
    if (_cachedScreen?.id == sessionId) _cachedScreen = null;
    _send('session.close', const {}, sessionId: sessionId);
    if (_activeSessionId == sessionId) _activeSessionId = null;
  }

  // Only one detached emulator is retained, in memory, for this paired client.
  // A sequence is usable only together with the screen that consumed it.
  void cacheScreen(String id, Terminal terminal, int sequence) {
    if (_disposed ||
        _manualDisconnect ||
        _token == null ||
        id != _activeSessionId ||
        sequence <= 0) {
      return;
    }
    _cachedScreen = (id: id, terminal: terminal, sequence: sequence);
  }

  ({String id, Terminal terminal, int sequence})? takeScreen(String id) {
    final screen = _cachedScreen;
    if (screen?.id != id) return null;
    _cachedScreen = null;
    return screen;
  }

  void attachSession(String sessionId, {int afterSeq = 0}) {
    if (_activeSessionId != null && _activeSessionId != sessionId) {
      _send('session.detach', const {}, sessionId: _activeSessionId);
    }
    _activeSessionId = sessionId;
    _requestAttach(afterSeq);
    notifyListeners();
  }

  // Skip only the known replay backlog. Output produced while the request
  // travels to the agent still arrives after this sequence number.
  void jumpToLive() {
    if (!attached || _activeSessionId == null) return;
    _requestAttach(max(_latestSequence, _replayTo), redraw: true);
    notifyListeners();
  }

  void _requestAttach(int after, {bool redraw = false}) {
    _noticeTimer?.cancel();
    _attached = false;
    _latestSequence = _replayTo = after;
    _replayTruncated = false;
    _redrawOnAttach = redraw;
    _attachRequest = _requestId();
    _send(
      'session.attach',
      {'afterSeq': after, if (_compactReplay) 'compactReplay': true},
      sessionId: _activeSessionId,
      requestId: _attachRequest,
    );
  }

  void _finishReplay() {
    if (!_replayTruncated) return;
    _noticeTimer = Timer(const Duration(seconds: 5), () {
      _replayTruncated = false;
      notifyListeners();
    });
  }

  // A partial ANSI history can lack the original full-screen draw. Nudge
  // ConPTY by one column, then restore the current viewport without typing.
  void _requestRedraw() {
    final id = _activeSessionId;
    final width = _cols.clamp(20, 300);
    _redrawTimer?.cancel();
    _send('terminal.resize', {
      'cols': width == 300 ? 299 : width + 1,
      'rows': _rows.clamp(5, 120),
    }, sessionId: id);
    _redrawTimer = Timer(const Duration(milliseconds: 150), () {
      if (id == _activeSessionId && attached) resizeTerminal(_cols, _rows);
    });
  }

  void detachSession() {
    final id = _activeSessionId;
    _noticeTimer?.cancel();
    _attachRequest = null;
    if (_redrawTimer?.isActive == true) resizeTerminal(_cols, _rows);
    _redrawTimer?.cancel();
    if (id != null && isConnected) {
      _send('session.detach', const {}, sessionId: id);
    }
    _activeSessionId = null;
    _attached = false;
    if (isConnected) requestSessionList();
  }

  bool sendTerminalInput(String data) {
    final id = _activeSessionId;
    if (id != null &&
        attached &&
        data.isNotEmpty &&
        utf8.encode(data).length <= 16384) {
      return _send('terminal.input', {'data': data}, sessionId: id);
    }
    return false;
  }

  void resizeTerminal(int cols, int rows) {
    _cols = cols;
    _rows = rows;
    if (!attached) return;
    final id = _activeSessionId;
    if (id != null && isConnected) {
      _send('terminal.resize', {
        'cols': cols.clamp(20, 300),
        'rows': rows.clamp(5, 120),
      }, sessionId: id);
    }
  }

  bool _send(
    String type,
    Map<String, dynamic> payload, {
    String? sessionId,
    String? requestId,
  }) {
    if (!isConnected) return false;
    try {
      _socket.send(
        AgentMessage(
          type: type,
          requestId: requestId ?? _requestId(),
          sessionId: sessionId,
          payload: payload,
        ),
      );
      return true;
    } catch (error) {
      _error = error.toString();
      notifyListeners();
      return false;
    }
  }

  void _startPing() {
    _pingTimer?.cancel();
    _ping();
    _pingTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      _ping();
      if (_activeSessionId == null && timer.tick % 3 == 0) {
        requestSessionList();
      }
    });
  }

  void _ping() {
    _pingId = _requestId();
    _pingClock
      ..reset()
      ..start();
    _send('agent.ping', const {}, requestId: _pingId);
  }

  void _scheduleReconnect() {
    if (_disposed ||
        _manualDisconnect ||
        !_autoReconnect ||
        _token == null ||
        _endpoint == null) {
      return;
    }
    _reconnectTimer?.cancel();
    final delay = min(30, 1 << min(_reconnectAttempt, 5));
    _reconnectAttempt++;
    _reconnecting = true;
    notifyListeners();
    _reconnectTimer = Timer(Duration(seconds: delay), () async {
      if (_disposed || _manualDisconnect) return;
      try {
        await _connectAndAuthenticate(token: _token);
      } catch (_) {
        // A failed attempt schedules the next bounded retry.
      }
    });
  }

  void setAutoReconnect(bool enabled) {
    _autoReconnect = enabled;
    unawaited(savePreferences());
    if (!enabled) _reconnectTimer?.cancel();
    if (enabled && !isConnected) _scheduleReconnect();
    notifyListeners();
  }

  Future<void> disconnect() async {
    _cachedScreen = null;
    _pingId = null;
    latencyMs.value = null;
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    _authenticated = false;
    _connecting = false;
    _reconnecting = false;
    _activeSessionId = null;
    await _socket.disconnect();
    notifyListeners();
  }

  Future<void> forgetDevice() async {
    await disconnect();
    await _credentials.forget();
    _token = null;
    _endpoint = null;
    _deviceId = null;
    _hostname = null;
    _sessions = [];
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cachedScreen = null;
    latencyMs.dispose();
    _noticeTimer?.cancel();
    _redrawTimer?.cancel();
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    _messageSubscription?.cancel();
    _errorSubscription?.cancel();
    _disconnectSubscription?.cancel();
    _terminalChunks.close();
    _socket.dispose();
    super.dispose();
  }
}

class TerminalChunk {
  const TerminalChunk({
    required this.sequence,
    required this.data,
    this.replayed = false,
    this.lastReplay = false,
  });
  final bool lastReplay;
  final bool replayed;
  final int sequence;
  final String data;
}
