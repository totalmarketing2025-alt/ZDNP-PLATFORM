import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'request_purpose.dart';

const apiBase = String.fromEnvironment('ZDNP_API_BASE_URL',
  defaultValue: 'https://zdnp-e-podnesoci-app-api.totalmarketing2025.workers.dev');
const sourceRoles = {'closed_unit', 'open_unit', 'semi_open_unit', 'female_unit', 'internal_clinic', 'social_service', 'admission_unit'};

const institutionSectors = <String, List<String>>{
  'Зграда (затворено)': ['1','2','3','4','5','6','7','8','9','Хашко крило','Изолација','Самици','Амбуланта / старечко','ДН-посети'],
  'Полуотворено одделение': ['A1','A2','B1','B2','Самица'],
  'Отворено одделение': ['Без крило'],
  'Женско одделение': ['Без крило'],
};
bool validLocation(Object? sector, Object? wing) =>
    sector is String && wing is String && (institutionSectors[sector]?.contains(wing) ?? false);

Future<bool> completeLegacyLocation(BuildContext context, Map<String, dynamic> record) async {
  if (validLocation(record['applicantSector'], record['applicantWing'])) return true;
  String? sector, wing;
  final oldWing = record['applicantWing']?.toString() ?? '';
  final result = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(
    builder: (context, update) => AlertDialog(
      title: const Text('Усогласи сектор и крило'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Стара ознака: $oldWing. Избери точна локација за овој поднесок.'),
        DropdownButton<String>(isExpanded: true, value: sector, hint: const Text('Сектор'),
          items: institutionSectors.keys.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
          onChanged: (s) => update(() { sector = s; final choices = institutionSectors[s] ?? []; wing = choices.length == 1 ? choices.first : null; })),
        DropdownButton<String>(isExpanded: true, value: wing, hint: const Text('Крило'),
          items: (institutionSectors[sector] ?? []).map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
          onChanged: (s) => update(() => wing = s)),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Прескокни')),
        FilledButton(onPressed: validLocation(sector, wing) ? () => Navigator.pop(context, true) : null, child: const Text('Потврди')),
      ],
    ),
  ));
  if (result != true) return false;
  record['applicantSector'] = sector;
  record['applicantWing'] = wing;
  return true;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OfflineApp());
}

