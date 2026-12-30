import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocketpilot/core/network/agent_controller.dart';
import 'package:pocketpilot/core/network/agent_socket.dart';
import 'package:pocketpilot/features/connection/connection_screen.dart';
import 'package:pocketpilot/features/dashboard/dashboard_screen.dart';
import 'package:pocketpilot/features/terminal/terminal_screen.dart';
import 'package:xterm_plus/xterm_plus.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'OnePlus to Windows over Serve, interactive PowerShell, replay and close',
    (tester) async {
      const endpoint = String.fromEnvironment('PILOT_ENDPOINT');
      const code = String.fromEnvironment('PILOT_CODE');
      expect(endpoint.startsWith('https://'), isTrue);
      final socket = AgentSocket();
      final pilot = AgentController(socket: socket);
      var output = '';
      final chunks = pilot.terminalChunks.listen((event) {
        output += event.data;
      });
      addTearDown(() async {
        await chunks.cancel();
        await pilot.forgetDevice();
        pilot.dispose();
      });
      Future<void> until(String label, bool Function() done) async {
        for (var i = 0; i < 350; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (done()) return;
        }
        fail(
          "$label timed out. Client status: ${pilot.error ?? 'no error reported'}",
        );
      }

      await tester.pumpWidget(
        MaterialApp(home: ConnectionScreen(controller: pilot)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, endpoint);
      await tester.enterText(find.byType(TextField).at(1), code);
      await tester.ensureVisible(find.text('Pair and connect'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pair and connect'));
      await until('Pairing', () => pilot.isConnected);
      pilot.createSession(name: 'OnePlus PowerShell', shell: 'powershell');
      await until('PowerShell startup', () => pilot.sessions.isNotEmpty);
      final original = pilot.sessions.single;
      expect(original.pid, greaterThan(0));
      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(
            controller: pilot,
            onOpenSession: (_) {},
            onCreateSession: () {},
            onSettings: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('OnePlus PowerShell'), findsOneWidget);
      await tester.pumpWidget(
        MaterialApp(
          home: TerminalScreen(controller: pilot, session: original),
        ),
      );
      await until('Terminal attachment', () => pilot.attached);
      await until('PowerShell prompt', () => output.contains('PS '));
      final view = tester.widget<TerminalView>(find.byType(TerminalView));
      view.terminal.onOutput!(
        "Write-Output ('PILOT_' + (21*2)); "
        r"$answer=Read-Host ('Reply'+'Now'); Write-Output ('OK_'+$answer+'_'+$PID)",
      );
      await tester.tap(find.text('↵'));
      await until(
        'Real command and prompt',
        () => output.contains('PILOT_42') && output.contains('ReplyNow'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await pilot.disconnect();
      expect(pilot.isConnected, isFalse);
      final saved = AgentController();
      await saved.initialize();
      expect(saved.hasSavedCredentials, isTrue);
      await saved.connectSaved();
      await until('Restored session list', () => saved.sessions.isNotEmpty);
      expect(saved.sessions.single.id, original.id);
      expect(saved.sessions.single.pid, original.pid);
      var transcript = '';
      final second = saved.terminalChunks.listen((event) {
        transcript += event.data;
      });
      saved.attachSession(original.id);
      await until(
        'Replay after disconnect',
        () => transcript.contains('PILOT_42'),
      );
      saved.sendTerminalInput('mobile\r');
      await until(
        'Pending prompt resumed',
        () => transcript.contains('OK_mobile_${original.pid}'),
      );
      saved.sendTerminalInput("Write-Output ('AFTER_' + (17*5))\r");
      await until('Second command', () => transcript.contains('AFTER_85'));
      saved.sendTerminalInput('codex --version\r');
      await until('Codex CLI version', () => transcript.contains('codex-cli '));
      saved.closeSession(original.id);
      await until(
        'Closed session',
        () => saved.sessions.single.state == 'exited',
      );
      await second.cancel();
      await saved.forgetDevice();
      saved.dispose();
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
