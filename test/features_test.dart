import 'package:flutter_test/flutter_test.dart';
import 'package:hisaabpro/core/extra.dart';
import 'package:hisaabpro/core/ledger.dart';
import 'package:hisaabpro/core/voice.dart';

void main() {
  group('Urdu number parser', () {
    final cases = {
      'paanch sau': 500, 'dhai sau': 250, 'derh hazar': 1500,
      'sawa sau': 125, 'paune do sau': 175, 'do hazar paanch sau': 2500,
      'aik lakh': 100000, 'tees': 30, '500': 500, 'پانچ سو': 500,
      'Ahmed ne hazar rupay diye': 1000,
    };
    cases.forEach((k, v) => test(k, () => expect(parseUrduNumber(k), v)));
  });
  test('intent detection', () {
    expect(detectIntent('Ahmed ne paanch sau ka saman udhaar liya'),
        VoiceIntent.creditSale);
    expect(detectIntent('Bilal ne hazar rupay diye'), VoiceIntent.payment);
    expect(detectIntent('aaj ka kharcha teen sau chai'), VoiceIntent.expense);
    expect(detectIntent('do charger cash'), VoiceIntent.cashSale);
  });
  test('voice draft matching', () {
    final d = parseVoice('Ahmed ne paanch sau ka charger udhaar liya',
        ['Charger', 'Cheeni'], ['Ahmed Raza', 'Bilal']);
    expect(d.intent, VoiceIntent.creditSale);
    expect(d.amountRupees, 500);
    expect(d.itemIndex, 0);
    expect(d.customerIndex, 0);
    expect(d.confidence, greaterThan(0.75));
  });
  test('imei luhn', () {
    expect(validImei('490154203237518'), isTrue);
    expect(validImei('490154203237519'), isFalse);
    expect(validImei('123'), isFalse);
  });
  test('csv round trip', () {
    final rows = [
      ['name', 'price'],
      ['Cheeni, 1kg', '145'],
      ['Quote "x"', '10'],
    ];
    expect(parseCsv(toCsv(rows)), rows);
  });
  test('encrypted backup round trip + wrong password fails', () {
    final enc = encryptBackup('{"app":"hisaabpro","x":1}', 'secret123');
    expect(decryptBackup(enc, 'secret123'), '{"app":"hisaabpro","x":1}');
    expect(() => decryptBackup(enc, 'wrong'), throwsFormatException);
  });
  test('health full with broken promises', () {
    expect(
        healthFull(
            balancePaisa: 100000,
            creditLimitPaisa: 0,
            daysSinceLastPayment: 5,
            brokenPromises: 2,
            avgDaysToPay: 10),
        Health.red);
    expect(
        healthFull(
            balancePaisa: 0,
            creditLimitPaisa: 0,
            daysSinceLastPayment: 99,
            brokenPromises: 5,
            avgDaysToPay: 99),
        Health.green);
  });
  test('reminder + best weekday', () {
    expect(reminderText('Ahmed', 350000, 'polite', 'Al-Noor'),
        contains('Rs 3,500'));
    final fri = DateTime(2026, 1, 2).millisecondsSinceEpoch; // Friday
    expect(bestReminderWeekday([fri, fri]), DateTime.friday);
  });
}
