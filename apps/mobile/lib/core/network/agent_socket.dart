import 'dart:async';
import 'dart:io';

import 'agent_endpoint.dart';
import 'agent_protocol.dart';

// WebSocket.connect calls openUrl for its handshake. Disallow HTTP redirects
// before the first credential-bearing frame can leave this client.
class _DirectClient implements HttpClient {
  final HttpClient http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..findProxy = (_) => 'DIRECT';
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = await http.openUrl(method, url);
    request.followRedirects = false;
    return request;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class AgentSocket {
  WebSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  final _messages = StreamController<AgentMessage>.broadcast(sync: true);
  final _errors = StreamController<Object>.broadcast();
  final _disconnects = StreamController<void>.broadcast();
  bool _disposed = false;
  bool _intentionalClose = false;

  Stream<AgentMessage> get messages => _messages.stream;
  Stream<Object> get errors => _errors.stream;
  Stream<void> get disconnects => _disconnects.stream;
  bool get isConnected => _socket?.readyState == WebSocket.open;

  Future<void> connect(AgentEndpoint endpoint) async {
    if (_disposed) throw StateError('Socket has been disposed.');
    await disconnect();
    _intentionalClose = false;
    final client = _DirectClient();
    try {
      final socket = await WebSocket.connect(
        endpoint.webSocketUri.toString(),
        customClient: client,
        compression: CompressionOptions.compressionOff,
      ).timeout(const Duration(seconds: 12));
      socket.pingInterval = const Duration(seconds: 6);
      if (_disposed) {
        await socket.close(WebSocketStatus.normalClosure);
        return;
      }
      _socket = socket;
      _subscription = socket.listen(
        (dynamic event) {
          if (event is! String) {
            _errors.add(
              const FormatException('Binary agent messages are not supported.'),
            );
            socket.close(
              WebSocketStatus.unsupportedData,
              'Text messages required',
            );
            return;
          }
          try {
            _messages.add(AgentMessage.decode(event));
          } catch (error) {
            _errors.add(error);
            socket.close(
              WebSocketStatus.invalidFramePayloadData,
              'Invalid agent message',
            );
          }
        },
        onError: (Object error) => _errors.add(error),
        onDone: () {
          _socket = null;
          if (!_intentionalClose && !_disposed) _disconnects.add(null);
        },
        cancelOnError: false,
      );
    } finally {
      client.http.close(force: _socket == null);
    }
  }

  void send(AgentMessage message) {
    final socket = _socket;
    if (socket == null || socket.readyState != WebSocket.open) {
      throw StateError('Agent is not connected.');
    }
    socket.add(message.encode());
  }

  Future<void> disconnect() async {
    _intentionalClose = true;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) await subscription.cancel();
    final socket = _socket;
    _socket = null;
    if (socket != null) unawaited(socket.close(WebSocketStatus.normalClosure));
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await disconnect();
    await _messages.close();
    await _errors.close();
    await _disconnects.close();
  }
}
