import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_backend.dart';

/// Firebase verifies every code. A six-digit string alone is not proof of
/// ownership. Legacy anonymous accounts are linked before a new UID is used.
class AccountAuth {
  // Opt-in only for an explicitly built, distributed test APK. Store builds
  // default to real Firebase Phone Auth and never accept the local code.
  static const testOtpEnabled = bool.fromEnvironment('TAKIMAKI_TEST_OTP');
  static const _testMarker = 'test_otp_verified';
  static bool acceptsTestCode(String code) =>
      testOtpEnabled && code.trim() == '123456';

  static Future<bool> canOpenSession() async {
    if (phoneVerified) return true;
    if (!testOtpEnabled) return false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_testMarker) != true) return false;
    if (!configured) return prefs.getString('registration_uid') == null;
    final user = auth.currentUser;
    return user != null && user.isAnonymous &&
        prefs.getString('registration_uid') == user.uid;
  }

  static Future<void> endSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_testMarker);
    // Keep this installation's anonymous Firebase UID on a test logout.
    // Firebase cannot recover an anonymous account after signing out.
    if (configured && !(testOtpEnabled && auth.currentUser?.isAnonymous == true)) {
      await auth.signOut();
    }
  }

  /// A test code authorizes only this installation's anonymous demo account.
  /// It never signs in to a phone-number identity or claims a verified phone.
  static Future<void> finishTest(String phone, String code, {required bool login, bool resetPin = false}) async {
    if (!acceptsTestCode(code)) throw StateError('Hibás tesztkód.');
    final prefs = await SharedPreferences.getInstance();
    final previousPhone = prefs.getString('registration_phone');
    if ((login || resetPin) && (prefs.getBool('registration_complete') != true || previousPhone != phone)) {
      throw StateError('Ezen a készüléken nincs ilyen tesztfiók. Regisztrálj először.');
    }
    if (previousPhone != null && previousPhone != phone && prefs.getBool('registration_complete') == true) {
      throw StateError('Ezen a készüléken másik tesztfiók aktív.');
    }
    if (resetPin) {
      if (!await canOpenSession()) throw StateError('Jelentkezz be újra a tesztfiókba.');
      return;
    }
    final first = prefs.getString('registration_first_name') ?? '';
    final last = prefs.getString('registration_last_name') ?? '';
    final email = prefs.getString('registration_email') ?? '';
    if (first.isEmpty || last.isEmpty || (!login && email.isEmpty)) {
      throw StateError('A profilhoz név és e-mail-cím szükséges. Indítsd el a regisztrációt.');
    }
    final backend = FirebaseBackend.instance;
    if (configured) {
      await backend.initialize();
      final user = auth.currentUser;
      if (user == null || !user.isAnonymous) {
        throw StateError('A tesztkód csak anonim tesztfiókkal használható.');
      }
      final previousUid = prefs.getString('registration_uid');
      if (previousUid != null && previousUid != user.uid) {
        throw StateError('A tesztfiók nem tartozik ehhez a készülékhez.');
      }
      await prefs.setString('registration_uid', user.uid);
      await backend.saveProfile({
        'first_name': first, 'last_name': last, 'email': email,
        'test_account': true,
        if (prefs.getString('profile_photo_b64') != null)
          'profile_photo_b64': prefs.getString('profile_photo_b64'),
      });
    } else if (prefs.getString('registration_uid') != null) {
      throw StateError('A meglévő tesztfiókhoz kapcsolódj a szerverhez.');
    }
    await prefs.setString('registration_phone', phone);
    await prefs.setBool(_testMarker, true);
  }

  static FirebaseAuth get auth => FirebaseAuth.instance;
  static bool get configured => Firebase.apps.isNotEmpty;

  static bool get phoneVerified => configured &&
      (auth.currentUser?.phoneNumber?.isNotEmpty ?? false);

  static Future<User> verify(String phone, PhoneAuthCredential credential) async {
    final existing = auth.currentUser;
    UserCredential result;
    if (existing != null && existing.isAnonymous) {
      try {
        result = await existing.linkWithCredential(credential);
      } on FirebaseAuthException catch (error) {
        if (error.code != 'credential-already-in-use' && error.code != 'account-exists-with-different-credential') rethrow;
        result = await auth.signInWithCredential(credential);
      }
    } else {
      result = await auth.signInWithCredential(credential);
    }
    final user = result.user;
    if (user == null || user.phoneNumber != phone) {
      throw StateError('A telefonszám ellenőrzése sikertelen.');
    }
    await FirebaseBackend.instance.initialize();
    return user;
  }

  /// Restore account identity, never merge local data belonging to a
  /// previously signed-in UID. First registration persists shared fields.
  static Future<void> finish(User user, {required bool login}) async {
    final backend = FirebaseBackend.instance;
    final prefs = await SharedPreferences.getInstance();
    final remote = (await backend.firestore.collection('users').doc(user.uid).get()).data();
    final oldUid = prefs.getString('registration_uid');
    final changedAccount = oldUid != null && oldUid != user.uid;
    if (changedAccount) {
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith('customer_') || key.startsWith('provider_') ||
            key.startsWith('local_chat_') || key.startsWith('registration_') ||
            key.startsWith('profile_') || key.startsWith('avatar_') ||
            key == 'active_role') {
          await prefs.remove(key);
        }
      }
    }
    if (remote != null && remote['first_name'] is String && remote['last_name'] is String) {
      for (final field in ['first_name', 'last_name']) {
        for (final role in ['registration', 'customer', 'provider']) {
          await prefs.setString('${role}_$field', remote[field] as String);
        }
      }
      final photo = remote['profile_photo_b64'];
      if (photo is String && photo.isNotEmpty) {
        await prefs.setString('profile_photo_b64', photo);
      }
      for (final field in ['customer_bio','provider_bio','customer_city','provider_city','provider_services','provider_availability_overrides']) {
        final value = remote[field];
        if (value is String) await prefs.setString(field, value);
      }
      if (remote['email'] is String) await prefs.setString('registration_email', remote['email'] as String);
    }
    final first = prefs.getString('registration_first_name') ?? '';
    final last = prefs.getString('registration_last_name') ?? '';
    final email = prefs.getString('registration_email') ?? '';
    if (first.isEmpty || last.isEmpty || email.isEmpty) {
      throw StateError('A profilhoz név és e-mail-cím szükséges. Indítsd el a regisztrációt.');
    }
    await backend.firestore.collection('users').doc(user.uid).set({
      'first_name': first, 'last_name': last, 'email': email,
      'phone': user.phoneNumber,
      if (prefs.getString('profile_photo_b64') != null)
        'profile_photo_b64': prefs.getString('profile_photo_b64'),
    }, SetOptions(merge: true));
    await prefs.remove(_testMarker);
    await prefs.setString('registration_uid', user.uid);
    await prefs.setString('registration_phone', user.phoneNumber!);
  }

  static Future<void> sendEmailVerification(String email) async {
    final user = auth.currentUser;
    if (user == null || user.phoneNumber == null) throw StateError('Előbb erősítsd meg a telefonszámod.');
    if (user.email == email) {
      if (!user.emailVerified) await user.sendEmailVerification();
    } else {
      await user.verifyBeforeUpdateEmail(email);
    }
  }
}