class OfflineApp extends StatelessWidget {
  const OfflineApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ZDNP · е‑Поднесоци офлајн',
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF167B72)), useMaterial3: true),
    home: const HomePage(),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(), id = TextEditingController(),
      body = TextEditingController();
  String? sector, wing;
  int locationGeneration = 0;
  String type = 'molba', right = 'unknown', sanction = 'unknown', ban = 'unknown';
  bool oneTime = false, noPrior = false, busy = false;
  String? purpose;
  final itemName = TextEditingController(), itemQuantity = TextEditingController();
  DateTime? lastVisit;

  @override
  void dispose() { name.dispose(); id.dispose(); body.dispose(); itemName.dispose(); itemQuantity.dispose(); super.dispose(); }

  void show(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String? requiredValue(String? value, [int min = 1]) =>
      (value ?? '').trim().length < min ? 'Пополнете го ова поле.' : null;

  Widget answer(String title, String value, ValueChanged<String> changed) =>
      DropdownButtonFormField<String>(
        initialValue: value,
        decoration: InputDecoration(labelText: title),
        items: const [
          DropdownMenuItem(value: 'yes', child: Text('Да')),
          DropdownMenuItem(value: 'no', child: Text('Не')),
          DropdownMenuItem(value: 'unknown', child: Text('Непознато')),
        ],
        onChanged: (next) => changed(next ?? 'unknown'),
      );

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    if (!validLocation(sector, wing)) { show('Избери сектор и крило.'); return; }
    if (oneTime && !noPrior && lastVisit == null) { show('Избери датум на последната посета.'); return; }
    setState(() => busy = true);
    try {
      final pair = await passwordDialog(context);
      if (pair == null) return;
      if (pair.$1.length < 16 || pair.$1 != pair.$2) { show('Лозинките мора да се совпаднат и да имаат најмалку 16 знаци.'); return; }
      final record = <String, dynamic>{
        'offlineId': randomHex(16),
        'offlineCreatedAt': DateTime.now().toUtc().toIso8601String(),
        'requestType': type,
        'purpose': purpose!,
        'itemName': purpose == 'item_entry' ? itemName.text.trim() : '',
        'itemQuantity': purpose == 'item_entry' ? int.parse(itemQuantity.text.trim()) : null,
        'otherRequestType': '',
        'applicantName': name.text.trim(),
        'applicantId': id.text.trim(),
        'applicantSector': sector!,
        'applicantWing': wing!,
        'rightToRequest': right,
        'reportOrSanction': sanction,
        'activeBan': ban,
        'oneTimeVisit': oneTime,
        'noPreviousOneTimeVisit': oneTime && noPrior,
        'lastOneTimeVisit': oneTime && !noPrior && lastVisit != null ? dateOnly(lastVisit!) : null,
        'body': body.text.trim(),
      };
      final bytes = await Envelope.encrypt(record, pair.$1);
      final filename = 'ZDNP-' + type + '-' + record['offlineId'].toString() + '.zdnp';
      final saved = await FilePicker.saveFile(
        fileName: filename, bytes: bytes, mimeType: 'application/vnd.zdnp.offline',
        dialogTitle: 'Избери папка или USB за шифрираната датотека',
      );
      if (saved == null) return;
      show('Шифрираната датотека е зачувана на избраната локација.');
      form.currentState!.reset(); name.clear(); id.clear(); body.clear(); itemName.clear(); itemQuantity.clear();
      setState(() { locationGeneration++; sector = null; wing = null; type = 'molba'; right = 'unknown'; sanction = 'unknown'; ban = 'unknown'; purpose = null; oneTime = false; noPrior = false; lastVisit = null; });
    } catch (e) { show('Зачувувањето не успеа: ' + e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> chooseDate() async {
    final now = DateTime.now();
    final value = await showDatePicker(context: context, initialDate: lastVisit ?? now,
      firstDate: DateTime(now.year - 30), lastDate: now);
    if (value != null) setState(() => lastVisit = value);
  }

  Widget offlineForm() => Form(key: form, child: ListView(padding: const EdgeInsets.all(16), children: [
    const Card(color: Color(0xFFFFF3D6), child: Padding(padding: EdgeInsets.all(14),
      child: Text('Работи без интернет. Податоците се шифрираат пред да се зачуваат на избрана папка или USB.'))),
    const SizedBox(height: 10),
    DropdownButtonFormField<String>(initialValue: type, decoration: const InputDecoration(labelText: 'Вид на поднесок'),
      items: const [DropdownMenuItem(value: 'molba', child: Text('Молба')), DropdownMenuItem(value: 'baranje', child: Text('Барање'))],
      onChanged: (v) => setState(() => type = v ?? 'molba')),
    const SizedBox(height: 10),
    TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Име и презиме на подносителот'), validator: (v) => requiredValue(v, 3)),
    const SizedBox(height: 10),
    TextFormField(controller: id, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'ID број на подносителот'),
      validator: (v) => RegExp(r'^\d{1,32}$').hasMatch(v?.trim() ?? '') ? null : 'Внеси ID број со цифри.'),
    const SizedBox(height: 10),
    DropdownButtonFormField<String>(
      key: ValueKey('sector-$locationGeneration'), isExpanded: true, initialValue: sector, decoration: const InputDecoration(labelText: 'Сектор'),
      items: institutionSectors.keys.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
      validator: (s) => s == null ? 'Избери сектор.' : null,
      onChanged: (s) => setState(() { sector = s; final choices = institutionSectors[s] ?? []; wing = choices.length == 1 ? choices.first : null; })),
    const SizedBox(height: 10),
    DropdownButtonFormField<String>(
      key: ValueKey('wing-$locationGeneration-$sector'), isExpanded: true, initialValue: wing, decoration: const InputDecoration(labelText: 'Крило / одделение'),
      items: (institutionSectors[sector] ?? []).map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
      validator: (s) => s == null ? 'Избери крило.' : null,
      onChanged: (s) => setState(() => wing = s)),
    const SizedBox(height: 8),
    answer('Дали има право на барањето?', right, (v) => setState(() => right = v)),
    answer('Дали е под извештај или санкција?', sanction, (v) => setState(() => sanction = v)),
    answer('Дали има активни забрани?', ban, (v) => setState(() => ban = v)),
    PurposeFields(key: ValueKey('purpose-$locationGeneration'), purpose: purpose, itemName: itemName, quantity: itemQuantity,
      onChanged: (v) => setState(() { purpose = v; oneTime = v == 'one_time_visit'; if (!oneTime) { noPrior = false; lastVisit = null; } })),
    if (oneTime) CheckboxListTile(title: const Text('Нема претходна еднократна посета'), value: noPrior,
      onChanged: (v) => setState(() { noPrior = v ?? false; if (noPrior) lastVisit = null; })),
    if (oneTime && !noPrior) OutlinedButton.icon(onPressed: chooseDate,
      icon: const Icon(Icons.calendar_month),
      label: Text(lastVisit == null ? 'Датум на последната посета' : 'Последна посета: ' + dateOnly(lastVisit!))),
    const SizedBox(height: 10),
    TextFormField(controller: body, minLines: 4, maxLines: 8, maxLength: 6000,
      decoration: const InputDecoration(labelText: 'Забелешка / образложение', alignLabelWithHint: true),
      validator: (v) => requiredValue(v, 10)),
    const SizedBox(height: 12),
    FilledButton.icon(onPressed: busy ? null : save,
      icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_alt),
      label: Text(busy ? 'Се шифрира…' : 'Зачувај шифрирана датотека')),
    const Text('Лозинката за датотеката е посебна од лозинката за најава. Зачувај ја одделно.'),
  ]));

  @override
  Widget build(BuildContext context) => DefaultTabController(length: 2, child: Scaffold(
    appBar: AppBar(title: const Text('ZDNP · е‑Поднесоци'),
      bottom: const TabBar(tabs: [Tab(icon: Icon(Icons.edit_document), text: 'Офлајн внес'), Tab(icon: Icon(Icons.upload_file), text: 'Испрати')])),
    body: TabBarView(children: [offlineForm(), UploadPage(onMessage: show)]),
  ));
}

