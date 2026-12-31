import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'ledger.dart';

/// IMEI: 15 digits + Luhn check (blueprint 9). Warning, not a block.
bool validImei(String imei) {
  final d = imei.replaceAll(RegExp(r'\D'), '');
  if (d.length != 15) return false;
  var sum = 0;
  for (var i = 0; i < 15; i++) {
    var n = int.parse(d[i]);
    if (i.isOdd) {
      n *= 2;
      if (n > 9) n -= 9;
    }
    sum += n;
  }
  return sum % 10 == 0;
}

/// Full health score (blueprint 8.1): age, limit, broken promises, growth.
Health healthFull({
  required int balancePaisa,
  required int creditLimitPaisa,
  required int daysSinceLastPayment,
  required int brokenPromises,
  required int avgDaysToPay,
}) {
  if (balancePaisa <= 0) return Health.green;
  var points = 0;
  if (creditLimitPaisa > 0 && balancePaisa > creditLimitPaisa) points += 3;
  if (daysSinceLastPayment > 30) points += 3;
  if (daysSinceLastPayment > 10) points += 1;
  points += brokenPromises * 2;
  if (avgDaysToPay > 30) points += 1;
  if (points >= 3) return Health.red;
  if (points >= 1) return Health.yellow;
  return Health.green;
}

String reminderText(String name, int balancePaisa, String tone, String shop) {
  final amt = formatRs(balancePaisa);
  switch (tone) {
    case 'firm':
      return 'Assalam-o-Alaikum $name, $shop se baqaya $amt kaafi din se baqi hai. Meherbani karke aaj ada kar dein. Shukriya.';
    case 'very_polite':
      return 'Assalam-o-Alaikum $name bhai, umeed hai khairiyat se honge. $shop par aap ka baqaya $amt hai, jab sahulat ho ada kar dijiye ga. JazakAllah.';
    default:
      return 'Assalam-o-Alaikum $name, $shop par aap ka baqaya $amt hai. Meherbani karke jald ada kar dein. Shukriya.';
  }
}

/// Best weekday to remind = customer's most common payment weekday.
int? bestReminderWeekday(List<int> paymentMsList) {
  if (paymentMsList.isEmpty) return null;
  final counts = <int, int>{};
  for (final ms in paymentMsList) {
    final wd = DateTime.fromMillisecondsSinceEpoch(ms).weekday;
    counts[wd] = (counts[wd] ?? 0) + 1;
  }
  return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
}

// ---- CSV (Excel-compatible) ----
String csvEscape(Object? v) {
  final s = '${v ?? ''}';
  return (s.contains(',') || s.contains('"') || s.contains('\n'))
      ? '"${s.replaceAll('"', '""')}"'
      : s;
}

String toCsv(List<List<Object?>> rows) =>
    rows.map((r) => r.map(csvEscape).join(',')).join('\r\n');

List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[], field = StringBuffer(), inQ = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (inQ) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQ = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"') {
      inQ = true;
    } else if (c == ',') {
      row.add(field.toString());
      field = StringBuffer();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(field.toString());
      field = StringBuffer();
      if (row.any((f) => f.trim().isNotEmpty)) rows.add(row);
      row = [];
    } else {
      field.write(c);
    }
  }
  row.add(field.toString());
  if (row.any((f) => f.trim().isNotEmpty)) rows.add(row);
  return rows;
}

/// Excel file (SpreadsheetML .xls) that Excel/LibreOffice open natively.
String toExcelXml(String sheet, List<List<Object?>> rows) {
  final b = StringBuffer(
      '<?xml version="1.0"?><Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet" xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet"><Worksheet ss:Name="$sheet"><Table>');
  for (final r in rows) {
    b.write('<Row>');
    for (final c in r) {
      final isNum = c is num;
      final v = '${c ?? ''}'.replaceAll('&', '&amp;').replaceAll('<', '&lt;');
      b.write(
          '<Cell><Data ss:Type="${isNum ? 'Number' : 'String'}">$v</Data></Cell>');
    }
    b.write('</Row>');
  }
  b.write('</Table></Worksheet></Workbook>');
  return b.toString();
}

// ---- Encrypted backup (.hpbackup) ----
// Key = PBKDF2-HMAC-SHA256(PIN/password, salt). Stream = HMAC-SHA256 counter
// keystream; encrypt-then-MAC. Wrong password fails MAC, never half-restores.
Uint8List _pbkdf2(String password, List<int> salt, int dkLen) {
  final out = BytesBuilder();
  var block = 1;
  while (out.length < dkLen) {
    var u = Hmac(sha256, utf8.encode(password))
        .convert([...salt, 0, 0, 0, block]).bytes;
    final t = List<int>.from(u);
    for (var i = 1; i < 20000; i++) {
      u = Hmac(sha256, utf8.encode(password)).convert(u).bytes;
      for (var j = 0; j < t.length; j++) t[j] ^= u[j];
    }
    out.add(t);
    block++;
  }
  return Uint8List.fromList(out.toBytes().sublist(0, dkLen));
}

Uint8List _crypt(List<int> data, List<int> key, List<int> nonce) {
  final out = Uint8List(data.length);
  var offset = 0, counter = 0;
  while (offset < data.length) {
    final block = Hmac(sha256, key).convert([...nonce, counter]).bytes;
    for (var i = 0; i < 32 && offset < data.length; i++, offset++) {
      out[offset] = data[offset] ^ block[i];
    }
    counter++;
  }
  return out;
}

String encryptBackup(String plainJson, String password) {
  final rnd = Random.secure();
  final salt = List.generate(16, (_) => rnd.nextInt(256));
  final nonce = List.generate(16, (_) => rnd.nextInt(256));
  final key = _pbkdf2(password, salt, 64);
  final cipher = _crypt(utf8.encode(plainJson), key.sublist(0, 32), nonce);
  final mac = Hmac(sha256, key.sublist(32)).convert(cipher).bytes;
  return jsonEncode({
    'format': 'hpbackup',
    'version': 1,
    'salt': base64Encode(salt),
    'nonce': base64Encode(nonce),
    'mac': base64Encode(mac),
    'data': base64Encode(cipher),
  });
}

String decryptBackup(String fileText, String password) {
  final j = jsonDecode(fileText) as Map<String, dynamic>;
  if (j['format'] != 'hpbackup') {
    throw const FormatException('Ye HisaabPro backup file nahi hai');
  }
  final salt = base64Decode(j['salt'] as String);
  final nonce = base64Decode(j['nonce'] as String);
  final cipher = base64Decode(j['data'] as String);
  final key = _pbkdf2(password, salt, 64);
  final mac = Hmac(sha256, key.sublist(32)).convert(cipher).bytes;
  if (base64Encode(mac) != j['mac']) {
    throw const FormatException('Password ghalat hai ya file kharab hai');
  }
  return utf8.decode(_crypt(cipher, key.sublist(0, 32), nonce));
}
