import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketpilot/core/network/agent_controller.dart';
import 'package:pocketpilot/features/connection/connection_screen.dart';

void main() {
  testWidgets(
    'shows secure pairing controls and the approved endpoint by default',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2500);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final controller = AgentController();
      await tester.pumpWidget(
        MaterialApp(home: ConnectionScreen(controller: controller)),
      );
      expect(find.text('PocketPilot'), findsOneWidget);
      expect(find.text('Your laptop. In your pocket.'), findsOneWidget);
      expect(find.text('https://machine.tailnet.ts.net'), findsOneWidget);
      expect(find.text('ONE-TIME PAIRING CODE'), findsOneWidget);
      expect(find.text('Pair and connect'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  testWidgets(
    'does not expose saved-token actions before credentials are initialized',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2500);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final controller = AgentController();
      await tester.pumpWidget(
        MaterialApp(home: ConnectionScreen(controller: controller)),
      );
      expect(find.text('Connect to laptop'), findsNothing);
      expect(find.text('Pair and connect'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );
}
