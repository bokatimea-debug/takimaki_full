import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device-local app lock. Firebase phone authentication remains the account
/// security boundary; the optional PIN is stored in encrypted OS storage.
class PinSecurity {
  static const _storage = FlutterSecureStorage();
  static const modeKey = 'app_pin_mode';
  static String _key(String uid) => 'takimaki_pin_$uid';
  static String _attempts(String uid) => 'takimaki_pin_attempts_$uid';
  static String _blocked(String uid) => 'takimaki_pin_blocked_$uid';
  // Legacy 'orders' PINs now protect login only. No ordinary order action
  // can trigger the PIN dialog, even if an old caller omits arguments.
  static bool requiresPrompt(String mode, {bool login = false, bool force = false}) =>
      force || (login && (mode == 'always' || mode == 'orders'));
  static bool valid(String pin) => RegExp(r'^\d{6}$').hasMatch(pin);

  static Future<String?> _uid() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('registration_uid');
  }

  static Future<bool> hasPin() async {
    final uid = await _uid();
    if (uid == null) return false;
    return await _storage.read(key: _key(uid)) != null;
  }

  static Future<bool> setup(BuildContext context) async {
    final uid = await _uid();
    if (uid == null || !context.mounted) return false;
    final value = await _prompt(context, create: true);
    if (value == null) return false;
    await _storage.write(key: _key(uid), value: value);
    await _storage.delete(key: _attempts(uid));
    await _storage.delete(key: _blocked(uid));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(modeKey, 'always');
    return true;
  }

  static Future<void> disable() async {
    final uid = await _uid();
    if (uid != null) {
      await _storage.delete(key: _key(uid));
      await _storage.delete(key: _attempts(uid));
      await _storage.delete(key: _blocked(uid));
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(modeKey, 'off');
  }

  static Future<bool> confirm(BuildContext context, {bool login = false, bool force = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final uid = prefs.getString('registration_uid');
    final mode = prefs.getString(modeKey) ?? 'off';
    if (uid == null || !requiresPrompt(mode, login: login, force: force)) return true;
    final saved = await _storage.read(key: _key(uid));
    if (saved != null && login && mode == 'orders') {
      await prefs.setString(modeKey, 'always');
    }
    if (saved == null) return !force;
    final until = DateTime.tryParse(await _storage.read(key: _blocked(uid)) ?? '');
    if (!context.mounted) return false;
    if (until != null && until.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Túl sok hibás PIN. Próbáld újra később, vagy állítsd vissza SMS-sel.')));
      return false;
    }
    final pin = await _prompt(context);
    if (pin == null) return false;
    if (pin == saved) {
      await _storage.delete(key: _attempts(uid));
      await _storage.delete(key: _blocked(uid));
      return true;
    }
    final attempts = (int.tryParse(await _storage.read(key: _attempts(uid)) ?? '') ?? 0) + 1;
    await _storage.write(key: _attempts(uid), value: (attempts >= 5 ? 0 : attempts).toString());
    if (attempts >= 5) await _storage.write(key: _blocked(uid), value: DateTime.now().add(const Duration(minutes: 5)).toIso8601String());
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Hibás PIN-kód.')));
    return false;
  }

  static Future<String?> _prompt(BuildContext context, {bool create = false}) async {
    final first = TextEditingController(), second = TextEditingController();
    String? error;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
        Widget field(TextEditingController controller, String label) => TextField(
          controller: controller, obscureText: true, keyboardType: TextInputType.number,
          maxLength: 6, inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: label, counterText: ''),
        );
        return AlertDialog(
          title: Text(create ? '6 jegyű PIN beállítása' : 'PIN-kód megadása'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            field(first, 'PIN-kód'),
            if (create) field(second, 'PIN megismétlése'),
            if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Mégse')),
            FilledButton(onPressed: () {
              if (!valid(first.text) || (create && first.text != second.text)) {
                update(() => error = 'Adj meg két egyező, 6 jegyű PIN-kódot.'); return;
              }
              Navigator.pop(ctx, first.text);
            }, child: const Text('Rendben')),
          ],
        );
      }),
    );
    // Let the pop animation release the controllers before disposing them.
    WidgetsBinding.instance.addPostFrameCallback((_) { first.dispose(); second.dispose(); });
    return result;
  }
}
