import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class PortalApi {
  PortalApi({
    String baseUrl = const String.fromEnvironment(
      'ZDNP_API_BASE_URL',
      defaultValue: 'https://zdnp-e-podnesoci-app-api.totalmarketing2025.workers.dev',
    ),
    FlutterSecureStorage? secureStorage,
  })  : _baseUri = Uri.parse(baseUrl),
        _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static const _sessionKey = 'zdnp_e_podnesoci_sid';
  final Uri _baseUri;
  final FlutterSecureStorage _secureStorage;
  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);
  String? _sessionId;
  bool get hasSession => _sessionId != null;

  Future<void> restoreSession() async {
    _sessionId = await _secureStorage.read(key: _sessionKey);
  }

  Future<void> login({
    required String username,
    required String password,
  }) async {
    final result = await _send(
      '/api/login',
      method: 'POST',
      body: {'username': username, 'password': password},
      useSession: false,
    );
    final cookies =
        result.response.headers[HttpHeaders.setCookieHeader] ?? const <String>[];
    for (final cookie in cookies) {
      final match =
          RegExp(r'(?:^|;\s*)sid=([a-f0-9]{64})(?:;|$)').firstMatch(cookie);
      if (match != null) {
        _sessionId = match.group(1);
        await _secureStorage.write(key: _sessionKey, value: _sessionId);
        return;
      }
    }
    throw const ApiException('Серверот не врати валидна сесија.');
  }

  Future<Map<String, dynamic>> me() => get('/api/me');

  Future<Map<String, dynamic>> profile() => get('/api/profile');

  Future<Map<String, dynamic>> notifications(int? after) =>
      get('/api/notifications${after == null ? '' : '?after=$after'}');


  Future<List<dynamic>> requestAnalytics() async {
    final result = await get('/api/request-analytics');
    return result['users'] as List<dynamic>? ?? const [];
  }

  Future<void> realizeRequest(String id) async {
    await post('/api/requests/$id/realize', const {});
  }

  Future<Map<String, dynamic>> backupStatus() => get('/api/system/backup');

  Future<Map<String, dynamic>> systemMode() => get('/api/system/mode');

  Future<Map<String, dynamic>> setLanVisualMode(bool enabled) =>
      post('/api/system/mode', {'lanEnabled': enabled});

  Future<List<dynamic>> users() async {
    final result = await get('/api/users');
    return result['users'] as List<dynamic>? ?? const [];
  }

  Future<Map<String, dynamic>> createUser({
    required String username,
    required String displayName,
    required String role,
    required String password,
  }) =>
      post('/api/users', {
        'username': username,
        'displayName': displayName,
        'role': role,
        'password': password,
      });

  Future<void> resetUserPassword(String id, String password) async {
    await post('/api/users/$id/reset-password', {'password': password});
  }

  Future<void> disableUser(String id) async {
    await post('/api/users/$id/disable', const {});
  }

  Future<List<dynamic>> requests({
    String search = '',
    String sourceRole = 'all',
    String? from,
    String? to,
  }) async {
    final parameters = <String, String>{};
    if (search.trim().isNotEmpty) parameters['q'] = search.trim();
    if (sourceRole != 'all') parameters['sourceRole'] = sourceRole;
    if (from != null) parameters['from'] = from;
    if (to != null) parameters['to'] = to;
    final query = parameters.isEmpty
        ? ''
        : '?${Uri(queryParameters: parameters).query}';
    final result = await get('/api/requests$query');
    return result['requests'] as List<dynamic>? ?? const [];
  }

  Future<void> submitRequest({
    required String requestType,
    required String purpose,
    required String itemName,
    required int? itemQuantity,
    required String otherRequestType,
    required String applicantName,
    required String applicantId,
    required String applicantSector,
    required String applicantWing,
    required String rightToRequest,
    required String reportOrSanction,
    required String activeBan,
    required bool oneTimeVisit,
    required bool noPreviousOneTimeVisit,
    required String? lastOneTimeVisit,
    required String body,
  }) async {
    await post('/api/requests', {
      'requestType': requestType,
      'purpose': purpose,
      'itemName': itemName,
      'itemQuantity': itemQuantity,
      'otherRequestType': otherRequestType,
      'applicantName': applicantName,
      'applicantId': applicantId,
      'applicantSector': applicantSector,
      'applicantWing': applicantWing,
      'rightToRequest': rightToRequest,
      'reportOrSanction': reportOrSanction,
      'activeBan': activeBan,
      'oneTimeVisit': oneTimeVisit,
      'noPreviousOneTimeVisit': noPreviousOneTimeVisit,
      'lastOneTimeVisit': lastOneTimeVisit,
      'body': body,
    });
  }

  Future<Map<String, dynamic>> importOfflineRequest(Map<String, dynamic> record) =>
      post('/api/requests', record);

  Future<void> decideRequest({
    required String id,
    required String decision,
    required String note,
  }) async {
    await post('/api/requests/$id/decision', {
      'decision': decision,
      'note': note,
    });
  }

  Future<void> classifyRequest(String id, Map<String, dynamic> purpose) async {
    await post('/api/requests/$id/classification', purpose);
  }

  Future<void> forwardRequest({
    required String id,
    required List<String> recipients,
  }) async {
    await post('/api/requests/$id/forward', {'recipients': recipients});
  }


  Future<List<dynamic>> chatUsers() async {
    final result = await get('/api/chat/users');
    return result['users'] as List<dynamic>? ?? const [];
  }

  Future<List<dynamic>> chatConversations() async {
    final result = await get('/api/chat/conversations');
    return result['conversations'] as List<dynamic>? ?? const [];
  }

  Future<void> createChatGroup(String title) async {
    await post('/api/chat/conversations', {'type': 'group', 'title': title});
  }

  Future<void> startDirectChat(String peerUserId) async {
    await post('/api/chat/conversations', {
      'type': 'direct',
      'peerUserId': peerUserId,
    });
  }

  Future<void> joinChatGroup(String id) async {
    await post('/api/chat/conversations/$id/join', const {});
  }

  Future<void> leaveChatGroup(String id) async {
    await post('/api/chat/conversations/$id/leave', const {});
  }

  Future<void> markChatRead(String id) async {
    await post('/api/chat/conversations/$id/read', const {});
  }

  Future<Map<String, dynamic>> chatMembers(String id) async {
    return await get('/api/chat/conversations/$id/members');
  }

  Future<void> addChatMembers(String id, List<String> userIds) async {
    await post('/api/chat/conversations/$id/members', {'userIds': userIds});
  }

  Future<void> removeChatMember(String id, String userId) async {
    await _send('/api/chat/conversations/$id/members/$userId', method: 'DELETE', body: const {});
  }

  Future<void> deleteChatGroup(String id) async {
    await _send('/api/chat/conversations/$id', method: 'DELETE', body: const {});
  }

  Future<Map<String, dynamic>> chatMessagePage(String id, {String? before, String? beforeId}) {
    final query = before != null && beforeId != null
        ? '?${Uri(queryParameters: {'before': before, 'beforeId': beforeId}).query}'
        : '';
    return get('/api/chat/conversations/$id/messages$query');
  }
  Future<List<dynamic>> chatMessages(String id) async {
    final result = await chatMessagePage(id);
    return result['messages'] as List<dynamic>? ?? const [];
  }

  Future<void> sendChatMessage(String id, String body) async {
    await post('/api/chat/conversations/$id/messages', {'body': body});
  }

  Future<void> uploadChatAttachment(String id, Uint8List bytes, String fileName, String? mimeType, String caption) async {
    if (bytes.isEmpty) throw const ApiException('Не може да се прочита избраната датотека.');
    if (bytes.length > 10 * 1024 * 1024) throw const ApiException('Дозволени се прилози до 10 MB.');
    if (_sessionId == null) throw const ApiException('Сесијата е истечена.');
    final boundary = 'zdnp_${DateTime.now().microsecondsSinceEpoch}';
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_').replaceAll('"', '_');
    final rawType = mimeType ?? 'application/octet-stream';
    final contentType = RegExp(r'^[A-Za-z0-9.+-]+/[A-Za-z0-9.+-]+$').hasMatch(rawType)
        ? rawType
        : 'application/octet-stream';
    final builder = BytesBuilder(copy: false);
    void addText(String value) => builder.add(utf8.encode(value));
    addText('--$boundary\r\nContent-Disposition: form-data; name="caption"\r\n\r\n$caption\r\n');
    addText('--$boundary\r\nContent-Disposition: form-data; name="file"; filename="$safeName"\r\nContent-Type: $contentType\r\n\r\n');
    builder.add(bytes);
    addText('\r\n--$boundary--\r\n');
    final body = builder.takeBytes();
    final uri = _baseUri.resolve('/api/chat/conversations/$id/attachments');
    final request = await _client.openUrl('POST', uri);
    request.persistentConnection = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.set(HttpHeaders.cookieHeader, 'sid=$_sessionId');
    request.headers.set(HttpHeaders.contentTypeHeader, 'multipart/form-data; boundary=$boundary');
    request.contentLength = body.length;
    request.add(body);
    final response = await request.close().timeout(const Duration(seconds: 60));
    final responseText = await utf8.decoder.bind(response).join();
    Map<String, dynamic> decoded = const {};
    if (responseText.isNotEmpty) {
      try {
        final value = jsonDecode(responseText);
        if (value is Map<String, dynamic>) decoded = value;
      } on FormatException {
        throw ApiException('Серверот врати невалиден одговор.', statusCode: response.statusCode);
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 401) {
        _sessionId = null;
        await _secureStorage.delete(key: _sessionKey);
      }
      throw ApiException(decoded['error']?.toString() ?? 'Прилогот не е испратен.',
          statusCode: response.statusCode);
    }
  }

  Future<Uint8List> chatAttachment(String conversationId, String attachmentId) async {
    if (_sessionId == null) throw const ApiException('Сесијата е истечена.');
    final uri = _baseUri.resolve('/api/chat/conversations/$conversationId/attachments/$attachmentId');
    final request = await _client.getUrl(uri);
    request.persistentConnection = false;
    request.headers.set(HttpHeaders.cookieHeader, 'sid=$_sessionId');
    final response = await request.close().timeout(const Duration(seconds: 60));
    final data = await response.fold<List<int>>(<int>[], (all, part) => all..addAll(part));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 401) {
        _sessionId = null;
        await _secureStorage.delete(key: _sessionKey);
      }
      String message = 'Прилогот не може да се преземе.';
      try {
        final decoded = jsonDecode(utf8.decode(data));
        if (decoded is Map<String, dynamic>) message = decoded['error']?.toString() ?? message;
      } catch (_) {}
      throw ApiException(message, statusCode: response.statusCode);
    }
    return Uint8List.fromList(data);
  }

  Future<WebSocket> connectChatLive() async {
    if (_sessionId == null) throw const ApiException('Сесијата е истечена.');
    final uri = _baseUri.resolve('/api/chat/live').replace(
      scheme: _baseUri.scheme == 'https' ? 'wss' : 'ws',
    );
    final socket = await WebSocket.connect(uri.toString(), headers: {
      HttpHeaders.cookieHeader: 'sid=$_sessionId',
    }).timeout(const Duration(seconds: 12));
    socket.pingInterval = const Duration(seconds: 25);
    return socket;
  }

  Future<String> serverDate() async {
    final result = await get('/api/health');
    final value = result['serverDate'];
    if (value is! String || value.length != 10 || DateTime.tryParse(value) == null) {
      throw const ApiException('Серверот не врати валиден датум.');
    }
    return value;
  }

  Future<List<dynamic>> visits({required String from, required String to}) async {
    final result = await get('/api/visits?from=$from&to=$to');
    return result['visits'] as List<dynamic>? ?? const [];
  }

  Future<List<dynamic>> visitBookings({required String from, required String to}) async {
    final result = await get('/api/visit-bookings?from=$from&to=$to');
    return result['bookings'] as List<dynamic>? ?? const [];
  }

  Future<Map<String, dynamic>> saveVisitBooking({
    String? id,
    required String date,
    required int groupNumber,
    required String bookingName,
    required String bookingIdNumber,
    required String visitedPersonName,
    required String sector,
    required String wing,
    required bool oneTimeVisit,
  }) async {
    final body = <String, Object?>{
      'date': date,
      'groupNumber': groupNumber,
      'bookingName': bookingName,
      'bookingIdNumber': bookingIdNumber,
      'visitedPersonName': visitedPersonName,
      'sector': sector,
      'wing': wing,
      'oneTimeVisit': oneTimeVisit,
    };
    if (id != null) body['id'] = id;
    final result = await post('/api/visit-bookings', body);
    return Map<String, dynamic>.from(result['booking'] as Map);
  }

  Future<void> deleteVisitBooking(String id) async {
    await _send('/api/visit-bookings/$id', method: 'DELETE', body: const {});
  }

  Future<void> saveVisit({
    String? id,
    required String date,
    required String type,
    int? groupNumber,
    required String time,
    required String details,
  }) async {
    final body = <String, Object?>{
      'date': date,
      'type': type,
      'time': time,
      'details': details,
    };
    if (id != null) body['id'] = id;
    if (groupNumber != null) body['groupNumber'] = groupNumber;
    await post('/api/visits', body);
  }

  Future<void> deleteVisit(String id) async {
    await _send('/api/visits/$id', method: 'DELETE', body: const {});
  }

  Future<WebSocket> connectVisitsLive() async {
    if (_sessionId == null) throw const ApiException('Сесијата е истечена.');
    final uri = _baseUri.resolve('/api/visits/live').replace(
      scheme: _baseUri.scheme == 'https' ? 'wss' : 'ws',
    );
    final socket = await WebSocket.connect(uri.toString(), headers: {
      HttpHeaders.cookieHeader: 'sid=$_sessionId',
    }).timeout(const Duration(seconds: 12));
    socket.pingInterval = const Duration(seconds: 25);
    return socket;
  }

  Future<Map<String, dynamic>> get(String path) async =>
      (await _send(path)).body;

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, Object?> body,
  ) async =>
      (await _send(path, method: 'POST', body: body)).body;

  Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    await post('/api/change-password', {
      'oldPassword': oldPassword,
      'newPassword': newPassword,
    });
    _sessionId = null;
    await _secureStorage.delete(key: _sessionKey);
  }

  Future<void> logout() async {
    try {
      await _send('/api/logout', method: 'POST');
    } on ApiException {
      // The server may already have revoked this session.
    } finally {
      _sessionId = null;
      await _secureStorage.delete(key: _sessionKey);
    }
  }

  Future<_ApiResponse> _send(
    String path, {
    String method = 'GET',
    Map<String, Object?>? body,
    bool useSession = true,
  }) async {
    final uri = _baseUri.resolve(path);
    if (uri.scheme != 'https' && uri.host != 'localhost') {
      throw const ApiException('API адресата мора да користи HTTPS.');
    }
    final request = await _client.openUrl(method, uri);
    // Cloudflare may close idle keep-alive connections while the user fills a form.
    // Avoid reusing a stale socket for the next API operation.
    request.persistentConnection = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    // Set every header before writing the request body: Dart freezes headers once
    // the body is written, so authenticated POST requests must add the session first.
    final sentSession = useSession ? _sessionId : null;
    if (sentSession != null) {
      request.headers.set(HttpHeaders.cookieHeader, 'sid=$sentSession');
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }

    final response = await request.close().timeout(const Duration(seconds: 25));
    final responseText = await utf8.decoder.bind(response).join();
    Map<String, dynamic> decoded = const {};
    if (responseText.isNotEmpty) {
      try {
        final value = jsonDecode(responseText);
        if (value is Map<String, dynamic>) decoded = value;
      } on FormatException {
        throw ApiException(
          'Серверот врати невалиден одговор.',
          statusCode: response.statusCode,
        );
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 401 && path != '/api/login' && sentSession == _sessionId) {
        _sessionId = null;
        await _secureStorage.delete(key: _sessionKey);
      }
      final message = response.statusCode == 429
          ? 'Премногу обиди. Почекај неколку минути и обиди се повторно.'
          : decoded['error']?.toString() ?? 'Барањето не успеа.';
      throw ApiException(message, statusCode: response.statusCode);
    }
    return _ApiResponse(response, decoded);
  }

  void dispose() => _client.close(force: true);
}

class _ApiResponse {
  const _ApiResponse(this.response, this.body);

  final HttpClientResponse response;
  final Map<String, dynamic> body;
}
