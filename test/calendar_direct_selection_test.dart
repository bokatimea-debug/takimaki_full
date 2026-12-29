import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:takimaki_full/screens/work_calendar_screen.dart';
import 'package:takimaki_full/services/availability_store.dart';
import 'package:takimaki_full/theme.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> showCalendar(WidgetTester tester, String role, void Function(Object?) onOrder) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      theme: takimakiTheme(),
      home: const Scaffold(),
      routes: {
        '/calendar': (_) => const WorkCalendarScreen(),
        '/customer/search': (context) {
          onOrder(ModalRoute.of(context)?.settings.arguments);
          return const Scaffold(body: Text('Rendelési űrlap'));
        },
      },
    ));
    nav.currentState!.pushNamed('/calendar', arguments: role);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, int day) async {
    await tester.tap(find.byKey(ValueKey('month-day-$day')));
    await tester.pumpAndSettle();
  }

  testWidgets('customer directly selects and deselects dates without a mode switch', (tester) async {
    Object? args;
    await showCalendar(tester, 'customer', (value) => args = value);
    expect(find.text('Több nap kijelölése'), findsNothing);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('calendar-create-order'))).onPressed, isNull);
    await tester.tap(find.byTooltip('Következő hónap'));
    await tester.pumpAndSettle();
    await choose(tester, 1);
    await choose(tester, 3);
    await choose(tester, 3);
    await choose(tester, 5);
    expect(find.text('2 kijelölt nap'), findsOneWidget);
    final button = find.byKey(const ValueKey('calendar-create-order'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    final selected = (args as Map)['selected_days'] as List<DateTime>;
    final now = DateTime.now();
    expect(selected, [DateTime(now.year, now.month + 1, 1), DateTime(now.year, now.month + 1, 5)]);
  });

  testWidgets('provider can close two directly selected dates', (tester) async {
    await showCalendar(tester, 'provider', (_) {});
    await tester.tap(find.byTooltip('Következő hónap'));
    await tester.pumpAndSettle();
    await choose(tester, 2);
    await choose(tester, 4);
    expect(find.text('2 kijelölt nap'), findsOneWidget);
    final action = find.text('Nem vagyok elérhető');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    expect(AvailabilityStore.read(prefs), {
      AvailabilityStore.dayKey(DateTime(now.year, now.month + 1, 2)): 'closed',
      AvailabilityStore.dayKey(DateTime(now.year, now.month + 1, 4)): 'closed',
    });
  });
}
