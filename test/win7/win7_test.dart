import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:zdnp_e_podnesoci/main.dart';
import 'package:zdnp_e_podnesoci/src/request_purpose.dart';

class Picker extends FilePicker {
  Picker(this.selection);
  final String? selection;
  @override
  Future<String?> saveFile(
          {String? dialogTitle,
          String? fileName,
          String? initialDirectory,
          FileType type = FileType.any,
          List<String>? allowedExtensions,
          bool lockParentWindow = false}) async =>
      selection;
}

void main() {
  test('PDF byte fidelity with Cyrillic path', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final target = File('${dir.path}/Список со посети.pdf');
    FilePicker.platform = Picker(target.path);
    final pdf = pw.Document()..addPage(pw.Page(build: (_) => pw.Text('ZDNP')));
    final bytes = await pdf.save();
    expect(
        await saveWindowsFile(fileName: 'test.pdf', bytes: bytes), target.path);
    expect(await target.readAsBytes(), orderedEquals(bytes));
  });
  test('Cancel saving attachment', () async {
    FilePicker.platform = Picker(null);
    expect(
        await saveWindowsFile(fileName: 'test', bytes: Uint8List(8)), isNull);
  });
  test('Visit capacity and refresh', () {
    expect(visitCapacity, 16);
    expect(refreshInterval.inSeconds, 5);
  });
  test('Wing selection', () {
    expect(institutionWingsFor(normalizeInstitutionSector('closed_unit')),
        containsAll(['1', '9', 'Изолација', 'ДН-посети']));
    expect(institutionWingsFor(normalizeInstitutionSector('semi_open_unit')),
        ['A1', 'A2', 'B1', 'B2', 'Самица']);
  });
  test('Forwarded requests count toward approved and pending realization', () {
    final item = {'purpose': 'item_entry', 'status': 'forwarded'};
    expect(matchesRequestStatus(item, 'approved'), isTrue);
    expect(matchesRequestStatus(item, 'awaiting'), isTrue);
    item['realizedAt'] = '2026-12-31';
    expect(matchesRequestStatus(item, 'awaiting'), isFalse);
    expect(matchesRequestStatus(item, 'realized'), isTrue);
  });
  test('Other purposes stay out of pending realization', () {
    expect(
        matchesRequestStatus(
            {'purpose': 'other', 'status': 'approved'}, 'awaiting'),
        isFalse);
  });
  test('Quantity boundaries', () {
    expect(['1', '1000000'].every(validQuantity), isTrue);
    expect(['0', '1.5', '1000001', '-1'].any(validQuantity), isFalse);
  });
}
