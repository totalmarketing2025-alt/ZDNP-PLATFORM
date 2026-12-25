import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart' as file_picker;
import 'api.dart';
import 'offline_envelope.dart';
import 'request_purpose.dart';

class OfflineImportPage extends StatefulWidget {
  const OfflineImportPage({super.key, required this.api, required this.locations});
  final PortalApi api;
  final Map<String, List<String>> locations;
  @override
  State<OfflineImportPage> createState() => _OfflineImportPageState();
}

class _ImportItem {
  _ImportItem(this.name, {this.record, this.status = 'Подготвен', this.selected = true});
  final String name;
  final Map<String, dynamic>? record;
  String status;
  bool selected;
  bool finished = false;
}

class _OfflineImportPageState extends State<OfflineImportPage> {
  final password = TextEditingController();
  List<_ImportItem> items = [];
  List<file_picker.PlatformFile> selectedFiles = [];
  Timer? historyTimer;
  bool historyLoading = false;
  String? historyError;
  List<Map<String, dynamic>> history = [];
  bool busy = false;
  String message = '';
  int sent = 0, duplicate = 0, failed = 0;
  bool get selectable => items.any((i) => i.selected && i.record != null && !i.finished);
  bool validLocation(Map<String,dynamic> r) =>
      widget.locations[r['applicantSector']]?.contains(r['applicantWing']) ?? false;
  @override
  void initState() {
    super.initState(); refreshHistory();
    historyTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && !busy && ModalRoute.of(context)?.isCurrent != false) refreshHistory();
    });
  }
  @override
  void dispose() { historyTimer?.cancel(); password.dispose(); super.dispose(); }

  Future<void> refreshHistory() async {
    if (historyLoading) return;
    historyLoading = true;
    try {
      final rows = await widget.api.requests();
      if (!mounted) return;
      setState(() { historyError = null; history = rows.whereType<Map>()
        .map((r) => Map<String,dynamic>.from(r))
        .where((r) => r['offlineCreatedAt'] != null).toList(); });
    } catch (_) {
      if (mounted) setState(() => historyError = 'Историјата не можеше да се вчита.');
    } finally { historyLoading = false; }
  }

  Future<bool> chooseLocation(Map<String,dynamic> r) async {
    String? sector, wing;
    final old = r['applicantWing']?.toString() ?? '';
    final confirmed = await showDialog<bool>(context: context, builder: (context) =>
      StatefulBuilder(builder: (context, refresh) => AlertDialog(
        title: const Text('Избери сектор и крило'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Стара ознака: $old'),
          DropdownButton<String>(isExpanded: true, value: sector, hint: const Text('Сектор'),
            items: widget.locations.keys.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
            onChanged: (s) => refresh(() { sector = s; final choices = widget.locations[s] ?? []; wing = choices.length == 1 ? choices.first : null; })),
          DropdownButton<String>(isExpanded: true, value: wing, hint: const Text('Крило'),
            items: (widget.locations[sector] ?? []).map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
            onChanged: (s) => refresh(() => wing = s)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context,false), child: const Text('Прескокни')),
          FilledButton(onPressed: sector != null && wing != null ? () => Navigator.pop(context,true) : null, child: const Text('Потврди')),
        ],
      )));
    if (confirmed != true) return false;
    r['applicantSector'] = sector;
    r['applicantWing'] = wing;
    return true;
  }

  Future<void> selectFiles() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      // Native Windows file chooser: This PC, local disks, USB and folders.
      final files = await file_picker.FilePicker.pickFiles(type: file_picker.FileType.custom,
        allowedExtensions: const ['zdnp']);
      if (!mounted || files.isEmpty) return;
      setState(() {
        selectedFiles = files;
        items = [];
        sent = 0; duplicate = 0; failed = 0;
        message = 'Избрани: ${files.length}. Внеси лозинка и провери ги датотеките.';
      });
    } catch (_) {
      if (mounted) setState(() => message = 'Не успеа изборот на датотеки.');
    } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> prepare() async {
    if (busy) return;
    if (selectedFiles.isEmpty) { setState(() => message = 'Прво избери датотеки.'); return; }
    if (password.text.isEmpty) { setState(() => message = 'Внеси ја лозинката за датотеките.'); return; }
    final pass = password.text;
    setState(() { busy = true; message = ''; });
    try {
      final files = List<file_picker.PlatformFile>.of(selectedFiles);
      final next = <_ImportItem>[];
      final ids = <String>{};
      for (final file in files) {
        if (!mounted) return;
        try {
          final bytes = await file.readAsBytes();
          if (bytes.isEmpty || bytes.length > 262144) throw const FormatException('Датотеката е празна или преголема.');
          final record = await Envelope.decrypt(bytes, pass);
          validateOfflineRecord(record);
          if (!mounted) return;
          if (!await completeLegacyPurpose(context, record)) {
            next.add(_ImportItem(file.name, status: 'Прескокнато: намената не е потврдена', selected: false));
            continue;
          }
          if (!mounted) return;
          if (!validLocation(record) && !await chooseLocation(record)) {
            next.add(_ImportItem(file.name, status: 'Прескокнато: локацијата не е избрана', selected: false));
            continue;
          }
          if (!ids.add(record['offlineId'] as String)) {
            next.add(_ImportItem(file.name, status: 'Дупликат во избраната група', selected: false));
          } else {
            next.add(_ImportItem(file.name, record: record));
          }
        } catch (e) {
          next.add(_ImportItem(file.name, status: e is FormatException ? e.message.toString() : 'Невалидна датотека или лозинка', selected: false));
        }
      }
      if (mounted) {
        setState(() { items = next; sent = 0; duplicate = 0; failed = 0;
          message = 'Проверени: ${next.length}. Избери кои поднесоци ќе се испратат.'; });
      }
    } catch (_) {
      if (mounted) setState(() => message = 'Не успеа изборот на датотеки.');
    } finally {
      if (mounted) { password.clear(); setState(() => busy = false); }
    }
  }

  Future<void> submit() async {
    final selected = items.where((i) => i.selected && i.record != null && !i.finished).toList();
    if (busy || selected.isEmpty) return;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Потврди увоз'),
      content: Text('Испрати ${selected.length} поднесоци до директорот? Оригиналните датотеки нема да се менуваат.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context,false), child: const Text('Откажи')),
        FilledButton(onPressed: () => Navigator.pop(context,true), child: const Text('Испрати')),
      ],
    ));
    if (confirmed != true || !mounted) return;
    setState(() { busy = true; sent = 0; duplicate = 0; failed = 0; message = 'Се испраќаат поднесоците…'; });
    try {
      final me = await widget.api.me();
      if (!['closed_unit','open_unit','semi_open_unit','female_unit','internal_clinic','social_service','admission_unit'].contains(me['role']) ||
          me['mustChangePassword'] == true) {
        throw const ApiException('Потребна е овластена сметка со променета почетна лозинка.');
      }
      for (final item in selected) {
        if (!mounted) return;
        try {
          final result = await widget.api.importOfflineRequest(item.record!);
          if (result['duplicate'] == true) { duplicate++; item.status = 'Веќе увезен'; }
          else { sent++; item.status = 'Испратен: ${result['requestNumber'] ?? ''}'; }
          item.finished = true; item.selected = false;
        } catch (e) {
          failed++; item.status = e is ApiException ? e.message : 'Испраќањето не успеа; обиди се повторно.';
        }
        if (mounted) setState(() {});
      }
      if (mounted) setState(() => message = 'Нови: $sent · Дупликати: $duplicate · Грешки: $failed');
      await refreshHistory();
    } catch (e) {
      if (mounted) setState(() => message = e is ApiException ? e.message : 'Неуспешна проверка на сметката.');
    } finally { if (mounted) setState(() => busy = false); }
  }

  String answer(Object? v) => v == 'yes' ? 'Да' : v == 'no' ? 'Не' : 'Непознато';
  String info(Map<String,dynamic> r) => [
    "${r['requestType'] == 'molba' ? 'Молба' : 'Барање'} · ${r['applicantName']} · ID ${r['applicantId']}",
    "${r['applicantSector']} / ${r['applicantWing']}",
    "Изработен: ${r['offlineCreatedAt']}",
    "Право: ${answer(r['rightToRequest'])} · Санкција: ${answer(r['reportOrSanction'])} · Забрана: ${answer(r['activeBan'])}",
    "Намена: ${purposeLabels[r['purpose']] ?? 'Некласифицирано'}",
    if (r['purpose'] == 'item_entry') "Предмет: ${r['itemName']} · Количина: ${r['itemQuantity']}",
    "Еднократна посета: ${r['oneTimeVisit'] == true ? 'Да' : 'Не'}",
    if (r['oneTimeVisit'] == true) "Последна посета: ${r['noPreviousOneTimeVisit'] == true ? 'Нема претходна' : r['lastOneTimeVisit']}",
    "${r['body']}",
  ].join('\n');
  @override
  Widget build(BuildContext context) => PopScope(canPop: !busy, child: Scaffold(
    appBar: AppBar(title: const Text('Увоз на OFFLINE поднесоци')),
    body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900),
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Избери шифрирани .zdnp датотеки. Лозинката за датотеките не се испраќа до серверот.'),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: busy ? null : selectFiles, icon: const Icon(Icons.folder_open), label: const Text('Избери од локален диск, USB или папка')),
        if (selectedFiles.isNotEmpty)
          Text('Избрани датотеки: ${selectedFiles.length}'),
        const SizedBox(height: 8),
        TextField(controller: password, obscureText: true, enabled: !busy,
          enableSuggestions: false, autocorrect: false, decoration: const InputDecoration(labelText: 'Лозинка за датотеките')),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: busy || selectedFiles.isEmpty ? null : prepare, icon: const Icon(Icons.verified_outlined), label: const Text('Провери избрани .zdnp датотеки')),
        if (busy) const LinearProgressIndicator(),
        if (message.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(message)),
        for (final item in items) Card(child: CheckboxListTile(
          value: item.selected,
          onChanged: busy || item.record == null || item.finished ? null : (v) => setState(() => item.selected = v == true),
          title: Text(item.name), subtitle: Text(item.record == null ? item.status : "${info(item.record!)}\n${item.status}"),
        )),
        if (items.isNotEmpty) FilledButton.icon(onPressed: busy || !selectable ? null : submit,
          icon: const Icon(Icons.upload_file), label: const Text('Увези избрани поднесоци')),
        const Divider(height: 32),
        Row(children: [
          const Expanded(child: Text('Историја на увоз (сите поднесоци)', style: TextStyle(fontWeight: FontWeight.bold))),
          IconButton(onPressed: busy ? null : refreshHistory, tooltip: 'Освежи историја', icon: const Icon(Icons.refresh)),
        ]),
        if (historyError != null) Text(historyError!),
        if (history.isEmpty) const Text('Нема достапни увезени поднесоци.'),
        for (final r in history) ListTile(
          leading: const Icon(Icons.history),
          title: Text("${r['requestNumber'] ?? ''} · ${r['applicantName'] ?? ''}"),
          subtitle: Text("Изработен: ${r['offlineCreatedAt']}\nУвезен: ${r['createdAt']} · ${r['createdByName'] ?? ''}"),
        ),
      ]))),
  ));
}