class UploadPage extends StatefulWidget {
  const UploadPage({super.key, required this.onMessage});
  final ValueChanged<String> onMessage;
  @override
  State<UploadPage> createState() => _UploadPageState();
}

class _UploadPageState extends State<UploadPage> {
  bool busy = false;
  String status = 'Избери .zdnp датотеки од USB или друга локација.';
  Future<void> upload() async {
    if (busy) return;
    final selection = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['zdnp']);
    if (selection.isEmpty) return;
    final auth = await uploadDialog(context);
    if (auth == null) return;
    setState(() { busy = true; status = 'Се најавувам…'; });
    final api = Api();
    var sent = 0, duplicates = 0;
    final errors = <String>[];
    try {
      await api.login(auth.$1, auth.$2);
      final me = await api.me();
      if (!sourceRoles.contains(me['role'])) throw const ApiError('Потребна е овластена сметка од одделение или служба.');
      if (me['mustChangePassword'] == true) throw const ApiError('Прво смени ја почетната лозинка во главната апликација, па обиди се повторно.');
      for (final file in selection) {
        try {
          final bytes = await file.readAsBytes();
          if (bytes.length > 262144) throw const FormatException('Датотеката е преголема.');
          final record = await Envelope.decrypt(bytes, auth.$3);
          if (!mounted) return;
          if (!await completeLegacyPurpose(context, record)) throw const FormatException('Намената не е потврдена.');
          if (!mounted) return;
          if (!await completeLegacyLocation(context, record)) {
            throw const FormatException('Не е избран сектор/крило; датотеката не е испратена.');
          }
          final result = await api.submit(record);
          if (result['duplicate'] == true) { duplicates++; } else { sent++; }
        } catch (e) { errors.add(file.name + ': ' + e.toString()); }
        if (mounted) setState(() => status = 'Нови: ' + sent.toString() + ' · Дупликати: ' + duplicates.toString() + ' · Грешки: ' + errors.length.toString());
      }
      widget.onMessage('Завршено. Нови: ' + sent.toString() + ', дупликати: ' + duplicates.toString());
    } catch (e) { if (mounted) setState(() => status = 'Не успеа: ' + e.toString()); }
    finally { api.dispose(); if (mounted) setState(() => busy = false); }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
    const Card(child: Padding(padding: EdgeInsets.all(14),
      child: Text('Избери шифрирани датотеки, најави се со овластена сметка од одделение или интерна амбуланта и внеси ја лозинката на датотеката.'))),
    const SizedBox(height: 12),
    FilledButton.icon(onPressed: busy ? null : upload, icon: const Icon(Icons.folder_open),
      label: Text(busy ? 'Се испраќа…' : 'Избери .zdnp датотеки')),
    const SizedBox(height: 16),
    SelectableText(status),
    const Text('Оригиналните датотеки не се бришат. Повторното испраќање на ист фајл не создава дупликат.'),
  ]);
}

