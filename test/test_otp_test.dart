import 'package:flutter_test/flutter_test.dart';
import 'package:takimaki_full/services/account_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('technical code is accepted only in explicitly enabled test builds', () {
    expect(AccountAuth.acceptsTestCode('123456'), AccountAuth.testOtpEnabled);
    expect(AccountAuth.acceptsTestCode('654321'), false);
  });
  test('test account is limited to this installation, and wrong codes fail', () async {
    SharedPreferences.setMockInitialValues({
      'registration_first_name': 'Test',
      'registration_last_name': 'User',
      'registration_email': 'test@example.com',
    });
    if (!AccountAuth.testOtpEnabled) {
      await expectLater(AccountAuth.finishTest('+36301234567', '123456', login: false), throwsStateError);
      expect(await AccountAuth.canOpenSession(), false);
      return;
    }
    await expectLater(AccountAuth.finishTest('+36301234567', '654321', login: false), throwsStateError);
    await expectLater(AccountAuth.finishTest('+36301234567', '123456', login: true), throwsStateError);
    await AccountAuth.finishTest('+36301234567', '123456', login: false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('registration_complete', true);
    expect(await AccountAuth.canOpenSession(), true);
    expect(AccountAuth.phoneVerified, false);
    await AccountAuth.endSession();
    expect(await AccountAuth.canOpenSession(), false);
    await AccountAuth.finishTest('+36301234567', '123456', login: true);
    await expectLater(AccountAuth.finishTest('+36301234568', '123456', login: true), throwsStateError);
  });
}
