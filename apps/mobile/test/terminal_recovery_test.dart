import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocketpilot/core/network/agent_controller.dart';
import 'package:pocketpilot/core/network/agent_endpoint.dart';
import 'package:pocketpilot/core/network/agent_protocol.dart';
import 'package:pocketpilot/core/network/agent_socket.dart';
import 'package:pocketpilot/features/terminal/terminal_screen.dart';
import 'package:xterm_plus/xterm_plus.dart';

class _Wire extends AgentSocket {
  bool compact = false;
  final frames = StreamController<AgentMessage>.broadcast();
  final sent = <AgentMessage>[];
  bool open = false;
  @override
  Stream<AgentMessage> get messages => frames.stream;
  @override
  bool get isConnected => open;
  @override
  Future<void> connect(AgentEndpoint endpoint) async {
    open = true;
  }

  @override
  Future<void> disconnect() async {
    open = false;
  }

  @override
  Future<void> dispose() async {
    await frames.close();
    await super.dispose();
  }

  @override
  void send(AgentMessage message) {
    sent.add(message);
    if (message.type == 'auth.authenticate') {
      frames.add(
        AgentMessage(
          type: 'auth.success',
          requestId: message.requestId,
          payload: {
            'token': 'test',
            'deviceId': 'phone',
            if (compact) 'compactReplay': true,
          },
        ),
      );
    }
  }

  AgentMessage get attach => sent.lastWhere((m) => m.type == 'session.attach');
  void attached(int oldest, int latest, {bool truncated = false, String? id}) {
    frames.add(
      AgentMessage(
        type: 'session.attached',
        requestId: id ?? attach.requestId,
        sessionId: 's',
        payload: {
          'oldestSeq': oldest,
          'latestSeq': latest,
          'truncated': truncated,
        },
      ),
    );
  }

  void output(int seq, String text) {
    frames.add(
      AgentMessage(
        type: 'terminal.output',
        requestId: 'chunk-$seq',
        sessionId: 's',
        payload: {'seq': seq, 'data': text},
      ),
    );
  }
}

