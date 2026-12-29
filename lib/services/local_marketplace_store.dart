import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

import 'sanctions_store.dart';
import 'workflow_store.dart';
import 'firebase_backend.dart';
import 'availability_store.dart';

class LocalMarketplaceStore {
  static const requestsKey = 'provider_requests';
  static const offersKey = 'customer_offers';
  static const customerOrdersKey = 'customer_orders';
  static const providerOrdersKey = 'provider_orders';
  static const providerFirstAcceptedKey = 'provider_first_order_accepted';
  static const providerSubscriptionKey = 'provider_subscription_active';
  static const customerTrialStartedKey = 'customer_trial_started_at';
  static const customerSubscriptionKey = 'customer_subscription_active';

  static DateTime? responseDeadline(Map<String, dynamic> item) {
    if (item['is_sos'] == true) {
      return DateTime.tryParse(item['sos_expires_at']?.toString() ?? '');
    }
    final created = DateTime.tryParse(item['created_at']?.toString() ?? '');
    final date = item['date']?.toString() ?? '';
    final time = item['time']?.toString() ?? '';
    final workAt = DateTime.tryParse('${date}T$time:00');
    if (created == null && workAt == null) return null;
    final normalDeadline = (created ?? DateTime.now()).add(
      const Duration(hours: 24),
    );
    final workDeadline = workAt?.subtract(const Duration(hours: 1));
    if (workDeadline == null) return normalDeadline;
    return workDeadline.isBefore(normalDeadline)
        ? workDeadline
        : normalDeadline;
  }

  static bool isResponseExpired(Map<String, dynamic> item) {
    final deadline = responseDeadline(item);
    return deadline != null && !DateTime.now().isBefore(deadline);
  }