Future<(String, String)?> passwordDialog(BuildContext context) async {
  final a = TextEditingController(), b = TextEditingController();
  final result = await showDialog<(String, String)>(context: context, builder: (context) => AlertDialog(
    title: const Text('Лозинка за шифрирање'),
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('Најмалку 16 знаци. Не ја губи и зачувај ја одделно од USB.'),
      TextField(controller: a, obscureText: true, decoration: const InputDecoration(labelText: 'Лозинка')),
      TextField(controller: b, obscureText: true, decoration: const InputDecoration(labelText: 'Повтори ја лозинката')),
    ]),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Откажи')),
      FilledButton(onPressed: () => Navigator.pop(context, (a.text, b.text)), child: const Text('Продолжи'))],
  ));
  a.dispose(); b.dispose(); return result;
}

Future<(String, String, String)?> uploadDialog(BuildContext context) async {
  final user = TextEditingController(), account = TextEditingController(), file = TextEditingController();
  final result = await showDialog<(String, String, String)>(context: context, builder: (context) => AlertDialog(
    title: const Text('Најава за испраќање'),
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: user, decoration: const InputDecoration(labelText: 'Корисничко име')),
      TextField(controller: account, obscureText: true, decoration: const InputDecoration(labelText: 'Лозинка за сметката')),
      TextField(controller: file, obscureText: true, decoration: const InputDecoration(labelText: 'Лозинка за датотеката')),
    ]),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Откажи')),
      FilledButton(onPressed: () => Navigator.pop(context, (user.text.trim(), account.text, file.text)), child: const Text('Најави се'))],
  ));
  user.dispose(); account.dispose(); file.dispose();
  if (result == null || result.$1.isEmpty || result.$2.isEmpty || result.$3.isEmpty) return null;
  return result;
}

String dateOnly(DateTime d) => d.year.toString().padLeft(4, '0') + '-' +
  d.month.toString().padLeft(2, '0') + '-' + d.day.toString().padLeft(2, '0');
String randomHex(int count) {
  final r = Random.secure();
  return List.generate(count, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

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
        record['offlineCreatedAt'] is! String) throw const FormatException('Податоците не се валидни.');
    return record;
  }
}

class ApiError implements Exception {
  const ApiError(this.message);
  final String message;
  @override
  String toString() => message;
}
class Api {
  Api() : base = Uri.parse(apiBase);
  final Uri base;
  final HttpClient client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  String? sid;
  Future<Map<String, dynamic>> send(String path, {String method = 'GET', Map<String, dynamic>? body, bool auth = true}) async {
    final uri = base.resolve(path);
    if (uri.scheme != 'https') throw const ApiError('API адресата мора да користи HTTPS.');
    final req = await client.openUrl(method, uri);
    req.persistentConnection = false;
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (auth && sid != null) req.headers.set(HttpHeaders.cookieHeader, 'sid=' + sid!);
    if (body != null) { req.headers.contentType = ContentType.json; req.write(jsonEncode(body)); }
    final res = await req.close().timeout(const Duration(seconds: 30));
    final raw = await utf8.decoder.bind(res).join();
    Map<String, dynamic> data = const {};
    if (raw.isNotEmpty) {
      try { final decoded = jsonDecode(raw); if (decoded is Map<String, dynamic>) data = decoded; }
      on FormatException { throw const ApiError('Серверот врати невалиден одговор.'); }
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiError(data['error']?.toString() ?? 'Барањето не успеа.');
    }
    return data;
  }
  Future<void> login(String username, String password) async {
    final uri = base.resolve('/api/login');
    if (uri.scheme != 'https') throw const ApiError('API адресата мора да користи HTTPS.');
    final req = await client.postUrl(uri);
    req.persistentConnection = false;
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({'username': username, 'password': password}));
    final res = await req.close();
    final raw = await utf8.decoder.bind(res).join();
    Map<String, dynamic> data = const {};
    if (raw.isNotEmpty) { final d = jsonDecode(raw); if (d is Map<String, dynamic>) data = d; }
    if (res.statusCode < 200 || res.statusCode >= 300) throw ApiError(data['error']?.toString() ?? 'Најавата не успеа.');
    for (final cookie in res.headers[HttpHeaders.setCookieHeader] ?? const <String>[]) {
      final match = RegExp(r'(?:^|;\s*)sid=([a-f0-9]{64})(?:;|$)').firstMatch(cookie);
      if (match != null) { sid = match.group(1); return; }
    }
    throw const ApiError('Серверот не врати валидна сесија.');
  }
  Future<Map<String, dynamic>> me() => send('/api/me');
  Future<Map<String, dynamic>> submit(Map<String, dynamic> record) => send('/api/requests', method: 'POST', body: record);
  void dispose() => client.close(force: true);
}
