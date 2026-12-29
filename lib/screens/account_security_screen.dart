import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/account_auth.dart';
import '../services/pin_security.dart';
import '../widgets/taki_app_bar.dart';
import 'otp_verify_screen.dart';

class AccountSecurityScreen extends StatefulWidget {
  const AccountSecurityScreen({super.key});
  @override
  State<AccountSecurityScreen> createState() => _AccountSecurityScreenState();
}

class _AccountSecurityScreenState extends State<AccountSecurityScreen> {
  final _email = TextEditingController();
  String _mode = 'off';
  bool _hasPin = false, _verifiedEmail = false, _verifiedPhone = false, _testSession = false, _busy = false;
  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _email.dispose(); super.dispose(); }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final pin = await PinSecurity.hasPin();
    if (AccountAuth.configured) {
      try { await AccountAuth.auth.currentUser?.reload(); } catch (_) {}
    }
    final testSession = AccountAuth.testOtpEnabled && await AccountAuth.canOpenSession() && !AccountAuth.phoneVerified;
    if (!mounted) return;
    final user = AccountAuth.configured ? AccountAuth.auth.currentUser : null;
    setState(() {
      _email.text = user?.email ?? prefs.getString('registration_email') ?? '';
      _verifiedEmail = user?.emailVerified == true && user?.email == _email.text.trim();
      _verifiedPhone = AccountAuth.phoneVerified;
      _testSession = testSession;
      _hasPin = pin; _mode = pin ? prefs.getString(PinSecurity.modeKey) ?? 'orders' : 'off';
    });
  }

  void _notice(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _sendEmail() async {
    if (_busy) return;
    final email = _email.text.trim();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      _notice('Érvényes e-mail-cím szükséges.'); return;
    }
    if (!AccountAuth.phoneVerified) { _notice('Előbb erősítsd meg a telefonszámot.'); return; }
    setState(() => _busy = true);
    try {
      await AccountAuth.sendEmailVerification(email);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('registration_email', email);
      _notice('A megerősítő levelet elküldtük.');
    } catch (_) { _notice('A levél küldése sikertelen. Próbáld újra.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _changePin({bool reset = false}) async {
    if (reset) {
      final prefs = await SharedPreferences.getInstance();
      final phone = _testSession ? prefs.getString('registration_phone') : (AccountAuth.configured ? AccountAuth.auth.currentUser?.phoneNumber : null);
      if (!mounted) return;
      if (phone == null) { _notice('A PIN visszaállításához hitelesített telefon szükséges.'); return; }
      final confirmed = await Navigator.push<bool>(context, MaterialPageRoute(
        builder: (_) => OtpVerifyScreen(phone, resetPin: true)));
      if (confirmed != true) return;
    } else if (_hasPin && !await PinSecurity.confirm(context, force: true)) {
      return;
    }
    if (mounted && await PinSecurity.setup(context)) await _load();
  }

  Future<void> _changeMode(String mode) async {
    if (_hasPin && !await PinSecurity.confirm(context, force: true)) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PinSecurity.modeKey, mode);
    if (mounted) setState(() => _mode = mode);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: TakiAppBar(title: const Text('Fiókbiztonság')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      ListTile(leading: Icon(_verifiedPhone ? Icons.verified : Icons.phone_outlined),
        title: const Text('Telefonszám'), subtitle: Text(_verifiedPhone ? 'Megerősítve' : _testSession ? 'Tesztkód – nem SMS-hitelesítés' : 'Nincs megerősítve')),
      TextField(controller: _email, keyboardType: TextInputType.emailAddress,
        decoration: const InputDecoration(labelText: 'E-mail-cím')),
      Text(_verifiedEmail ? 'E-mail-cím megerősítve' : 'E-mail-cím még nincs megerősítve'),
      FilledButton(onPressed: _busy ? null : _sendEmail, child: const Text('Megerősítő levél küldése')),
      TextButton(onPressed: _load, child: const Text('Megerősítés ellenőrzése')),
      const Divider(),
      const Text('PIN-kód', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
      OutlinedButton(onPressed: () => _changePin(), child: Text(_hasPin ? 'PIN módosítása' : 'PIN beállítása')),
      if (_hasPin) ...[
        DropdownButtonFormField<String>(
          value: _mode,
          decoration: const InputDecoration(labelText: 'PIN kérése'),
          items: const [
            DropdownMenuItem(value: 'off', child: Text('Kikapcsolva')),
            DropdownMenuItem(value: 'orders', child: Text('Megrendeléseknél')),
            DropdownMenuItem(value: 'always', child: Text('Belépéskor és megrendeléseknél')),
          ],
          onChanged: (value) { if (value != null) _changeMode(value); },
        ),
        TextButton(onPressed: () => _changePin(reset: true), child: const Text('Elfelejtettem a PIN-kódot')),
      ],
    ]),
  );
}
