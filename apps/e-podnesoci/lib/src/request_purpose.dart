import 'package:material_ui/material_ui.dart';

const purposeLabels = <String, String>{
  'one_time_visit': 'Еднократна посета',
  'item_entry': 'Влез на предмет',
  'other': 'Друга намена',
};

bool validQuantity(String? raw) {
  final text = raw?.trim() ?? '';
  final n = int.tryParse(text);
  return RegExp(r'^\d+$').hasMatch(text) && n != null && n >= 1 && n <= 1000000;
}

class PurposeFields extends StatelessWidget {
  const PurposeFields({super.key, required this.purpose, required this.onChanged,
    required this.itemName, required this.quantity, this.legacy = false});
  final String? purpose;
  final ValueChanged<String?> onChanged;
  final TextEditingController itemName, quantity;
  final bool legacy;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DropdownButtonFormField<String>(
        initialValue: purpose,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Намена на поднесокот *', border: OutlineInputBorder()),
        items: purposeLabels.entries.where((e) => !legacy || e.key != 'one_time_visit')
          .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
        validator: (value) => value == null ? 'Избери намена.' : null,
        onChanged: onChanged,
      ),
      if (purpose == 'item_entry') ...[
        const SizedBox(height: 10),
        TextFormField(controller: itemName, maxLength: 200,
          decoration: const InputDecoration(labelText: 'Предмет *', border: OutlineInputBorder()),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Внеси предмет.' : null),
        const SizedBox(height: 8),
        TextFormField(controller: quantity, keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Количина * (цели парчиња)', border: OutlineInputBorder()),
          validator: (v) => validQuantity(v) ? null : 'Внеси цел број од 1 до 1.000.000.'),
      ],
    ],
  );
}

void validatePurposeRecord(Map<String, dynamic> record) {
  final purpose = record['purpose'];
  if (!purposeLabels.containsKey(purpose) || record['oneTimeVisit'] is! bool ||
      (record['oneTimeVisit'] == true) != (purpose == 'one_time_visit')) {
    throw const FormatException('Невалидна или недостасува намена на поднесокот.');
  }
  if (purpose == 'item_entry') {
    final item = record['itemName'], quantity = record['itemQuantity'];
    if (item is! String || item.trim().isEmpty || item.trim().length > 200 ||
        quantity is! int || quantity < 1 || quantity > 1000000) {
      throw const FormatException('Внеси предмет и целобројна количина.');
    }
  } else if ((record['itemName']?.toString().trim() ?? '').isNotEmpty || record['itemQuantity'] != null) {
    throw const FormatException('Предмет и количина се дозволени само за влез на предмет.');
  }
}

/// Old encrypted files remain unchanged; explicit one-time-visit flags are
/// sufficient, while non-visit files need a deliberate classification.
Future<bool> completeLegacyPurpose(BuildContext context, Map<String, dynamic> record) async {
  if (!record.containsKey('purpose')) {
    if (record['oneTimeVisit'] == true) {
      record.addAll({'purpose': 'one_time_visit', 'itemName': '', 'itemQuantity': null});
    } else if (record['oneTimeVisit'] == false) {
      final chosen = await chooseLegacyPurpose(context, '${record['applicantName'] ?? ''}\n${record['body'] ?? ''}');
      if (chosen == null) return false;
      record.addAll(chosen);
    } else {
      throw const FormatException('Недостасува ознаката за еднократна посета.');
    }
  }
  validatePurposeRecord(record);
  return true;
}

Future<Map<String, dynamic>?> chooseLegacyPurpose(BuildContext context, String description) async {
  final form = GlobalKey<FormState>();
  final item = TextEditingController(), quantity = TextEditingController();
  String? purpose;
  try {
    return await showDialog<Map<String, dynamic>>(context: context, builder: (d) =>
      StatefulBuilder(builder: (_, refresh) => AlertDialog(
        title: const Text('Потврди намена на стар поднесок'),
        content: SizedBox(width: 460, child: SingleChildScrollView(child: Form(key: form, child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SelectableText(description),
            const SizedBox(height: 14),
            PurposeFields(legacy: true, purpose: purpose, itemName: item, quantity: quantity,
              onChanged: (v) => refresh(() => purpose = v)),
          ],
        )))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Откажи')),
          FilledButton(onPressed: () {
            if (!form.currentState!.validate()) return;
            Navigator.pop(d, <String, dynamic>{'purpose': purpose,
              'itemName': purpose == 'item_entry' ? item.text.trim() : '',
              'itemQuantity': purpose == 'item_entry' ? int.parse(quantity.text.trim()) : null});
          }, child: const Text('Потврди')),
        ],
      )));
  } finally { item.dispose(); quantity.dispose(); }
}
