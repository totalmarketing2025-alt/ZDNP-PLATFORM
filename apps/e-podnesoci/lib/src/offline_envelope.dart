import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:encrypt/encrypt.dart' as enc;

class Envelope {
  static const iterations = 210000, format = 'ZDNP-OFFLINE-V1';
  static final kdf = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 512);
  static Uint8List randomBytes(int count) {
    final r = Random.secure();
    return Uint8List.fromList(List.generate(count, (_) => r.nextInt(256)));
  }
  static List<int> makeMac(List<int> key, List<int> salt, List<int> iv, List<int> cipher) =>
    crypto.Hmac(crypto.sha256, key).convert([...utf8.encode(format), 0, ...salt, ...iv, ...cipher]).bytes;
  static bool equal(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var x = 0; for (var i = 0; i < a.length; i++) { x |= a[i] ^ b[i]; }
    return x == 0;
  }
  static Future<Uint8List> encrypt(Map<String, dynamic> record, String password) async {
    final salt = randomBytes(16), iv = randomBytes(16);
    final derived = await kdf.deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
    final key = await derived.extractBytes();
    final cipher = enc.Encrypter(enc.AES(enc.Key(Uint8List.fromList(key.sublist(0, 32))), mode: enc.AESMode.cbc, padding: 'PKCS7'));
    final encrypted = cipher.encryptBytes(utf8.encode(jsonEncode(record)), iv: enc.IV(iv)).bytes;
    final envelope = {'format': format, 'version': 1, 'kdf': 'PBKDF2-HMAC-SHA256',
      'iterations': iterations, 'cipher': 'AES-256-CBC-PKCS7-HMAC-SHA256',
      'salt': base64Encode(salt), 'iv': base64Encode(iv), 'ciphertext': base64Encode(encrypted),
      'mac': base64Encode(makeMac(key.sublist(32), salt, iv, encrypted))};
    return Uint8List.fromList(utf8.encode(jsonEncode(envelope)));
  }
  static Future<Map<String, dynamic>> decrypt(Uint8List bytes, String password) async {
    final envelope = jsonDecode(utf8.decode(bytes));
    if (envelope is! Map<String, dynamic> || envelope['format'] != format ||
        envelope['version'] != 1 || envelope['kdf'] != 'PBKDF2-HMAC-SHA256' ||
        envelope['iterations'] != iterations || envelope['cipher'] != 'AES-256-CBC-PKCS7-HMAC-SHA256') {
      throw const FormatException('Форматот не е поддржан.');
    }
    final salt = base64Decode(envelope['salt'] as String), iv = base64Decode(envelope['iv'] as String);
    final encrypted = base64Decode(envelope['ciphertext'] as String), supplied = base64Decode(envelope['mac'] as String);
    if (salt.length != 16 || iv.length != 16 || supplied.length != 32 || encrypted.isEmpty || encrypted.length % 16 != 0) {
      throw const FormatException('Датотеката е оштетена.');
    }
    final derived = await kdf.deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
    final key = await derived.extractBytes();
    if (!equal(makeMac(key.sublist(32), salt, iv, encrypted), supplied)) throw const FormatException('Погрешна лозинка или изменета датотека.');
    final cipher = enc.Encrypter(enc.AES(enc.Key(Uint8List.fromList(key.sublist(0, 32))), mode: enc.AESMode.cbc, padding: 'PKCS7'));
    final record = jsonDecode(utf8.decode(cipher.decryptBytes(enc.Encrypted(encrypted), iv: enc.IV(iv))));
    if (record is! Map<String, dynamic> || !{'molba', 'baranje'}.contains(record['requestType']) ||
        record['offlineId'] is! String || !RegExp(r'^[a-f0-9]{32}$').hasMatch(record['offlineId'].toString()) ||
        record['offlineCreatedAt'] is! String) {
      throw const FormatException('Податоците не се валидни.');
    }
    return record;
  }
}

/// Keep the original offline ID; only normalize the decoded location in memory.
void validateOfflineRecord(Map<String, dynamic> record) {
  final date = record['offlineCreatedAt'];
  final name = record['applicantName'];
  final id = record['applicantId'];
  final body = record['body'];
  if (date is! String || DateTime.tryParse(date) == null ||
      name is! String || name.trim().length < 3 || name.length > 120 ||
      id is! String || !RegExp(r'^\d{1,32}$').hasMatch(id) ||
      body is! String || body.trim().length < 10 || body.length > 6000 ||
      !['rightToRequest','reportOrSanction','activeBan'].every((k) =>
          ['yes','no','unknown'].contains(record[k])) ||
      record['oneTimeVisit'] is! bool || record['noPreviousOneTimeVisit'] is! bool) {
    throw const FormatException('Недостасуваат или се невалидни задолжителни податоци.');
  }
  final oneTime = record['oneTimeVisit'] == true;
  final noPrior = record['noPreviousOneTimeVisit'] == true;
  final last = record['lastOneTimeVisit'];
  final hasLast = last != null && last != '';
  if ((!oneTime && (noPrior || hasLast)) || (oneTime && noPrior && hasLast)) {
    throw const FormatException('Невалидни податоци за еднократна посета.');
  }
  if (oneTime && !noPrior) {
    if (last is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(last)) {
      throw const FormatException('Недостасува датум на последната посета.');
    }
    final parsed = DateTime.tryParse(last);
    if (parsed == null || parsed.toIso8601String().substring(0,10) != last) {
      throw const FormatException('Невалиден датум на последната посета.');
    }
  }
}