Future<AgentController> _setup(_Wire socket) async {
  FlutterSecureStorage.setMockInitialValues({});
  final controller = AgentController(socket: socket);
  await controller.pair(
    origin: 'https://machine.tailnet.ts.net',
    pairingCode: 'a' * 32,
    deviceName: 'Phone',
  );
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'jump skips only the advertised backlog and preserves newer output',
    () async {
      final wire = _Wire();
      final controller = await _setup(wire);
      final seen = <TerminalChunk>[];
      final sub = controller.terminalChunks.listen(seen.add);
      controller.resizeTerminal(40, 14);
      controller.attachSession('s');
      expect(wire.attach.payload.containsKey('compactReplay'), isFalse);
      final oldId = wire.attach.requestId;
      wire.attached(100, 4200, truncated: true);
      wire.output(100, 'old');
      await Future<void>.delayed(Duration.zero);
      expect(controller.replaying, isTrue);
      controller.jumpToLive();
      expect(wire.attach.payload['afterSeq'], 4200);
      expect(wire.attach.sessionId, 's');
      wire.attached(100, 4200, truncated: true, id: oldId);
      wire.output(101, 'stale');
      wire.attached(109, 4201);
      wire.output(4201, 'in flight');
      wire.output(4201, 'duplicate');
      wire.output(4202, 'live');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(seen.map((c) => c.data), ['\x1bc', 'old', 'in flight', 'live']);
      expect(seen[2].lastReplay, isTrue);
      expect(seen.last.replayed, isFalse);
      expect(controller.replaying, isFalse);
      expect(controller.replayTruncated, isFalse);
      expect(wire.sent.where((m) => m.type == 'terminal.resize').last.payload, {
        'cols': 40,
        'rows': 14,
      });
      expect(
        wire.sent.where(
          (m) => m.type == 'terminal.input' || m.type == 'session.close',
        ),
        isEmpty,
      );
      await sub.cancel();
      controller.dispose();
    },
  );

  testWidgets(
    'truncated replay follows the tail, clears its notice and accepts live ANSI',
    (tester) async {
      final wire = _Wire();
      final controller = await _setup(wire);
      final time = DateTime.now();
      final session = AgentSession(
        id: 's',
        name: 'Test',
        shell: 'powershell',
        cwd: '.',
        state: 'running',
        pid: 1,
        exitCode: null,
        createdAt: time,
        updatedAt: time,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TerminalScreen(controller: controller, session: session),
        ),
      );
      await tester.pump();
      wire.attached(500, 4595, truncated: true);
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Restoring recent'), findsOneWidget);
      final replayView = tester.widget<TerminalView>(find.byType(TerminalView));
      int writes = 0;
      void countWrites() {
        writes++;
      }

      replayView.terminal.addListener(countWrites);
      for (int i = 500; i <= 4595; i++) {
        wire.output(i, '\x1b[32mLine $i\x1b[0m\r\n');
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      replayView.terminal.removeListener(countWrites);
      expect(writes, lessThan(20));
      expect(replayView.terminal.buffer.getText(), contains('Line 4595'));
      expect(find.textContaining('Recent output restored'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('Older lines expired'), findsNothing);
      final view = tester.widget<TerminalView>(find.byType(TerminalView));
      final scroll = view.scrollController!;
      expect(scroll.offset, closeTo(scroll.position.maxScrollExtent, 1));
      scroll.jumpTo(0);
      await tester.pump();
      await tester.tap(find.byTooltip('Jump to live output'));
      await tester.pump();
      expect(wire.attach.payload['afterSeq'], 4595);
      wire.attached(500, 4595);
      wire.output(4596, '\x1b[36mCURRENT\x1b[0m');
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(view.terminal.buffer.getText(), contains('CURRENT'));
      expect(find.textContaining('Live #4596'), findsOneWidget);
      expect(find.textContaining('Older lines expired'), findsNothing);
      expect(scroll.offset, closeTo(scroll.position.maxScrollExtent, 1));
      expect(wire.sent.where((m) => m.type == 'terminal.input'), isEmpty);
      await tester.tap(find.text('PgUp'));
      await tester.tap(find.text('PgDn'));
      expect(
        wire.sent
            .where((m) => m.type == 'terminal.input')
            .map((m) => m.payload['data']),
        ['\x1b[5~', '\x1b[6~'],
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      controller.dispose();
    },
  );

  testWidgets(
    'warm return resumes the last rendered screen and draft sends once',
    (tester) async {
      final wire = _Wire()..compact = true;
      final controller = await _setup(wire);
      final time = DateTime.now();
      final session = AgentSession(
        id: 's',
        name: 'Work',
        shell: 'powershell',
        cwd: '.',
        state: 'running',
        pid: 3,
        exitCode: null,
        createdAt: time,
        updatedAt: time,
      );
      Widget page() => MaterialApp(
        home: TerminalScreen(controller: controller, session: session),
      );
      await tester.pumpWidget(page());
      await tester.pump();
      expect(wire.attach.payload, {'afterSeq': 0, 'compactReplay': true});
      wire.attached(1, 4096);
      wire.output(4096, 'saved screen\r\n');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final original = tester
          .widget<TerminalView>(find.byType(TerminalView))
          .terminal;
      await tester.pumpWidget(const SizedBox.shrink());
      expect(controller.takeScreen('different'), isNull);
      await tester.pumpWidget(page());
      await tester.pump();
      expect(wire.attach.payload['afterSeq'], 4096);
      final resumed = tester
          .widget<TerminalView>(find.byType(TerminalView))
          .terminal;
      expect(resumed, same(original));
      expect(resumed.buffer.getText(), contains('saved screen'));
      wire.attached(1, 4097);
      wire.output(4097, 'new output');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(resumed.buffer.getText(), contains('new output'));
      await tester.tap(find.text('Draft'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final field = find.byType(TextField);
      await tester.enterText(field, 'never\rsubmit');
      await tester.tap(find.text('Send text'));
      await tester.pump();
      expect(find.text('Use one line without control characters.'), findsOneWidget);
      await tester.enterText(field, 'hello world');
      expect(wire.sent.where((m) => m.type == 'terminal.input'), isEmpty);
      await tester.tap(find.text('Send text'));
      await tester.pump();
      expect(
        wire.sent.where((m) => m.type == 'terminal.input').single.payload,
        {'data': 'hello world'},
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox.shrink());
      await controller.disconnect();
      expect(controller.takeScreen('s'), isNull);
      controller.dispose();
    },
  );
}
