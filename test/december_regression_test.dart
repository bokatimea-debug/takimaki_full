import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:takimaki_full/services/local_marketplace_store.dart';
import 'package:takimaki_full/services/availability_store.dart';
import 'package:takimaki_full/services/pin_security.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Normal batch creates different requests without fee or express conversion', () async {
    final today = DateTime.now();
    final dates = [today.add(const Duration(hours: 40)), today.add(const Duration(days: 20))];
    final ids = await LocalMarketplaceStore.createRequests(
      service: 'Apartmantakarítás', address: 'Budapest', dates: dates,
      note: '', laundryAndIroning: false, durationMinutes: 120,
    );
    expect(ids.toSet(), hasLength(2));
    final orders = await LocalMarketplaceStore.customerOrders();
    expect(orders, hasLength(2));
    expect(orders.every((item) => item['is_sos'] != true && item['listed_price'] == null), isTrue);
    await LocalMarketplaceStore.updatePendingRequest(requestId: ids.first,
      service: 'Apartmantakarítás', address: 'Új cím', note: '',
      dateTime: today.add(const Duration(days: 5)), durationMinutes: 90,
      isExpress: false, listedPrice: null, serviceOptions: ['Helyszíni mosás'],
      areaSqm: 45, laundryAndIroning: true);
    expect((await LocalMarketplaceStore.customerOrders()).first['address'], 'Új cím');
    await LocalMarketplaceStore.deletePendingRequest(ids.first);
    expect(await LocalMarketplaceStore.customerOrders(), hasLength(1));
  });
  test('Multi-day overrides retain separate dates and check entire booking range', () async {
    final a = DateTime(2027, 1, 15), b = DateTime(2027, 1, 18);
    await AvailabilityStore.setDays([a,b], 'closed');
    final prefs = await SharedPreferences.getInstance();
    expect(AvailabilityStore.read(prefs).values, ['closed','closed']);
    await AvailabilityStore.setDays([b], '09:00–13:00');
    final data = AvailabilityStore.read(prefs);
    expect(data[AvailabilityStore.dayKey(a)], 'closed');
    expect(AvailabilityStore.contains(data[AvailabilityStore.dayKey(b)], '12:00', 60), isTrue);
    expect(AvailabilityStore.contains(data[AvailabilityStore.dayKey(b)], '12:30', 60), isFalse);
    await AvailabilityStore.setDays([a], null);
    expect(AvailabilityStore.read(prefs), hasLength(1));
  });
  test('PIN is only requested at login, including legacy orders mode', () {
    for (final mode in ['off', 'orders', 'always']) {
      expect(PinSecurity.requiresPrompt(mode), isFalse);
      expect(PinSecurity.requiresPrompt(mode, login: true), mode != 'off');
      expect(PinSecurity.requiresPrompt(mode, force: true), isTrue);
    }
  });
  test('PIN requires exactly six numeric digits', () {
    expect(PinSecurity.valid('123456'), isTrue);
    expect(PinSecurity.valid('12345'), isFalse);
    expect(PinSecurity.valid('abcdef'), isFalse);
  });
}
