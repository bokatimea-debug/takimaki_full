import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_backend.dart';

/// Firebase verifies every code. A six-digit string alone is not proof of
/// ownership. Legacy anonymous accounts are linked before a new UID is used.
class AccountAuth {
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
