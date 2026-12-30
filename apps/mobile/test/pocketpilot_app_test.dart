import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocketpilot/main.dart';

void main() {
  testWidgets('starts PocketPilot with the dark developer-workspace theme', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const PocketPilotApp());
    await tester.pumpAndSettle();
    expect(find.byType(PocketPilotApp), findsOneWidget);
    expect(find.text('PocketPilot'), findsOneWidget);
    expect(Theme.of(tester.element(find.text('PocketPilot'))).brightness, Brightness.dark);
  });
}
