import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:takimaki_full/screens/customer_search_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('expressz rendelés uses the approved customer-facing name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      const MaterialApp(home: CustomerSearchScreen(startAsSos: true)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Expressz rendelés'), findsWidgets);
    expect(
      find.text('A 72 órán belül kezdődő munkák kiemelten jelennek meg.'),
      findsOneWidget,
    );
    expect(find.text('SOS segítség'), findsNothing);
    final fee = find.byKey(const ValueKey('express-fee'));
    await tester.scrollUntilVisible(fee, 150, scrollable: find.byType(Scrollable).first);
    await tester.enterText(fee, '15000');
    expect(find.text('15000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
