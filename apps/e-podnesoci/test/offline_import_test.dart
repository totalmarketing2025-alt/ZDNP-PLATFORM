import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:zdnp_e_podnesoci/src/offline_envelope.dart';
import 'package:zdnp_e_podnesoci/src/request_purpose.dart';

void main() {
  final record = <String,dynamic>{
    'offlineId': '0123456789abcdef0123456789abcdef',
    'offlineCreatedAt': '2026-12-15T12:00:00Z',
    'requestType': 'molba', 'otherRequestType': '',
    'applicantName': 'Тест Подносител', 'applicantId': '00123',
    'applicantSector': 'Зграда (затворено)', 'applicantWing': '1',
    'rightToRequest': 'yes', 'reportOrSanction': 'no', 'activeBan': 'unknown',
    'oneTimeVisit': false, 'noPreviousOneTimeVisit': false, 'lastOneTimeVisit': null,
    'body': 'Тест на шифрирана датотека.',
  };
  const password = 'test-passphrase-123456789';
  test('offline envelope round trip preserves identifiers and location', () async {
    final bytes = await Envelope.encrypt(record,password);
    final decoded = await Envelope.decrypt(bytes,password);
    validateOfflineRecord(decoded);
    expect(decoded,record);
  });
  test('legacy files without sector remain decryptable', () async {
    final legacy = Map<String,dynamic>.from(record)..remove('applicantSector');
    final decoded = await Envelope.decrypt(await Envelope.encrypt(legacy,password),password);
    validateOfflineRecord(decoded);
    expect(decoded.containsKey('applicantSector'),false);
    expect(decoded['offlineId'],record['offlineId']);
  });
  test('wrong password and changed MAC are rejected', () async {
    final bytes = await Envelope.encrypt(record,password);
    await expectLater(Envelope.decrypt(bytes,'wrong-password'),throwsFormatException);
    final envelope = jsonDecode(utf8.decode(bytes)) as Map<String,dynamic>;
    final mac = base64Decode(envelope['mac'] as String);
    mac[0] ^= 1;
    envelope['mac'] = base64Encode(mac);
    await expectLater(Envelope.decrypt(Uint8List.fromList(utf8.encode(jsonEncode(envelope))),password),throwsFormatException);
  });
  test('independently generated Windows-compatible V1 fixture decrypts', () async {
    const fixture = '{"format":"ZDNP-OFFLINE-V1","version":1,"kdf":"PBKDF2-HMAC-SHA256","iterations":210000,"cipher":"AES-256-CBC-PKCS7-HMAC-SHA256","salt":"AAECAwQFBgcICQoLDA0ODw==","iv":"EBESExQVFhcYGRobHB0eHw==","ciphertext":"WitbvY2VYKRQOxta0vz29fH8ORs+v6hqhRMysNylo4K6JBHLZUwEZ7WPuYG1PtAFIoYBHbiH8UcqtCG1PPHz4oEkebN4/sA3xxS45uGdTNvG86XfJX9k/i6iVp08s6wDWz5beW6OaHKihjknGKyHr8tb4t/VTPx7/or3iBeQfV/Ujhm/zVCCDs1xRxq2KUahm7Mrl1A19S5KmDOM2+x/6fz3a2r0q09R83TDTju7rKolCDHIKYENGVN3/3BNJL8AjvrpUaBqHk6MUodoc5ZG5JS1oHRGLCoT0pG+NwKjEDLWHrouKZjpBSOPryctvJQMilj/UPBOtgeHMCJWSUdMOEuaPDa7/fRDkZjAk4VaD5Bk5rvzQj95X2HaxlM6JteTrtQRrLWUOK4yRnSstl5lwsNe3Rq6RgM5LxC4/+FMi3b63XF2DWDKZLFjqRzD+9WJuz3ZIdXLlrL0Ug95ouUQwe5Sd6a6EQJeRifXIdQAzDn7WcC4cAJCwVF33USfrRFLYT8dS42oatw/j8mtFunzjJ/1fV07VX/xFWriO2dBItJ8Xd4NnZ/4VgAqn2FHBeZ6nKS9eqflyVYWxOLqv9F/Qw==","mac":"XTScovfVudDsF4BJUPPHkFTo+TOj7BO5GFRWJ+hYXmk="}';
    final decoded = await Envelope.decrypt(Uint8List.fromList(utf8.encode(fixture)),password);
    validateOfflineRecord(decoded);
    expect(decoded['applicantName'],'Тест Подносител');
    expect(decoded['applicantId'],'00123');
    expect(decoded['offlineCreatedAt'],'2026-12-15T12:00:00.0000000Z');
    expect(decoded.containsKey('applicantSector'),false);
  });
  test('item-entry encrypted record preserves purpose and integer quantity', () async {
    final item = {...record, 'purpose':'item_entry', 'itemName':'Тест предмет', 'itemQuantity':2};
    final decoded = await Envelope.decrypt(await Envelope.encrypt(item,password),password);
    validateOfflineRecord(decoded);
    validatePurposeRecord(decoded);
    expect(decoded, item);
    for (final quantity in [null, 0, -1, 1.5, '2', 1000001]) {
      expect(() => validatePurposeRecord({...decoded, 'itemQuantity':quantity}), throwsFormatException);
    }
    expect(() => validatePurposeRecord({...decoded, 'itemName':' '}), throwsFormatException);
    expect(() => validatePurposeRecord({...decoded, 'oneTimeVisit':true}), throwsFormatException);
    expect(() => validatePurposeRecord(record), throwsFormatException);
  });
  test('invalid structured record is rejected', () {
    expect(() => validateOfflineRecord({...record,'applicantId':'abc'}),throwsFormatException);
  });
}
