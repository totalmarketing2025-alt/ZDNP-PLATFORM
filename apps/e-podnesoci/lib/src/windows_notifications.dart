import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'api.dart';

const notificationLabels = <String, String>{
  'new_request': 'нови поднесоци',
  'approved': 'одобрени поднесоци',
  'rejected': 'одбиени поднесоци',
  'forwarded': 'препратени поднесоци',
  'realized': 'реализирани поднесоци',
  'chat': 'нови пораки',
};

String summarizeNotifications(List<dynamic> events) {
  final counts = <String, int>{};
  for (final event in events) {
    if (event is! Map) continue;
    final kind = event['kind'];
    if (kind is String && notificationLabels.containsKey(kind)) {
      counts[kind] = (counts[kind] ?? 0) + 1;
    }
  }
  return notificationLabels.entries.where((e) => counts.containsKey(e.key))
      .map((e) => '${counts[e.key]} ${e.value}').join(' · ');
}

/// Independent of dashboard route, filters, chat page and window visibility.
/// Stores only a per-account cursor in the existing secure-storage plugin.
class WindowsNotifications {
  WindowsNotifications(this.api, this.userId, this.expired);
  final PortalApi api;
  final String userId;
  final void Function() expired;
  final _storage = const FlutterSecureStorage();
  static const _channel = MethodChannel('zdnp/windows-background');
  Timer? _timer;
  bool _disposed = false, _running = false, _loaded = false;
  int? _cursor;
  String get _key => 'zdnp_notification_cursor_v1_$userId';

  void start() {
    if (!Platform.isWindows || _timer != null) return;
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _poll());
    _poll();
  }

  Future<void> _poll() async {
    if (_disposed || _running) return;
    _running = true;
    try {
      if (!_loaded) {
        _cursor = int.tryParse(await _storage.read(key: _key) ?? '');
        _loaded = true;
      }
      if (_disposed) return;
      final data = await api.notifications(_cursor);
      if (_disposed) return;
      final next = data['cursor'];
      final events = data['events'];
      if (next is! int || next < 0 || events is! List) return;
      final summary = summarizeNotifications(events);
      if (summary.isNotEmpty) {
        final delivered = await _channel.invokeMethod<bool>('notify', summary);
        if (delivered != true || _disposed) return;
      }
      // A failed native delivery stays pending. A storage error may repeat
      // a notice after restart but must not silently throw away pending events.
      _cursor = next;
      await _storage.write(key: _key, value: next.toString());
    } on ApiException catch (e) {
      if (!_disposed && e.statusCode == 401) {
        dispose();
        expired();
      }
    } catch (_) {
      // Temporary network/Windows tray failure: retry with the same cursor.
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