  static Future<List<Map<String, dynamic>>> _read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (json.decode(raw) as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _write(
    String key,
    List<Map<String, dynamic>> items,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = json.encode(items, toEncodable: (value) {
      if (value is Timestamp) return value.toDate().toIso8601String();
      if (value is DateTime) return value.toIso8601String();
      throw JsonUnsupportedObjectError(value);
    });
    if (!await prefs.setString(key, encoded)) {
      throw StateError('A rendelési adatok helyi mentése sikertelen.');
    }
  }

  static Future<String> createRequest({
    required String service,
    required String address,
    required DateTime dateTime,
    required String note,
    required bool laundryAndIroning,
    List<String> serviceOptions = const [],
    int? areaSqm,
    int durationMinutes = 60,
    bool isExpress = false,
    int? listedPrice,
  }) async {
    return (await createRequests(
      service: service, address: address, dates: [dateTime], note: note,
      laundryAndIroning: laundryAndIroning, serviceOptions: serviceOptions,
      areaSqm: areaSqm, durationMinutes: durationMinutes, isExpress: isExpress,
      listedPrice: listedPrice,
    )).single;
  }

  static Future<List<String>> createRequests({
    required String service,
    required String address,
    required List<DateTime> dates,
    required String note,
    required bool laundryAndIroning,
    List<String> serviceOptions = const [],
    int? areaSqm,
    int durationMinutes = 60,
    bool isExpress = false,
    int? listedPrice,
  }) async {
    if (dates.isEmpty || dates.length > 366 || (isExpress && dates.length != 1)) {
      throw StateError('Válassz érvényes dátumokat.');
    }
    final now = DateTime.now();
    if (isExpress && (listedPrice == null || listedPrice <= 0)) {
      throw StateError('Adj meg pozitív munkadíjat forintban.');
    }
    if (isExpress && dates.any((dateTime) => dateTime.isBefore(now.add(const Duration(hours: 1))) || dateTime.isAfter(now.add(const Duration(hours: 72))))) {
      throw StateError('Az expressz rendelés kezdése 1–72 órán belül lehet.');
    }
    final prefs = await SharedPreferences.getInstance();
    final lastName = prefs.getString('customer_last_name') ?? '';
    final firstName = prefs.getString('customer_first_name') ?? '';
    final customerName = [
      lastName,
      firstName,
    ].where((part) => part.trim().isNotEmpty).join(' ');
    final records = <Map<String, dynamic>>[];
    for (final dateTime in dates.toSet()) {
    final id = 'R${now.microsecondsSinceEpoch}-${records.length}';
    final date =
        '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')}';
    final time =
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
    if (durationMinutes <= 0) throw StateError('Érvényes időtartam szükséges.');
    final request = <String, dynamic>{
      'id': id,
      'request_id': id,
      'service': service,
      'customer': customerName.isEmpty ? 'Megrendelő' : customerName,
      'customer_first_name': firstName,
      if (FirebaseBackend.instance.uid != null) 'customer_uid': FirebaseBackend.instance.uid,
      'customer_id': prefs.getString('registration_phone'),
      'duration_minutes': durationMinutes,
      if (areaSqm != null) 'area_sqm': areaSqm,
      'customer_photo_b64':
          prefs.getString('profile_photo_b64') ??
          prefs.getString('customer_profile_photo_b64'),
      'customer_photo_path':
          prefs.getString('customer_photo_path') ??
          prefs.getString('registration_photo_path'),
      'customer_bio': prefs.getString('customer_bio') ?? '',
      'customer_success_count': prefs.getInt('customer_success_count') ?? 0,
      'customer_rating': prefs.getDouble('customer_rating'),
      'address': address,
      'date': date,
      'time': time,
      'note': note,
      'laundry_and_ironing': laundryAndIroning,
      'service_options': serviceOptions,
      'status': 'pending',
      if (isExpress) ...{
        'is_sos': true,
        'listed_price': listedPrice,
        'price': listedPrice,
      },
      if (isExpress)
        'sos_arrival_within_hours':
            ((dateTime.difference(DateTime.now()).inMinutes + 59) ~/ 60)
                .clamp(1, 72),
      if (isExpress) 'sos_expires_at': dateTime.toIso8601String(),
      'created_at': DateTime.now().toIso8601String(),
    };
      records.add(request);
    }
    await FirebaseBackend.instance.createRequests(records);
    final requests = await _read(requestsKey);
    requests.insertAll(0, records);
    await _write(requestsKey, requests);
    final orders = await _read(customerOrdersKey);
    orders.insertAll(0, records.map((request) => {
      ...request, 'title': service,
      'status': isExpress ? 'Expressz rendelés közzétéve' : 'Függőben',
    }));
    await _write(customerOrdersKey, orders);
    return records.map((request) => request['id'] as String).toList();
  }

  /// Sürgős, bármely szolgáltatáskategóriára feladható kérés.
  /// A kiírt munkadíjat a felek egymás között rendezik; az app nem szedi be.
  static Future<String> createSosRequest({
    required String service,
    required String address,
    required String note,
    required int arrivalWithinHours,
    required int listedPrice,
    int durationMinutes = 120,
    List<String> serviceOptions = const [],
    int? areaSqm,
    bool laundryAndIroning = false,
  }) async {
    if (arrivalWithinHours < 1 || arrivalWithinHours > 72) {
      throw StateError('Az expressz rendelés időablaka 1–72 óra lehet.');
    }
    if (listedPrice <= 0) throw StateError('Adj meg érvényes munkadíjat.');
    final now = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final firstName = prefs.getString('customer_first_name') ?? '';
    final lastName = prefs.getString('customer_last_name') ?? '';
    final customerName = [lastName, firstName]
        .where((part) => part.trim().isNotEmpty)
        .join(' ');
    final id = 'SOS${now.millisecondsSinceEpoch}';
    final request = <String, dynamic>{
      'id': id,
      'request_id': id,
      'service': service,
      'customer': customerName.isEmpty ? 'Megrendelő' : customerName,
      'customer_first_name': firstName,
      'customer_id': prefs.getString('registration_phone'),
      'customer_photo_b64': prefs.getString('profile_photo_b64') ??
          prefs.getString('customer_profile_photo_b64'),
      'customer_photo_path': prefs.getString('customer_photo_path') ??
          prefs.getString('registration_photo_path'),
      'address': address,
      'date': '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
      'time': '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
      'duration_minutes': durationMinutes,
      if (areaSqm != null) 'area_sqm': areaSqm,
      'note': note,
      'service_options': serviceOptions,
      'laundry_and_ironing': laundryAndIroning,
      'listed_price': listedPrice,
      'price': listedPrice,
      'is_sos': true,
      'sos_arrival_within_hours': arrivalWithinHours,
      'sos_expires_at': now.add(Duration(hours: arrivalWithinHours)).toIso8601String(),
      'status': 'pending',
      'created_at': now.toIso8601String(),
    };
    final requests = await _allRequests();
    requests.insert(0, request);
    await _write(requestsKey, requests);
    final orders = await _read(customerOrdersKey);
    orders.insert(0, {...request, 'title': service, 'status': 'Expressz rendelés közzétéve'});
    await _write(customerOrdersKey, orders);
    await FirebaseBackend.instance.createRequest(request);
    return id;
  }

  /// SOS can be changed or withdrawn only while it is still open. Once a
  /// provider has accepted it, changing price/address would be unfair.
  static Future<void> updateSosRequest({
    required String requestId,
    required String service,
    required String address,
    required String note,
    required int arrivalWithinHours,
    int? listedPrice,
    DateTime? dateTime,
    int? durationMinutes,
  }) async {
    if (arrivalWithinHours < 1 || arrivalWithinHours > 72) {
      throw StateError('Adj meg érvényes expressz rendelési adatokat.');
    }
    final now = DateTime.now();
    if (dateTime != null && (dateTime.isBefore(now.add(const Duration(hours: 1))) || dateTime.isAfter(now.add(const Duration(hours: 72))))) {
      throw StateError('Az expressz rendelés kezdése 1–72 órán belül lehet.');
    }
    final requests = await _allRequests();
    final index = requests.indexWhere((item) => (item['request_id'] ?? item['id']).toString() == requestId);
    if (index < 0 || requests[index]['is_sos'] != true || requests[index]['status'] != 'pending') {
      throw StateError('Az elfogadott vagy lezárt expressz rendelés már nem módosítható.');
    }
    final previousPrice = requests[index]['listed_price'] ?? requests[index]['price'];
    final effectivePrice = listedPrice ?? previousPrice;
    if (effectivePrice is! int || effectivePrice <= 0) {
      throw StateError('Adj meg érvényes expressz rendelési adatokat.');
    }
    final updated = <String, dynamic>{
      ...requests[index], 'service': service, 'address': address, 'note': note,
      'listed_price': effectivePrice,
      'price': effectivePrice,
      'sos_arrival_within_hours': arrivalWithinHours,
      'sos_expires_at': (dateTime ?? DateTime.now().add(Duration(hours: arrivalWithinHours))).toIso8601String(),
      if (dateTime != null) 'date': '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')}',
      if (dateTime != null) 'time': '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}',
      if (durationMinutes != null) 'duration_minutes': durationMinutes,
      'updated_at': DateTime.now().toIso8601String(),
    };
    await FirebaseBackend.instance.createRequest(updated);
    requests[index] = updated;
    await _write(requestsKey, requests);
    final orders = await _read(customerOrdersKey);
    final orderIndex = orders.indexWhere((item) => (item['request_id'] ?? item['id']).toString() == requestId);
    if (orderIndex >= 0) { orders[orderIndex] = {...orders[orderIndex], ...updated, 'status': 'Expressz rendelés közzétéve'}; await _write(customerOrdersKey, orders); }
  }

  static Future<void> deleteSosRequest(String requestId) async {
    final requests = await _allRequests();
    final item = requests.where((value) => (value['request_id'] ?? value['id']).toString() == requestId).firstOrNull;
    if (item == null || item['is_sos'] != true || item['status'] != 'pending') {
      throw StateError('Az elfogadott vagy lezárt expressz rendelés már nem törölhető.');
    }
    requests.removeWhere((value) => (value['request_id'] ?? value['id']).toString() == requestId);
    await _write(requestsKey, requests);
    final orders = await _read(customerOrdersKey);
    orders.removeWhere((value) => (value['request_id'] ?? value['id']).toString() == requestId);
    await _write(customerOrdersKey, orders);
    await FirebaseBackend.instance.deleteRequest(requestId);
  }

  static bool pendingOrder(Map<String, dynamic> order) =>
      const ['pending', 'offered', 'Függőben', 'Expressz rendelés közzétéve'].contains(order['status']);

  static Future<void> updatePendingRequest({
    required String requestId, required String service, required String address,
    required String note, required DateTime dateTime, required int durationMinutes,
    required bool isExpress, required int? listedPrice, required List<String> serviceOptions,
    required int? areaSqm, required bool laundryAndIroning,
  }) async {
    final requests = await _allRequests();
    final index = requests.indexWhere((r) => r['request_id'] == requestId);
    final orders = await _read(customerOrdersKey);
    final own = orders.indexWhere((r) => r['request_id'] == requestId);
    if (index < 0 || own < 0 || !pendingOrder(requests[index]) || !pendingOrder(orders[own])) {
      throw StateError('Az elfogadott vagy lezárt rendelés már nem módosítható.');
    }
    final now = DateTime.now();
    if (!dateTime.isAfter(now) || durationMinutes <= 0 ||
        (isExpress && ((listedPrice ?? 0) <= 0 || dateTime.isBefore(now.add(const Duration(hours: 1))) || dateTime.isAfter(now.add(const Duration(hours: 72)))))) {
      throw StateError('Érvénytelen rendelési adatok.');
    }
    final patch = <String, dynamic>{
      'service': service, 'address': address, 'note': note,
      'date': dateTime.toIso8601String().split('T').first,
      'time': '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}',
      'duration_minutes': durationMinutes, 'area_sqm': areaSqm,
      'service_options': serviceOptions, 'laundry_and_ironing': laundryAndIroning,
      'status': 'pending', 'revision': now.microsecondsSinceEpoch,
      if (isExpress) ...{
        'price': listedPrice, 'listed_price': listedPrice,
        'sos_expires_at': dateTime.toIso8601String(),
        'sos_arrival_within_hours': ((dateTime.difference(now).inMinutes + 59) ~/ 60).clamp(1,72),
      },
    };
    await FirebaseBackend.instance.editPendingRequest(requestId, patch);
    requests[index] = {...requests[index], ...patch};
    orders[own] = {...orders[own], ...patch, 'title': service,
      'status': isExpress ? 'Expressz rendelés közzétéve' : 'Függőben'};
    await _write(requestsKey, requests);
    await _write(customerOrdersKey, orders);
  }

  static Future<void> deletePendingRequest(String requestId) async {
    final orders = await _read(customerOrdersKey);
    final item = orders.where((r) => r['request_id'] == requestId).firstOrNull;
    if (item == null || !pendingOrder(item)) {
      throw StateError('Az elfogadott rendelést lemondani lehet.');
    }
    await FirebaseBackend.instance.deletePendingRequest(requestId);
    final requests = await _read(requestsKey);
    requests.removeWhere((r) => r['request_id'] == requestId);
    orders.removeWhere((r) => r['request_id'] == requestId);
    await _write(requestsKey, requests);
    await _write(customerOrdersKey, orders);
  }

  static Future<List<Map<String, dynamic>>> offersFor(String requestId) async {
    final local = await _read(offersKey);
    final remote = await FirebaseBackend.instance.offersForRequest(requestId);
    final merged = <String, Map<String, dynamic>>{};
    for (final item in [...local, ...remote]) {
      merged[item['id']?.toString() ?? ''] = item;
    }
    final order = (await _read(customerOrdersKey)).where((r) => r['request_id'] == requestId).firstOrNull;
    final result = merged.values.where((item) => item['request_id'].toString() == requestId &&
        item['request_revision'] == order?['revision']).toList();
    if (merged.isNotEmpty) await _write(offersKey, merged.values.toList());
    return result;
  }

  static Future<List<Map<String, dynamic>>> _allRequests() async {
    final local = await _read(requestsKey);
    final remote = await FirebaseBackend.instance.openRequests();
    if (remote == null) return local;
    final merged = <String, Map<String, dynamic>>{};
    for (final item in [...local.where((r) => r['customer_uid'] == null), ...remote]) {
      final id = (item['request_id'] ?? item['id']).toString();
      if (id.isNotEmpty) merged[id] = item;
    }
    final result = merged.values.toList();
    await _write(requestsKey, result);
    return result;
  }

  static Future<void> acceptSosRequest(Map<String, dynamic> request) async {
    if (request['is_sos'] != true) throw StateError('Ez nem expressz rendelés.');
    if (await SanctionsStore.isProviderSosSuspended()) {
      final until = await SanctionsStore.providerSosSuspendedUntil();
      throw StateError(
        'A korábbi expressz rendelésnél történt meg nem jelenés miatt ${until?.toLocal().toString().split(' ').first ?? ''}-ig nem vállalhatsz expressz rendelést.',
      );
    }
    final prefsForAvailability = await SharedPreferences.getInstance();
    final serviceForAvailability = (await _providerServices()).where((s) => _serviceKey(s['name']) == _serviceKey(request['service'])).firstOrNull;
    if (serviceForAvailability == null || !_availableFor(prefsForAvailability, serviceForAvailability, request)) {
      throw StateError('Ezen az időponton nem vagy elérhető.');
    }
    final expiresAt = DateTime.tryParse(request['sos_expires_at']?.toString() ?? '');
    if (expiresAt == null || !DateTime.now().isBefore(expiresAt)) {
      throw StateError('Ennek az expressz rendelésnek lejárt az időablaka.');
    }
    final requests = await _allRequests();
    final requestId = (request['request_id'] ?? request['id']).toString();
    final index = requests.indexWhere((item) =>
        (item['request_id'] ?? item['id']).toString() == requestId);
    if (index < 0 || requests[index]['status'] != 'pending') {
      throw StateError('Ezt az expressz rendelést már más elfogadta.');
    }
    final prefs = await SharedPreferences.getInstance();
    final providerFirst = prefs.getString('provider_first_name') ??
        prefs.getString('registration_first_name') ?? '';
    final providerLast = prefs.getString('provider_last_name') ??
        prefs.getString('registration_last_name') ?? '';
    final providerName = [providerLast, providerFirst]
        .where((part) => part.trim().isNotEmpty)
        .join(' ');
    var accepted = <String, dynamic>{
      ...requests[index],
      'provider': providerName.isEmpty ? 'Szolgáltató' : providerName,
      'provider_name': providerName.isEmpty ? 'Szolgáltató' : providerName,
      'provider_id': prefs.getString('registration_phone'),
      'provider_photo_b64': prefs.getString('provider_profile_photo_b64') ??
          prefs.getString('profile_photo_b64'),
      'status': 'Elfogadva',
      'sos_accepted_at': DateTime.now().toIso8601String(),
    };
    final fee = request['listed_price'];
    if (fee is! int || fee <= 0) {
      throw StateError('A megrendelőnek előbb meg kell adnia a munkadíjat.');
    }
    if (!FirebaseBackend.instance.isAvailable && request['customer_uid'] != null) {
      throw StateError('Az elfogadáshoz kapcsolódj újra a szerverhez.');
    }
    await WorkflowStore.checkConflict(accepted);
    final remotelyAccepted = await FirebaseBackend.instance.claimSosRequest(requestId, request, {
      'provider': accepted['provider'],
      'provider_name': accepted['provider_name'],
      'provider_id': accepted['provider_id'],
      'provider_photo_b64': accepted['provider_photo_b64'],
    });
    if (FirebaseBackend.instance.isAvailable && remotelyAccepted == null) {
      throw StateError('Ezt az expressz rendelést már más elfogadta, vagy lejárt az időablaka.');
    }
    if (remotelyAccepted != null) accepted = remotelyAccepted;
    requests[index] = accepted;
    await _write(requestsKey, requests);
    final customerOrders = await _read(customerOrdersKey);
    final customerIndex = customerOrders.indexWhere((item) =>
        (item['request_id'] ?? item['id']).toString() == requestId);
    if (customerIndex >= 0) customerOrders[customerIndex] = accepted;
    await _write(customerOrdersKey, customerOrders);
    final providerOrders = await _read(providerOrdersKey);
    providerOrders.insert(0, accepted);
    await _write(providerOrdersKey, providerOrders);
    if (remotelyAccepted == null) await FirebaseBackend.instance.saveOrder(accepted);
    await WorkflowStore.enqueue(
      requestId,
      'customer',
      'Expressz rendelést elfogadtak',
      '${accepted['service']} • a szolgáltató úton van',
    );
  }

  static Future<Map<String, dynamic>?> ownOfferFor(
    Map<String, dynamic> request,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final requestId = (request['request_id'] ?? request['id']).toString();
    final providerId = prefs.getString('registration_phone');
    final name = [
      prefs.getString('provider_last_name') ??
          prefs.getString('customer_last_name') ??
          '',
      prefs.getString('provider_first_name') ??
          prefs.getString('customer_first_name') ??
          '',
    ].where((part) => part.trim().isNotEmpty).join(' ');
    return (await _read(offersKey))
        .where(
          (offer) =>
              offer['request_id'].toString() == requestId &&
              offer['status'] == 'pending' &&
              ((providerId != null && offer['provider_id'] == providerId) ||
                  (name.isNotEmpty && offer['provider_name'] == name)),
        )
        .firstOrNull;
  }

  static Future<void> ensureTestOffers(String requestId, String service) async {
    final offers = await _read(offersKey);
    if (offers.any((item) => item['request_id'] == requestId)) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    offers.addAll([
      {
        'id': 'TEST${now}A',
        'request_id': requestId,
        'service': service,
        'provider_name': 'Nagy Petra',
        'provider_success_count': 24,
        'provider_rating': 4.9,
        'provider_rating_count': 18,
        'price': 14500,
        'note': 'Az időpont megfelelő, az eszközöket viszem.',
        'status': 'pending',
        'created_at': DateTime.now().toIso8601String(),
      },
      {
        'id': 'TEST${now}B',
        'request_id': requestId,
        'service': service,
        'provider_name': 'Tiszta Otthon',
        'provider_success_count': 41,
        'provider_rating': 4.8,
        'provider_rating_count': 32,
        'price': 16900,
        'note': 'Megbízható, számlaképes szolgáltató.',
        'status': 'pending',
        'created_at': DateTime.now().toIso8601String(),
      },
    ]);
    await _write(offersKey, offers);
  }

  static String _serviceKey(Object? value) => (value?.toString() ?? '')
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ');

  static Future<Set<String>> _providerServiceNames() async {
    final services = await _read('provider_services');
    return services
        .map((item) => _serviceKey(item['name']))
        .where((name) => name.isNotEmpty)
        .toSet();
  }

  static Future<List<Map<String, dynamic>>> _providerServices() =>
      _read('provider_services');

  static bool _providerMatchesRequestOptions(
    Map<String, dynamic> providerService,
    Map<String, dynamic> request,
  ) {
    final requested =
        (request['service_options'] as List?)
            ?.map((value) => value.toString())
            .toSet() ??
        const <String>{};
    if (requested.isEmpty) return true;
    final offered =
        (providerService['service_options'] as List?)
            ?.map((value) => value.toString())
            .toSet() ??
        const <String>{};
    final prices = (providerService['price_rules'] as List?) ?? const [];
    final available = {
      ...offered,
      ...prices.whereType<Map>().map((rule) => rule['label'].toString()),
    };
    return available.containsAll(requested);
  }

  static DateTime _easterSunday(int year) {
    final a = year % 19;
    final b = year ~/ 100;
    final c = year % 100;
    final d = b ~/ 4;
    final e = b % 4;
    final f = (b + 8) ~/ 25;
    final g = (b - f + 1) ~/ 3;
    final h = (19 * a + b - d - g + 15) % 30;
    final i = c ~/ 4;
    final k = c % 4;
    final l = (32 + 2 * e + 2 * i - h - k) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final month = (h + l - 7 * m + 114) ~/ 31;
    final day = (h + l - 7 * m + 114) % 31 + 1;
    return DateTime(year, month, day);
  }

  static bool _isHungarianPublicHoliday(DateTime date) {
    final fixed = <String>{
      '1-1', '3-15', '5-1', '8-20', '10-23', '11-1', '12-25', '12-26',
    };
    if (fixed.contains('${date.month}-${date.day}')) return true;
    final easter = _easterSunday(date.year);
    final day = DateTime(date.year, date.month, date.day);
    return day.millisecondsSinceEpoch ==
            easter.subtract(const Duration(days: 2)).millisecondsSinceEpoch ||
        day.millisecondsSinceEpoch ==
            easter.add(const Duration(days: 1)).millisecondsSinceEpoch ||
        day.millisecondsSinceEpoch ==
            easter.add(const Duration(days: 50)).millisecondsSinceEpoch;
  }

  static bool _hasCustomDate(
    Map<String, dynamic> providerService,
    DateTime date,
  ) {
    final key = DateTime(date.year, date.month, date.day);
    return (providerService['dates'] as List? ?? const [])
        .map((value) => DateTime.tryParse(value.toString()))
        .whereType<DateTime>()
        .any((value) => DateTime(value.year, value.month, value.day) == key);
  }

  static bool _availableFor(SharedPreferences prefs, Map<String, dynamic> service, Map<String, dynamic> request) {
    final date = DateTime.tryParse(request['date']?.toString() ?? '');
    if (date == null) return true;
    final key = AvailabilityStore.dayKey(date);
    final override = AvailabilityStore.read(prefs)[key];
    final duration = int.tryParse(request['duration_minutes']?.toString() ?? '') ?? 60;
    if (override != null) return AvailabilityStore.contains(override, request['time']?.toString(), duration);
    if (_hasCustomDate(service, date)) return true;
    final holiday = _isHungarianPublicHoliday(date);
    if (holiday && !(prefs.getBool('provider_holidays') ?? false)) return false;
    final period = holiday ? 'holiday' : date.weekday == DateTime.saturday ? 'sat'
      : date.weekday == DateTime.sunday ? 'sun' : 'wd';
    final from = prefs.getString('provider_${period}_from');
    final to = prefs.getString('provider_${period}_to');
    if (from != null && to != null) return AvailabilityStore.contains('$from–$to', request['time']?.toString(), duration);
    if (prefs.getBool('provider_${period}_configured') == true) return false;
    return true;
  }

  static bool _isOpenRequest(Map<String, dynamic> request) =>
      const ['pending', 'offered'].contains(request['status']) &&
      !isResponseExpired(request);

  static Future<List<Map<String, dynamic>>> providerRequests() async {
    final services = await _providerServices();
    final requests = await _allRequests();
    final prefs = await SharedPreferences.getInstance();
    final ownId = prefs.getString('registration_phone');
    final ownOrders = await _read(customerOrdersKey);
    return requests.where((request) {
      final service = services
          .where(
            (item) =>
                _serviceKey(item['name']) == _serviceKey(request['service']),
          )
          .firstOrNull;
      return !isOwnRequest(request, ownId, ownOrders) &&
          service != null &&
          _availableFor(prefs, service, request) &&
          _providerMatchesRequestOptions(service, request) &&
          _isOpenRequest(request) &&
          (request['is_sos'] != true || (request['listed_price'] is int && request['listed_price'] > 0));
    }).toList();
  }

  static bool isOwnRequest(
    Map<String, dynamic> request,
    String? ownId,
    List<Map<String, dynamic>> ownOrders,
  ) {
    if (ownId == null || ownId.isEmpty) return false;
    final customerId = request['customer_id']?.toString();
    if (ownId != null && ownId.isNotEmpty && customerId == ownId) return true;
    if (customerId != null && customerId.isNotEmpty) return false;
    final id = (request['request_id'] ?? request['id'])?.toString();
    return id != null &&
        ownOrders.any(
          (order) => (order['request_id'] ?? order['id'])?.toString() == id,
        );
  }

  static Future<String?> offerBlockReason(Map<String, dynamic> request) async {
    final id = (request['request_id'] ?? request['id'])?.toString();
    final current = (await _read(requestsKey))
        .where((item) => (item['request_id'] ?? item['id'])?.toString() == id)
        .firstOrNull;
    if (current == null || !_isOpenRequest(current)) {
      return 'Ez az ajánlatkérés már lezárult vagy lejárt.';
    }
    final ownershipPrefs = await SharedPreferences.getInstance();
    if (isOwnRequest(
      current,
      ownershipPrefs.getString('registration_phone'),
      await _read(customerOrdersKey),
    )) {
      return 'A saját megrendelésedre nem küldhetsz ajánlatot.';
    }
    final providerService = (await _providerServices())
        .where(
          (item) =>
              _serviceKey(item['name']) == _serviceKey(current['service']),
        )
        .firstOrNull;
    if (providerService == null) {
      return 'Erre a szolgáltatásra nincs aktív szolgáltatásod.';
    }
    if (!_availableFor(ownershipPrefs, providerService, current)) return 'Ezen az időponton nem vagy elérhető.';
    if (!_providerMatchesRequestOptions(providerService, current)) {
      return 'A megrendelő olyan kiegészítő szolgáltatást kér, amelyet nem jelöltél vállalhatónak.';
    }
    final prefs = await SharedPreferences.getInstance();
    final name = [
      prefs.getString('provider_last_name') ??
          prefs.getString('customer_last_name') ??
          '',
      prefs.getString('provider_first_name') ??
          prefs.getString('customer_first_name') ??
          '',
    ].where((v) => v.trim().isNotEmpty).join(' ');
    try {
      await WorkflowStore.checkConflict({
        ...current,
        'provider_id': prefs.getString('registration_phone'),
        'provider_name': name,
      });
    } on StateError catch (error) {
      return error.message.toString();
    }
    if (await SanctionsStore.isProviderSuspended()) {
      return 'A szolgáltatói fiókod jelenleg fel van függesztve.';
    }
    if (!await canProviderSendOffer()) {
      return 'Az első elfogadott munka után aktív szolgáltatói előfizetés szükséges.';
    }
    return null;
  }

  static Future<void> sendOffer({
    required Map<String, dynamic> request,
    required int price,
    required String note,
    String? providerName,
  }) async {
    if (price <= 0) throw StateError('Adj meg érvényes árat.');
    final blocked = await offerBlockReason(request);
    if (blocked != null) throw StateError(blocked);
    final prefs = await SharedPreferences.getInstance();
    final lastName =
        prefs.getString('provider_last_name') ??
        prefs.getString('customer_last_name') ??
        '';
    final firstName =
        prefs.getString('provider_first_name') ??
        prefs.getString('customer_first_name') ??
        '';
    final savedName = [
      lastName,
      firstName,
    ].where((part) => part.trim().isNotEmpty).join(' ');
    final resolvedProviderName = providerName?.trim().isNotEmpty == true
        ? providerName!.trim()
        : (savedName.isEmpty ? 'Szolgáltató' : savedName);
    final successCount = prefs.getInt('provider_success_count') ?? 0;
    final requestId = (request['request_id'] ?? request['id']).toString();
    final offers = await _read(offersKey);
    offers.removeWhere(
      (item) =>
          item['request_id'] == requestId &&
          item['provider_name'] == resolvedProviderName &&
          item['status'] == 'pending',
    );
    final newOffer = <String, dynamic>{
      'id': FirebaseBackend.instance.uid == null ? 'O${DateTime.now().microsecondsSinceEpoch}' : 'O_${requestId}_${FirebaseBackend.instance.uid}',
      'request_id': requestId,
      'request_revision': request['revision'],
      if (FirebaseBackend.instance.uid != null) 'provider_uid': FirebaseBackend.instance.uid,
      'service': request['service'],
      'provider_name': resolvedProviderName,
      'provider_first_name': providerName == null ? firstName : null,
      'provider_id': prefs.getString('registration_phone'),
      'duration_minutes': request['duration_minutes'] ?? 60,
      if (request['area_sqm'] != null) 'area_sqm': request['area_sqm'],
      'service_options': request['service_options'] ?? const <String>[],
      'laundry_and_ironing': request['laundry_and_ironing'] == true,
      'provider_photo_b64':
          prefs.getString('profile_photo_b64') ??
          prefs.getString('provider_profile_photo_b64'),
      'provider_photo_path':
          prefs.getString('provider_photo_path') ??
          prefs.getString('registration_photo_path'),
      'provider_bio': prefs.getString('provider_bio') ?? '',
      'provider_success_count': successCount,
      'provider_rating': successCount >= 5
          ? prefs.getDouble('provider_rating')
          : null,
      'provider_rating_count': successCount >= 5
          ? prefs.getInt('provider_rating_count') ?? 0
          : 0,
      'address': request['address'],
      'date': request['date'],
      'time': request['time'],
      'price': price,
      'note': note,
      'status': 'pending',
      'created_at': DateTime.now().toIso8601String(),
    };
    await FirebaseBackend.instance.saveOffer(newOffer);
    offers.insert(0, newOffer);
    await _write(offersKey, offers);
    await updateRequestStatus(requestId, 'offered');
    await WorkflowStore.enqueue(
      requestId,
      'customer',
      'Új ajánlat érkezett',
      '$resolvedProviderName • $price Ft',
    );
  }

  static Future<void> rejectOffer(String offerId) async {
    final offers = await _read(offersKey);
    final index = offers.indexWhere((item) => item['id'].toString() == offerId);
    if (index < 0) return;
    await FirebaseBackend.instance.rejectOffer(offerId);
    offers[index]['status'] = 'rejected';
    await _write(offersKey, offers);
  }

  static Future<void> updateRequestStatus(
    String requestId,
    String status,
  ) async {
    final requests = await _read(requestsKey);
    final index = requests.indexWhere(
      (item) => (item['request_id'] ?? item['id']).toString() == requestId,
    );
    if (index >= 0) {
      requests[index]['status'] = status;
      await _write(requestsKey, requests);
    }
  }

  static Future<void> acceptOffer(Map<String, dynamic> offer) async {
    final requestId = offer['request_id'].toString();
    final offerId = offer['id'].toString();
    final offers = await _read(offersKey);
    final savedOffer = offers
        .where(
          (item) =>
              item['id'].toString() == offerId &&
              item['request_id'].toString() == requestId,
        )
        .firstOrNull;
    if (savedOffer == null || savedOffer['status'] != 'pending')
      throw StateError('Ez az ajánlat már nem fogadható el.');
    offer = savedOffer;
    final requests = await _allRequests();
    final request = requests
        .where(
          (item) => (item['request_id'] ?? item['id']).toString() == requestId,
        )
        .firstOrNull;
    if (request == null || !_isOpenRequest(request) || request['revision'] != offer['request_revision'])
      throw StateError('A megrendelés már lezárult vagy lejárt.');
    final prefsForOwner = await SharedPreferences.getInstance();
    final customerId =
        request['customer_id']?.toString() ??
        prefsForOwner.getString('registration_phone');
    final providerId = offer['provider_id']?.toString();
    if (providerId != null && providerId.isNotEmpty && providerId == customerId)
      throw StateError('A saját megrendelésedet nem vállalhatod el.');
    await WorkflowStore.checkConflict({...request, ...offer});
    final remoteOrder = await FirebaseBackend.instance.acceptOffer(requestId, offerId);
    for (final item in offers) {
      if (item['request_id'] == requestId)
        item['status'] = item['id'].toString() == offerId
            ? 'accepted'
            : 'inactive';
    }
    await _write(offersKey, offers);

    final acceptedOrder = remoteOrder ?? <String, dynamic>{
      ...request,
      ...offer,
      'provider': offer['provider_name'],
      'status': 'Elfogadva',
    };
    final customerOrders = await _read(customerOrdersKey);
    final customerIndex = customerOrders.indexWhere(
      (item) => (item['request_id'] ?? item['id']).toString() == requestId,
    );
    if (customerIndex >= 0) {
      customerOrders[customerIndex] = {
        ...customerOrders[customerIndex],
        ...acceptedOrder,
      };
    } else {
      customerOrders.insert(0, acceptedOrder);
    }
    await _write(customerOrdersKey, customerOrders);

    final providerOrders = await _read(providerOrdersKey);
    providerOrders.removeWhere(
      (item) => item['request_id'].toString() == requestId,
    );
    providerOrders.insert(0, acceptedOrder);
    await _write(providerOrdersKey, providerOrders);
    if (remoteOrder == null) await FirebaseBackend.instance.saveOrder(acceptedOrder);
    await updateRequestStatus(requestId, 'accepted');
    await WorkflowStore.reconcileReminders(acceptedOrder);
    await WorkflowStore.enqueue(
      requestId,
      'provider',
      'Új elfogadott munka',
      '${acceptedOrder['service']} • ${acceptedOrder['date']} ${acceptedOrder['time']}',
    );
    final prefs = await SharedPreferences.getInstance();
    if (!offerId.startsWith('TEST')) {
      await prefs.setBool(providerFirstAcceptedKey, true);
    }
  }

  static Future<bool> canProviderSendOffer() async {
    if (await SanctionsStore.isProviderSuspended()) return false;
    final prefs = await SharedPreferences.getInstance();
    var usedFreeOrder = prefs.getBool(providerFirstAcceptedKey) ?? false;
    if (usedFreeOrder) {
      final history = await _read(providerOrdersKey);
      if (history.isNotEmpty &&
          history.every((order) => order['id'].toString().startsWith('TEST'))) {
        // Legacy generated offers must not consume a real provider's free job.
        usedFreeOrder = false;
        await prefs.setBool(providerFirstAcceptedKey, false);
      }
    }
    final paid = prefs.getBool(providerSubscriptionKey) ?? false;
    return !usedFreeOrder || paid;
  }

  static Future<bool> canCustomerCreateOrder() async {
    if (await SanctionsStore.isCustomerSuspended()) return false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(customerSubscriptionKey) ?? false) return true;
    final rawStart = prefs.getString(customerTrialStartedKey);
    if (rawStart == null) return true;
    final start = DateTime.tryParse(rawStart);
    if (start == null) return true;
    return DateTime.now().isBefore(start.add(const Duration(days: 90)));
  }

  static Future<List<Map<String, dynamic>>> _orders(String key, bool provider) async {
    final local = await _read(key);
    final remote = await FirebaseBackend.instance.ordersForCurrentUser();
    final prefs = await SharedPreferences.getInstance();
    final phone = prefs.getString('registration_phone');
    final uid = FirebaseBackend.instance.uid;
    final role = provider ? 'provider' : 'customer';
    bool matches(Map<String, dynamic> item) {
      final owner = item['${role}_uid'];
      if (owner != null && uid != null) return owner == uid;
      return phone != null && phone.isNotEmpty && item['${role}_id'] == phone;
    }
    final matching = remote.where(matches);
    final pendingRemote = provider ? <Map<String, dynamic>>[] : await FirebaseBackend.instance.ownRequests();
    final merged = <String, Map<String, dynamic>>{};
    for (final item in [...local.where((item) => uid == null || matches(item) || (item['${role}_uid'] == null && item['${role}_id'] == null)), ...pendingRemote, ...matching]) {
      merged[(item['request_id'] ?? item['id']).toString()] = item;
    }
    final result = merged.values.toList();
    await _write(key, result);
    return result;
  }

  static Future<int> pendingOfferCount() async {
    final orders = (await customerOrders()).where(pendingOrder).toList();
    final offers = await Future.wait(orders.map((order) => offersFor((order['request_id'] ?? order['id']).toString())));
    return offers.expand((items) => items).where((item) => item['status'] == 'pending').length;
  }

  static Future<List<Map<String, dynamic>>> customerOrders() => _orders(customerOrdersKey, false);

  static Future<List<Map<String, dynamic>>> providerOrders() => _orders(providerOrdersKey, true);

  static Future<void> updateOrderStatus(String requestId, String status) async {
    for (final key in [customerOrdersKey, providerOrdersKey]) {
      final orders = await _read(key);
      final index = orders.indexWhere(
        (item) => (item['request_id'] ?? item['id']).toString() == requestId,
      );
      if (index >= 0) {
        orders[index]['status'] = status;
        await _write(key, orders);
      }
    }
    final updated = (await customerOrders())
        .where((w) => (w['request_id'] ?? w['id']).toString() == requestId)
        .firstOrNull;
    if (updated != null) await WorkflowStore.reconcileReminders(updated);
    if (updated != null) await FirebaseBackend.instance.saveOrder(updated);
    if (status == 'Lemondva') await updateRequestStatus(requestId, 'cancelled');
    if (status == 'Teljesítve') {
      final prefs = await SharedPreferences.getInstance();
      final providerOrders = await _read(providerOrdersKey);
      final providerCompleted = providerOrders
          .where((item) => item['status'] == 'Teljesítve')
          .length;
      final customerOrders = await _read(customerOrdersKey);
      final customerCompleted = customerOrders
          .where((item) => item['status'] == 'Teljesítve')
          .length;
      await prefs.setInt('provider_success_count', providerCompleted);
      await prefs.setInt('customer_success_count', customerCompleted);
    }
  }

  static Future<bool> recordOrderAction({
    required String requestId,
    required String key,
    required dynamic value,
  }) async {
    var found = false;
    for (final storeKey in [customerOrdersKey, providerOrdersKey]) {
      final orders = await _read(storeKey);
      final index = orders.indexWhere(
        (item) => (item['request_id'] ?? item['id']).toString() == requestId,
      );
      if (index >= 0) {
        found = true;
        if (orders[index][key] != null) return false;
      }
    }
    if (!found) return false;
    for (final storeKey in [customerOrdersKey, providerOrdersKey]) {
      final orders = await _read(storeKey);
      final index = orders.indexWhere(
        (item) => (item['request_id'] ?? item['id']).toString() == requestId,
      );
      if (index >= 0) {
        orders[index][key] = value;
        await _write(storeKey, orders);
      }
    }
    return true;
  }

  static Future<void> rateOrder({
    required String requestId,
    required int rating,
    required String review,
  }) async {
    final safeRating = rating.clamp(1, 5);
    for (final key in [customerOrdersKey, providerOrdersKey]) {
      final orders = await _read(key);
      final index = orders.indexWhere(
        (item) => (item['request_id'] ?? item['id']).toString() == requestId,
      );
      if (index >= 0) {
        orders[index]['rating'] = safeRating;
        orders[index]['review'] = review;
        await _write(key, orders);
      }
    }

    final providerOrders = await _read(providerOrdersKey);
    final ratings = providerOrders
        .map((item) => item['rating'])
        .whereType<num>()
        .map((value) => value.toDouble())
        .toList();
    if (ratings.isNotEmpty) {
      final average = ratings.reduce((a, b) => a + b) / ratings.length;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('provider_rating', average);
      await prefs.setInt('provider_rating_count', ratings.length);
    }
  }
}

