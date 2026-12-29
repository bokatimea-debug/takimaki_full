import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/account_auth.dart';
import '../services/push_notifications.dart';
import '../services/pin_security.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';
import '../services/account_store.dart';
import '../widgets/onboarding_components.dart';
import 'registration_success_screen.dart';

class OtpVerifyScreen extends StatefulWidget {
  final String phone;

  const OtpVerifyScreen(this.phone, {super.key, this.login = false, this.resetPin = false});
  final bool login;
  final bool resetPin;

  @override
  State<OtpVerifyScreen> createState() => _OtpVerifyScreenState();
}

class _OtpVerifyScreenState extends State<OtpVerifyScreen> {
  final TextEditingController _otpCtrl = TextEditingController();
  bool _saving = false;
  bool _sending = false;
  String? _verificationId;
  int? _resendToken;
  bool _finished = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _sendCode(); });
  }

  void _error(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _sendCode() async {
    if (_sending || _saving || _finished) return;
    if (AccountAuth.testOtpEnabled) return;
    if (!AccountAuth.configured) {
      _error('Az SMS szolgáltatás jelenleg nem elérhető.');
      return;
    }
    setState(() { _sending = true; _verificationId = null; });
    try {
      await AccountAuth.auth.verifyPhoneNumber(
        phoneNumber: widget.phone,
        forceResendingToken: _resendToken,
        verificationCompleted: (credential) async {
          if (mounted && !_saving && !_finished) await _confirm(credential);
        },
        verificationFailed: (error) {
          if (mounted) setState(() => _sending = false);
          _error('Az SMS küldése sikertelen (${error.code}).');
        },
        codeSent: (id, token) {
          if (mounted) setState(() { _verificationId = id; _resendToken = token; _sending = false; });
        },
        codeAutoRetrievalTimeout: (id) {
          if (mounted) setState(() { _verificationId = id; _sending = false; });
        },
      );
    } catch (_) {
      if (mounted) setState(() => _sending = false);
      _error('Az SMS küldése nem sikerült. Próbáld újra.');
    }
  }

  bool get _valid => RegExp(r'^\d{6}$').hasMatch(_otpCtrl.text.trim());

  @override
  void dispose() {
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_saving || !_valid) return;
    if (AccountAuth.testOtpEnabled) {
      await _confirm(null);
      return;
    }
    if (_verificationId == null) return;
    await _confirm(PhoneAuthProvider.credential(
      verificationId: _verificationId!, smsCode: _otpCtrl.text.trim()));
  }

  Future<void> _confirm(PhoneAuthCredential? credential) async {
    if (_saving || _finished || !mounted) return;
    setState(() => _saving = true);
    try {
      if (await AccountStore.blockedUntilFor(widget.phone) != null) {
        throw StateError('Ezzel a telefonszámmal jelenleg nem regisztrálhatsz.');
      }
      if (AccountAuth.testOtpEnabled) {
        await AccountAuth.finishTest(widget.phone, _otpCtrl.text,
          login: widget.login, resetPin: widget.resetPin);
        if (widget.resetPin) {
          if (!mounted) return;
          _finished = true;
          Navigator.pop(context, true);
          return;
        }
      } else {
      if (credential == null) throw StateError('Kérj új SMS-kódot.');
      if (widget.resetPin) {
        final user = AccountAuth.auth.currentUser;
        if (user == null || user.phoneNumber != widget.phone) throw StateError('Jelentkezz be újra.');
        await user.reauthenticateWithCredential(credential);
        if (!mounted) return;
        _finished = true;
        Navigator.pop(context, true);
        return;
      }
      final user = await AccountAuth.verify(widget.phone, credential);
      await AccountAuth.finish(user, login: widget.login);
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('registration_complete', true);
      await AccountStore.markRegistrationCompleted();
      if (widget.login && mounted && !await PinSecurity.confirm(context, login: true)) {
        await prefs.setBool('session_active', false);
        return;
      }
      await prefs.setBool('session_active', true);
      if (!prefs.containsKey('customer_trial_started_at')) {
        await prefs.setString('customer_trial_started_at', DateTime.now().toIso8601String());
      }
      PushNotifications.initialize();
      if (!mounted) return;
      if (!widget.login && !await PinSecurity.hasPin() && mounted) {
        final wantPin = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
          title: const Text('Szeretnél PIN-kódot?'),
          content: const Text('A PIN beállítása választható, és később módosítható.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Most nem')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Beállítom')),
          ],
        ));
        if (wantPin == true && mounted) await PinSecurity.setup(context);
      }
      if (!mounted) return;
      _finished = true;
      if (widget.login) {
        Navigator.pushNamedAndRemoveUntil(context, '/role_select', (route) => false);
      } else {
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const RegistrationSuccessScreen()));
      }
    } on FirebaseAuthException catch (error) {
      _error('A kód ellenőrzése sikertelen (${error.code}).');
    } on StateError catch (error) {
      _error(error.message.toString());
    } catch (_) {
      _error('A hitelesítés vagy profilmentés nem sikerült. Próbáld újra.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Telefonszám ellenőrzése')),
        body: OnboardingBody(
          children: [
            const OnboardingSteps(current: 1),
            OnboardingHeading(
              title: AccountAuth.testOtpEnabled ? 'Írd be a tesztkódot' : 'Írd be az SMS-kódot',
              subtitle: AccountAuth.testOtpEnabled
                  ? 'Tesztverzió: nem küldünk SMS-t.'
                  : 'A 6 jegyű kódot erre a számra küldtük:\n${widget.phone}',
            ),
            OnboardingCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.sms_outlined, color: takiOrange, size: 24),
                      SizedBox(width: 10),
                      Text(
                        'Ellenőrző kód',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _otpCtrl,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 6,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 7,
                      color: takiNavy,
                    ),
                    decoration: onboardingField(hint: '••••••').copyWith(
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (!AccountAuth.testOtpEnabled) Center(child: TextButton(
                    onPressed: _sending || _saving ? null : _sendCode,
                    child: Text(_sending ? 'SMS küldése…' : 'Kód újraküldése',
                      style: const TextStyle(color: Colors.white)),
                  )),
                ],
              ),
            ),
            OnboardingButton(
              label: 'Tovább',
              onPressed: _valid && (AccountAuth.testOtpEnabled || _verificationId != null) ? _verify : null,
              loading: _saving,
            ),
          ],
        ),
      );
}

