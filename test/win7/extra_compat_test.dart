import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:zdnp_e_podnesoci/src/api.dart';

void main() {
  late HttpServer server;
  late PortalApi api;
  late String url;
  late int code;
  late bool broken;
  late String cookie;
  late List<String> calls;
  final sid = '1' * 64;
  Future<void> login() => api.login(username: 'Тест', password: 'LOCAL-TEST');
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = 'http://localhost:${server.port}';
    api = PortalApi(baseUrl: url);
    code = 200;
    broken = false;
    cookie = 'sid=$sid; HttpOnly';
    calls = [];
    server.listen((req) async {
      final res = req.response;
      final body = await utf8.decoder.bind(req).join();
      calls
          .add('${req.method} ${req.uri} ${req.headers.value("cookie")} $body');
      res.statusCode = code;
      if (req.uri.path == '/api/login') res.headers.add('set-cookie', cookie);
      res.headers.contentType = ContentType.json;
      res.write(broken
          ? '<html>'
          : jsonEncode({
              'visits': [1],
              'id': 'test'
            }));
      await res.close();
    });
  });
  tearDown(() async {
    api.dispose();
    await server.close(force: true);
  });
  test('session survives recreation, logout removes it', () async {
    await login();
    api.dispose();
    api = PortalApi(baseUrl: url);
    await api.restoreSession();
    expect(api.hasSession, isTrue);
    await api.me();
    expect(calls.last, contains('sid=$sid'));
    await api.logout();
    await api.restoreSession();
    expect(api.hasSession, isFalse);
  });
  test('invalid session cookie rejected', () async {
    cookie = 'sid=short';
    await expectLater(login(), throwsA(isA<ApiException>()));
    expect(api.hasSession, isFalse);
  });
  test('401 clears session and saved state', () async {
    await login();
    code = 401;
    await expectLater(api.me(), throwsA(isA<ApiException>()));
    await api.restoreSession();
    expect(api.hasSession, isFalse);
  });
  test('rate limit translated', () async {
    code = 429;
    await expectLater(
        login(), throwsA(predicate((e) => e.toString().contains('Премногу'))));
  });
  test('recover after malformed reply', () async {
    broken = true;
    await expectLater(api.me(), throwsA(isA<ApiException>()));
    broken = false;
    expect((await api.me())['id'], 'test');
  });
  test('server error and retry preserve session', () async {
    await login();
    code = 503;
    await expectLater(api.me(), throwsA(isA<ApiException>()));
    code = 200;
    await api.me();
    expect(calls.last, contains('sid=$sid'));
  });
  test('UTF8 post and authenticated routing', () async {
    await login();
    await api.decideRequest(id: '11', decision: 'approved', note: 'Проверено');
    expect(calls.last, contains('Проверено'));
    expect(calls.last, contains('sid=$sid'));
    await api.forwardRequest(id: '11', recipients: ['main_gate']);
    expect(calls.last, contains('11/forward'));
    await api.realizeRequest('11');
    expect(calls.last, contains('11/realize'));
  });
  test('chat text preserves Macedonian and Albanian', () async {
    await login();
    await api.sendChatMessage('7', 'Љубов Çështje');
    expect(calls.last, contains('Љубов Çështje'));
  });
  test('visits date boundaries and notification cursor', () async {
    await login();
    expect(await api.visits(from: '2026-12-31', to: '2027-01-01'), [1]);
    expect(calls.last, contains('from=2026-12-31&to=2027-01-01'));
    await api.notifications(41);
    expect(calls.last, contains('?after=41'));
  });
  test('empty and oversized attachments rejected locally', () async {
    for (final len in [0, 10485761]) {
      await expectLater(
          api.uploadChatAttachment('7', Uint8List(len), 'test.bin', null, ''),
          throwsA(isA<ApiException>()));
    }
    expect(calls, isEmpty);
  });
  test('no websocket before session', () async {
    await expectLater(api.connectVisitsLive(), throwsA(isA<ApiException>()));
    await expectLater(api.connectChatLive(), throwsA(isA<ApiException>()));
    expect(calls, isEmpty);
  });
  test('offline logout clears local session', () async {
    await login();
    await server.close(force: true);
    try {
      await api.logout();
    } on SocketException {}
    await api.restoreSession();
    expect(api.hasSession, isFalse);
  });
}
