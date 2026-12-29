import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_functions/cloud_functions.dart';

/// One controlled entry point for the Takimaki cloud backend.
///
/// Firebase is optional while an old local test installation is upgraded: the
/// screens stay usable, but all new builds initialise this service first and
/// can use [uid] as the immutable account identity for Firestore rules.
class FirebaseBackend {
  FirebaseBackend._();

  static final FirebaseBackend instance = FirebaseBackend._();

  bool _available = false;
  String? _startupError;

  bool get isAvailable => _available;
  String? get startupError => _startupError;
  String? get uid {
    // Widget tests and old offline installs may call stores before Firebase
    // has been initialised. Treat that as an unavailable backend.
    if (Firebase.apps.isEmpty) return null;
    return FirebaseAuth.instance.currentUser?.uid;
  }
  FirebaseFirestore get firestore => FirebaseFirestore.instance;
  FirebaseFunctions get functions =>
      FirebaseFunctions.instanceFor(region: 'europe-west3');

  Future<Map<String, dynamic>?> submitAcademyExam(List<int> answers) async {
    if (!_available || uid == null) return null;
    try {
      final result = await functions
          .httpsCallable('submitAcademyExam')
          .call<Map<String, dynamic>>({'answers': answers});
      return Map<String, dynamic>.from(result.data);
    } on FirebaseFunctionsException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> submitOrderReview({required String orderId, required int rating, required String review}) async {
    if (!_available || uid == null) return false;
    try {
      await functions.httpsCallable('submitOrderReview').call(<String, dynamic>{'orderId': orderId, 'rating': rating, 'review': review});
      return true;
    } catch (_) { return false; }
  }

  Future<bool> completeOrder(String orderId) async {
    if (!_available || uid == null || orderId.isEmpty) return false;
    try {
      await functions.httpsCallable('completeOrder').call(<String, dynamic>{'orderId': orderId});
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> submitProblemTicket({required String orderId, required String reason, required String description}) async {
    if (!_available || uid == null) return false;
    try {
      await functions.httpsCallable('submitProblemTicket').call(<String, dynamic>{'orderId': orderId, 'reason': reason, 'description': description});
      return true;
    } catch (_) { return false; }
  }

  Future<void> initialize() async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      if (FirebaseAuth.instance.currentUser == null) {
        await FirebaseAuth.instance.signInAnonymously();
      }
      _available = FirebaseAuth.instance.currentUser != null;
      _startupError = null;
    } catch (error) {
      // Do not make an existing local test account inaccessible when a device
      // is offline or when it still lacks the Firebase config file.
      _available = false;
      _startupError = error.toString();
    }
  }

  /// Writes a profile under the authenticated account UID. A phone number is
  /// deliberately never used as a Firestore document ID.
  Future<void> saveProfile(Map<String, dynamic> profile) async {
    if (!_available || uid == null) return;
    try {
      await firestore.collection('users').doc(uid).set({
        ...profile,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> createRequest(Map<String, dynamic> request) => createRequests([request]);

  Future<void> createRequests(List<Map<String, dynamic>> requests) async {
    if (!_available || uid == null) {
      if (Firebase.apps.isNotEmpty) throw StateError('A mentéshez kapcsolódj a szerverhez.');
      return;
    }
    final batch = firestore.batch();
    for (final request in requests) {
      batch.set(firestore.collection('requests').doc(request['id'].toString()), {
        ...request,
        if (request['is_sos'] == true)
          'claim_until': Timestamp.fromDate(DateTime.parse(request['sos_expires_at'] as String)),
        'customer_uid': uid,
        'updated_at': FieldValue.serverTimestamp(),
        'created_at_server': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    try {
      await batch.commit();
    } on FirebaseException catch (error) {
      throw StateError('A rendelés mentése sikertelen (${error.code}).');
    }
  }

  Future<void> editPendingRequest(String id, Map<String, dynamic> patch) async {
    if (!_available) return;
    await firestore.runTransaction((transaction) async {
      final ref = firestore.collection('requests').doc(id);
      final current = (await transaction.get(ref)).data();
      if (current == null || current['customer_uid'] != uid ||
          !const ['pending', 'offered'].contains(current['status'])) {
        throw StateError('A rendelés már nem módosítható.');
      }
      transaction.update(ref, {
        ...patch,
        if (current['is_sos'] == true)
          'claim_until': Timestamp.fromDate(DateTime.parse(patch['sos_expires_at'] as String)),
        'updated_at': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> deletePendingRequest(String id) async {
    if (!_available) return;
    await firestore.runTransaction((transaction) async {
      final ref = firestore.collection('requests').doc(id);
      final current = (await transaction.get(ref)).data();
      if (current == null || current['customer_uid'] != uid ||
          !const ['pending', 'offered'].contains(current['status'])) {
        throw StateError('A rendelés már nem törölhető.');
      }
      transaction.delete(ref);
    });
  }

  Future<void> deleteRequest(String requestId) async {
    if (!_available || uid == null) return;
    try {
      await firestore.collection('requests').doc(requestId).delete();
    } catch (_) {}
  }

  Future<void> saveOffer(Map<String, dynamic> offer) async {
    if (!_available || uid == null) return;
    final id = offer['id']?.toString();
    if (id == null || id.isEmpty) return;
    try {
      await firestore.collection('offers').doc(id).set({
        ...offer,
        'provider_uid': uid,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } on FirebaseException catch (error) { throw StateError('Az ajánlat mentése sikertelen (${error.code}).'); }
  }

  Future<Map<String, dynamic>?> acceptOffer(String requestId, String offerId) async {
    if (!_available || uid == null) return null;
    try {
      return await firestore.runTransaction((transaction) async {
        final requestRef = firestore.collection('requests').doc(requestId);
        final offerRef = firestore.collection('offers').doc(offerId);
        final request = (await transaction.get(requestRef)).data();
        final offer = (await transaction.get(offerRef)).data();
        if (request == null || offer == null || request['customer_uid'] != uid ||
            request['is_sos'] == true || !const ['pending','offered'].contains(request['status']) ||
            offer['request_id'] != requestId || offer['status'] != 'pending' ||
            request['revision'] != offer['request_revision'] ||
            offer['provider_uid'] == uid || offer['provider_uid'] == null) {
          throw StateError('Ez az ajánlat már nem érvényes.');
        }
        final accepted = <String, dynamic>{
          ...request, ...offer, 'id': requestId, 'request_id': requestId,
          'customer_uid': uid, 'provider_uid': offer['provider_uid'],
          'provider': offer['provider_name'], 'status': 'Elfogadva',
          'updated_at': FieldValue.serverTimestamp(),
        };
        transaction.update(requestRef, {'status': 'accepted', 'updated_at': FieldValue.serverTimestamp()});
        transaction.set(firestore.collection('orders').doc(requestId), accepted);
        return {...accepted, 'updated_at': DateTime.now().toIso8601String()};
      });
    } on FirebaseException catch (error) {
      throw StateError('Az ajánlat elfogadása sikertelen (${error.code}).');
    }
  }

  Future<void> rejectOffer(String id) async {
    if (!_available) return;
    await firestore.collection('offers').doc(id).update({'status': 'rejected'});
  }

  Future<void> saveOrder(Map<String, dynamic> order) async {
    if (!_available || uid == null) return;
    final id = order['request_id']?.toString() ?? order['id']?.toString();
    if (id == null || id.isEmpty) return;
    try {
      await firestore.collection('orders').doc(id).set({
        ...order,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>?> openRequests() async {
    if (!_available) return null;
    try {
      final snapshot = await firestore
          .collection('requests')
          .where('status', whereIn: const ['pending', 'offered'])
          .limit(100)
          .get(const GetOptions(source: Source.server));
      return snapshot.docs.map((doc) => <String, dynamic>{
        ...doc.data(),
        'id': doc.id,
      }).toList();
    } catch (_) { return null; }
  }

  Future<List<Map<String, dynamic>>> offersForRequest(String requestId) async {
    if (!_available) return [];
    try {
      final snapshot = await firestore
          .collection('offers')
          .where('request_id', isEqualTo: requestId)
          .get();
      return snapshot.docs.map((doc) => <String, dynamic>{...doc.data(), 'id': doc.id}).toList();
    } catch (_) { return []; }
  }

  Future<List<Map<String, dynamic>>> ownRequests() async {
    if (!_available || uid == null) return [];
    try {
      final snapshot = await firestore.collection('requests').where('customer_uid', isEqualTo: uid).get();
      return snapshot.docs.where((d) => const ['pending', 'offered'].contains(d.data()['status']))
        .map((d) => <String, dynamic>{...d.data(), 'id': d.id, 'title': d.data()['service'],
          'status': d.data()['is_sos'] == true ? 'Expressz rendelés közzétéve' : 'Függőben'}).toList();
    } catch (_) { return []; }
  }

  Future<List<Map<String, dynamic>>> ordersForCurrentUser() async {
    if (!_available || uid == null) return [];
    try {
      final snapshots = await Future.wait([
        firestore.collection('orders').where('customer_uid', isEqualTo: uid).get(),
        firestore.collection('orders').where('provider_uid', isEqualTo: uid).get(),
      ]);
      final byId = <String, Map<String, dynamic>>{};
      for (final snapshot in snapshots) {
        for (final doc in snapshot.docs) {
          byId[doc.id] = <String, dynamic>{...doc.data(), 'id': doc.id};
        }
      }
      return byId.values.toList();
    } catch (_) { return []; }
  }

  /// Atomically claims an SOS request. This prevents two providers on
  /// different phones from accepting the same urgent work.
  Future<Map<String, dynamic>?> claimSosRequest(
    String requestId,
    Map<String, dynamic> shown,
    Map<String, dynamic> provider,
  ) async {
    if (!_available) return null;
    if (uid == null) throw StateError('Jelentkezz be újra az elfogadáshoz.');
    try {
      return await firestore.runTransaction((transaction) async {
        final ref = firestore.collection('requests').doc(requestId);
        final snapshot = await transaction.get(ref);
        final data = snapshot.data();
        if (data == null || data['is_sos'] != true) throw StateError('A rendelés már nem elérhető.');
        if (data['status'] != 'pending') throw StateError('Ez a rendelés már nem nyitott.');
        if (data['customer_uid'] == uid) throw StateError('A saját rendelésedet nem fogadhatod el.');
        for (final key in ['listed_price', 'address', 'sos_expires_at', 'duration_minutes', 'service', 'note', 'area_sqm']) {
          if (data[key] != shown[key]) throw StateError('A munka adatai megváltoztak. Nézd át újra.');
        }
        if (data['claim_until'] is! Timestamp) {
          throw StateError('A megrendelőnek újra kell mentenie a munkadíjat.');
        }
        final deadline = DateTime.tryParse(data['sos_expires_at']?.toString() ?? '');
        if (deadline == null || !DateTime.now().isBefore(deadline)) {
          throw StateError('Lejárt a munka elfogadási határideje.');
        }
        final accepted = <String, dynamic>{
          ...data,
          ...provider,
          'provider_uid': uid,
          'status': 'Elfogadva',
          'sos_accepted_at': DateTime.now().toIso8601String(),
          'updated_at': FieldValue.serverTimestamp(),
        };
        transaction.update(ref, accepted);
        transaction.set(firestore.collection('orders').doc(requestId), accepted);
        return {...accepted, 'updated_at': DateTime.now().toIso8601String()};
      });
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') {
        throw StateError('A szerver nem engedélyezte az elfogadást.');
      }
      throw StateError('Az elfogadás sikertelen (${error.code}). Próbáld újra.');
    }
  }
}

