import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_localizations/flutter_localizations.dart' as flutter_localizations;
import 'package:file_picker/file_picker.dart' as file_picker;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:material_ui/material_ui.dart';
import 'src/api.dart';

const roles = <String, String>{
  'director': 'Директор',
  'closed_unit': 'Зграда (затворено)',
  'open_unit': 'Отворено одделение',
  'semi_open_unit': 'Полуотворено одделение',
  'female_unit': 'Женско одделение',
  'internal_clinic': 'Интерна амбуланта',
  'main_gate': 'Главна капија',
  'visitation': 'Посетувална',
};
const sourceRoles = {'closed_unit', 'open_unit', 'semi_open_unit', 'female_unit', 'internal_clinic'};
const receiverRoles = {'main_gate', 'visitation'};

String formatLocalTimestamp(Object? value) {
  if (value is! String || value.isEmpty) return '';
  try {
    final date = DateTime.parse(value).toLocal();
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$day.$month.${date.year} $hour:$minute';
  } catch (_) {
    return value;
  }
}

class IWorksAttribution extends StatelessWidget {
  const IWorksAttribution({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Column(children: [
          Text('е‑Поднесоци е развиена и изработена од', textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF637184), fontSize: 12)),
          SizedBox(height: 3),
          Text('I‑WORKS North Macedonia · www.i-works.com.co', textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF102B46), fontWeight: FontWeight.w600, fontSize: 12)),
        ]),
      );
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EPodnesociApp());
}

class EPodnesociApp extends StatefulWidget {
  const EPodnesociApp({super.key});
  @override
  State<EPodnesociApp> createState() => _EPodnesociAppState();
}

class _EPodnesociAppState extends State<EPodnesociApp> {
  final api = PortalApi();
  Map<String, dynamic>? user;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      await api.restoreSession();
      user = await api.me();
    } catch (_) {
      user = null;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _login(String name, String password) async {
    await api.login(username: name, password: password);
    user = await api.me();
    if (mounted) setState(() {});
  }

  Future<void> _logout() async {
    await api.logout();
    if (mounted) setState(() => user = null);
  }

  @override
  void dispose() {
    api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'е-ПОДНЕСОЦИ · Идризово',
        locale: const Locale('mk', 'MK'),
        supportedLocales: const [Locale('mk', 'MK')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          flutter_localizations.GlobalWidgetsLocalizations.delegate,
        ],
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF147A70),
            primary: const Color(0xFF147A70),
            secondary: const Color(0xFFE9A53A),
            surface: const Color(0xFFF5F7FA),
          ),
          scaffoldBackgroundColor: const Color(0xFFF5F7FA),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFF102B46),
            foregroundColor: Colors.white,
          ),
        ),
        home: loading
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : user == null
                ? LoginScreen(onLogin: _login)
                : DashboardScreen(
                    key: ValueKey(user!['id']),
                    api: api,
                    user: user!,
                    onLogout: _logout,
                  ),
      );
}

class PasswordTextFormField extends StatefulWidget {
  const PasswordTextFormField({
    required this.controller,
    required this.decoration,
    this.validator,
    this.onFieldSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onFieldSubmitted;

  @override
  State<PasswordTextFormField> createState() => _PasswordTextFormFieldState();
}

class _PasswordTextFormFieldState extends State<PasswordTextFormField> {
  bool visible = false;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        obscureText: !visible,
        onFieldSubmitted: widget.onFieldSubmitted,
        validator: widget.validator,
        decoration: widget.decoration.copyWith(
          suffixIcon: IconButton(
            tooltip: visible ? 'Сокри лозинка' : 'Прикажи лозинка',
            onPressed: () => setState(() => visible = !visible),
            icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
          ),
        ),
      );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({required this.onLogin, super.key});
  final Future<void> Function(String, String) onLogin;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final form = GlobalKey<FormState>();
  final username = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() { busy = true; error = null; });
    try {
      await widget.onLogin(username.text.trim(), password.text);
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = 'Не можам да се поврзам со системот.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    username.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Form(
                      key: form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Image.asset(
                            'assets/epodnesoci-logo.png',
                            height: 104,
                            fit: BoxFit.contain,
                          ),
                          const SizedBox(height: 12),
                          Text('Најава за овластени корисници',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 18),
                          TextFormField(
                            controller: username,
                            autocorrect: false,
                            decoration: const InputDecoration(
                              labelText: 'Корисничко име',
                              helperText: 'NGAD или корисничко име од доделената сметка',
                              prefixIcon: Icon(Icons.person_outline),
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) => v == null || v.trim().isEmpty
                                ? 'Внеси корисничко име.'
                                : null,
                          ),
                          const SizedBox(height: 12),
                          PasswordTextFormField(
                            controller: password,
                            onFieldSubmitted: (_) => submit(),
                            decoration: const InputDecoration(
                              labelText: 'Лозинка',
                              prefixIcon: Icon(Icons.lock_outline),
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) =>
                                v == null || v.isEmpty ? 'Внеси лозинка.' : null,
                          ),
                          if (error != null) ...[
                            const SizedBox(height: 12),
                            Text(error!, style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                          ],
                          const SizedBox(height: 18),
                          FilledButton.icon(
                            onPressed: busy ? null : submit,
                            icon: busy
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : const Icon(Icons.login),
                            label: Text(busy ? 'Се најавувам…' : 'Најави се'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Пристап имаат само корисници со доделена сметка.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF637184))),
                 const IWorksAttribution(),
              ],
            ),
          ),
        ),
      );
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    required this.api,
    required this.user,
    required this.onLogout,
    super.key,
  });
  final PortalApi api;
  final Map<String, dynamic> user;
  final Future<void> Function() onLogout;
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool loading = true;
  String? error;
  List<dynamic> users = const [];
  List<dynamic> requests = const [];
  final TextEditingController requestSearchController = TextEditingController();
  Timer? requestSearchTimer;
  int requestSearchGeneration = 0;
  String selectedRequestGroup = 'all';
  bool searchingRequests = false;
  String? requestSearchError;
  bool promptedPassword = false;
  bool showVisits = false;
  String selectedRequestStatus = 'all';

  String get role => widget.user['role']?.toString() ?? '';
  bool get admin => role == 'admin';
  bool get source => sourceRoles.contains(role);
  bool get receiver => receiverRoles.contains(role);

  List<dynamic> get visibleRequests => selectedRequestStatus == 'all'
      ? requests
      : requests.where((raw) {
          final item = Map<String, dynamic>.from(raw as Map);
          return item['status']?.toString() == selectedRequestStatus;
        }).toList();

  int get requestCountForStatus => requests.where((raw) {
        final item = Map<String, dynamic>.from(raw as Map);
        return selectedRequestStatus == 'all' || item['status']?.toString() == selectedRequestStatus;
      }).length;

  @override
  void initState() {
    super.initState();
    load();
    if (widget.user['mustChangePassword'] == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !promptedPassword) {
          promptedPassword = true;
          changePassword(required: true);
        }
      });
    }
  }

  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      if (admin) users = await widget.api.users();
      requests = await widget.api.requests(
        search: requestSearchController.text,
        sourceRole: selectedRequestGroup,
      );
      requestSearchError = null;
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Не можам да ги вчитам податоците.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void scheduleRequestSearch() {
    requestSearchTimer?.cancel();
    requestSearchTimer = Timer(const Duration(milliseconds: 300), searchRequests);
  }

  Future<void> searchRequests() async {
    final generation = ++requestSearchGeneration;
    if (mounted) {
      setState(() {
        searchingRequests = true;
        requestSearchError = null;
      });
    }
    try {
      final results = await widget.api.requests(
        search: requestSearchController.text,
        sourceRole: selectedRequestGroup,
      );
      if (!mounted || generation != requestSearchGeneration) return;
      setState(() => requests = results);
    } on ApiException catch (e) {
      if (mounted && generation == requestSearchGeneration) {
        setState(() => requestSearchError = e.message);
      }
    } catch (_) {
      if (mounted && generation == requestSearchGeneration) {
        setState(() => requestSearchError = 'Пребарувањето не успеа. Обиди се повторно.');
      }
    } finally {
      if (mounted && generation == requestSearchGeneration) {
        setState(() => searchingRequests = false);
      }
    }
  }

  @override
  void dispose() {
    requestSearchTimer?.cancel();
    requestSearchController.dispose();
    super.dispose();
  }

  Future<void> changePassword({bool required = false}) async {
    final old = TextEditingController();
    final next = TextEditingController();
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: !required,
      builder: (d) => AlertDialog(
        title: Text(required ? 'Постави лична лозинка' : 'Промени лозинка'),
        content: Form(
          key: form,
          child: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              PasswordTextFormField(
                controller: old,
                decoration: const InputDecoration(
                  labelText: 'Тековна лозинка',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => v == null || v.isEmpty
                    ? 'Внеси ја тековната лозинка.'
                    : null,
              ),
              const SizedBox(height: 12),
              PasswordTextFormField(
                controller: next,
                decoration: const InputDecoration(
                  labelText: 'Нова лозинка (12+ знаци)',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => v == null || v.length < 12
                    ? 'Потребни се најмалку 12 знаци.'
                    : null,
              ),
            ]),
          ),
        ),
        actions: [
          if (!required)
            TextButton(onPressed: () => Navigator.pop(d, false),
                child: const Text('Откажи')),
          FilledButton(
            onPressed: () async {
              if (!form.currentState!.validate()) return;
              try {
                await widget.api.changePassword(
                    oldPassword: old.text, newPassword: next.text);
                if (d.mounted) Navigator.pop(d, true);
              } on ApiException catch (e) {
                if (d.mounted) {
                  ScaffoldMessenger.of(d).showSnackBar(
                      SnackBar(content: Text(e.message)));
                }
              }
            },
            child: const Text('Зачувај'),
          ),
        ],
      ),
    );
    old.dispose();
    next.dispose();
    if (ok == true && mounted) await widget.onLogout();
  }

  Future<void> addUser() async {
    final name = TextEditingController();
    final username = TextEditingController();
    final password = TextEditingController();
    final form = GlobalKey<FormState>();
    String selectedRole = 'closed_unit';
    bool saving = false;
    String? submitError;
    final created = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Додади корисник'),
          content: Form(
            key: form,
            child: SingleChildScrollView(
              child: SizedBox(
                width: 420,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextFormField(
                    controller: name,
                    decoration: const InputDecoration(
                        labelText: 'Име и презиме',
                        border: OutlineInputBorder()),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Внеси име.'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: username,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Корисничко име',
                      helperText: '3–32 знаци, латиница и бројки',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => v == null || v.trim().length < 3
                        ? 'Најмалку 3 знаци.'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: selectedRole,
                    decoration: const InputDecoration(
                        labelText: 'Корисничка група',
                        border: OutlineInputBorder()),
                    items: roles.entries
                        .map((e) => DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) refresh(() => selectedRole = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  PasswordTextFormField(
                    controller: password,
                    decoration: const InputDecoration(
                      labelText: 'Почетна лозинка (12+ знаци)',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => v == null || v.length < 12
                        ? 'Најмалку 12 знаци.'
                        : null,
                  ),
                  const SizedBox(height: 8),
                  const Text('Корисникот ќе се најавува на истата најава како NGAD и ќе ја смени лозинката при првата најава.'),
                  if (submitError != null) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        submitError!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(d, false),
              child: const Text('Откажи'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!form.currentState!.validate()) return;
                      refresh(() {
                        saving = true;
                        submitError = null;
                      });
                      try {
                        await widget.api.createUser(
                          username: username.text.trim(),
                          displayName: name.text.trim(),
                          role: selectedRole,
                          password: password.text,
                        );
                        if (d.mounted) Navigator.pop(d, true);
                      } catch (e) {
                        if (e is! ApiException) {
                          try {
                            final currentUsers = await widget.api.users();
                            final alreadyCreated = currentUsers.any((raw) {
                              final item = Map<String, dynamic>.from(raw as Map);
                              return item['username']
                                      ?.toString()
                                      .toLowerCase() ==
                                  username.text.trim().toLowerCase();
                            });
                            if (alreadyCreated && d.mounted) {
                              Navigator.pop(d, true);
                              return;
                            }
                          } catch (_) {
                            // Keep the original failure visible below.
                          }
                        }
                        if (d.mounted) {
                          final detail = e is HttpException
                              ? e.message
                              : e.toString();
                          refresh(() {
                            saving = false;
                            submitError = e is ApiException
                                ? e.message
                                : 'Серверот не потврди дали сметката е креирана ($detail). Провери ја листата на корисници пред повторен обид.';
                          });
                        }
                      }
                    },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (saving) ...[
                    const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                  ] else ...[
                    const Icon(Icons.person_add_alt_1),
                    const SizedBox(width: 8),
                  ],
                  Text(saving ? 'Се креира сметката…' : 'Креирај сметка'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    username.dispose();
    password.dispose();
    if (created == true) await load();
  }

  Future<void> userPassword(String id, String username) async {
    final value = TextEditingController();
    final form = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Нова лозинка за $username'),
        content: Form(
          key: form,
          child: SizedBox(
            width: 380,
            child: PasswordTextFormField(
              controller: value,
              decoration: const InputDecoration(
                labelText: 'Привремена лозинка (12+ знаци)',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  v == null || v.length < 12 ? 'Најмалку 12 знаци.' : null,
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false),
              child: const Text('Откажи')),
          FilledButton(
            onPressed: () async {
              if (!form.currentState!.validate()) return;
              try {
                await widget.api.resetUserPassword(id, value.text);
                if (d.mounted) Navigator.pop(d, true);
              } on ApiException catch (e) {
                if (d.mounted) {
                  ScaffoldMessenger.of(d)
                      .showSnackBar(SnackBar(content: Text(e.message)));
                }
              }
            },
            child: const Text('Постави лозинка'),
          ),
        ],
      ),
    );
    value.dispose();
    if (saved == true) await load();
  }

  Future<void> disableUser(String id) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Исклучи ја сметката?'),
        content: const Text('Корисникот нема да може да се најави.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false),
              child: const Text('Откажи')),
          FilledButton(onPressed: () => Navigator.pop(d, true),
              child: const Text('Исклучи')),
        ],
      ),
    );
    if (yes == true) {
      await widget.api.disableUser(id);
      await load();
    }
  }

  Future<void> newRequest() async {
    final applicantName = TextEditingController();
    final applicantId = TextEditingController();
    final applicantWing = TextEditingController();
    final otherRequestType = TextEditingController();
    final notes = TextEditingController();
    final form = GlobalKey<FormState>();
    String requestType = 'molba';
    String rightToRequest = 'unknown';
    String reportOrSanction = 'unknown';
    String activeBan = 'unknown';
    bool oneTimeVisit = false;
    bool noPreviousOneTimeVisit = false;
    bool saving = false;
    DateTime? lastOneTimeVisit;
    String? visitDateError;
    String? submitError;

    Widget answerField(
      String label,
      String value,
      ValueChanged<String?> onChanged,
    ) =>
        DropdownButtonFormField<String>(
          initialValue: value,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'yes', child: Text('Да')),
            DropdownMenuItem(value: 'no', child: Text('Не')),
            DropdownMenuItem(value: 'unknown', child: Text('Не е проверено')),
          ],
          onChanged: onChanged,
        );

    String dateLabel(DateTime value) =>
        '${value.day.toString().padLeft(2, '0')}.${value.month.toString().padLeft(2, '0')}.${value.year}';

    final sent = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Ново барање до директорот'),
          content: Form(
            key: form,
            child: SingleChildScrollView(
              child: SizedBox(
                width: 480,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  DropdownButtonFormField<String>(
                    initialValue: requestType,
                    decoration: const InputDecoration(
                      labelText: 'Вид на поднесок',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'molba', child: Text('Молба')),
                      DropdownMenuItem(value: 'baranje', child: Text('Барање')),
                      DropdownMenuItem(value: 'other', child: Text('Друго барање')),
                    ],
                    onChanged: (value) => refresh(() {
                      requestType = value ?? 'molba';
                      submitError = null;
                    }),
                  ),
                  if (requestType == 'other') ...[
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: otherRequestType,
                      decoration: const InputDecoration(
                        labelText: 'Назив на барањето',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) => requestType == 'other' &&
                              (value == null || value.trim().length < 2)
                          ? 'Внеси го називот.'
                          : null,
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: applicantName,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Име и презиме на подносителот',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) => value == null ||
                            value.trim().length < 3
                        ? 'Внеси име и презиме.'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: applicantId,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'ID број на подносителот',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) => value == null ||
                            !RegExp(r'^\d{1,32}$').hasMatch(value.trim())
                        ? 'Внеси ID број составен од цифри.'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: applicantWing,
                    decoration: const InputDecoration(
                      labelText: 'Крило / одделение каде што престојува',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) => value == null ||
                            value.trim().isEmpty
                        ? 'Внеси крило или одделение.'
                        : null,
                  ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Прашалник',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: 8),
                  answerField(
                    'Дали има право на ова барање?',
                    rightToRequest,
                    (value) => refresh(
                        () => rightToRequest = value ?? 'unknown'),
                  ),
                  const SizedBox(height: 10),
                  answerField(
                    'Дали е под рапорт или санкција?',
                    reportOrSanction,
                    (value) => refresh(
                        () => reportOrSanction = value ?? 'unknown'),
                  ),
                  const SizedBox(height: 10),
                  answerField(
                    'Дали има активни забрани?',
                    activeBan,
                    (value) =>
                        refresh(() => activeBan = value ?? 'unknown'),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: oneTimeVisit,
                    title: const Text('Барањето е за еднократна посета'),
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (value) => refresh(() {
                      oneTimeVisit = value ?? false;
                      if (!oneTimeVisit) {
                        noPreviousOneTimeVisit = false;
                        lastOneTimeVisit = null;
                        visitDateError = null;
                      }
                    }),
                  ),
                  if (oneTimeVisit) ...[
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: noPreviousOneTimeVisit,
                      title: const Text(
                        'Нема претходна реализирана еднократна посета',
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      onChanged: (value) => refresh(() {
                        noPreviousOneTimeVisit = value ?? false;
                        if (noPreviousOneTimeVisit) lastOneTimeVisit = null;
                        visitDateError = null;
                      }),
                    ),
                    if (!noPreviousOneTimeVisit)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.calendar_month_outlined),
                          label: Text(lastOneTimeVisit == null
                              ? 'Избери датум на последната посета'
                              : 'Последна посета: ${dateLabel(lastOneTimeVisit!)}'),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: d,
                              initialDate:
                                  lastOneTimeVisit ?? DateTime.now(),
                              firstDate: DateTime(2000),
                              lastDate: DateTime.now(),
                            );
                            if (picked != null && d.mounted) {
                              refresh(() {
                                lastOneTimeVisit = DateTime(
                                    picked.year, picked.month, picked.day);
                                visitDateError = null;
                              });
                            }
                          },
                        ),
                      ),
                    if (visitDateError != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            visitDateError!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error),
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: notes,
                    minLines: 3,
                    maxLines: 7,
                    decoration: const InputDecoration(
                      labelText: 'Забелешка / образложение',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) => value == null ||
                            value.trim().length < 10
                        ? 'Внеси забелешка од најмалку 10 знаци.'
                        : null,
                  ),
                  if (submitError != null) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        submitError!,
                        style:
                            TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(d, false),
              child: const Text('Откажи'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!form.currentState!.validate()) return;
                      if (oneTimeVisit &&
                          !noPreviousOneTimeVisit &&
                          lastOneTimeVisit == null) {
                        refresh(() => visitDateError =
                            'Избери датум или означи дека нема претходна посета.');
                        return;
                      }
                      refresh(() {
                        saving = true;
                        submitError = null;
                      });
                      try {
                        await widget.api.submitRequest(
                          requestType: requestType,
                          otherRequestType: otherRequestType.text.trim(),
                          applicantName: applicantName.text.trim(),
                          applicantId: applicantId.text.trim(),
                          applicantWing: applicantWing.text.trim(),
                          rightToRequest: rightToRequest,
                          reportOrSanction: reportOrSanction,
                          activeBan: activeBan,
                          oneTimeVisit: oneTimeVisit,
                          noPreviousOneTimeVisit:
                              oneTimeVisit && noPreviousOneTimeVisit,
                          lastOneTimeVisit: oneTimeVisit &&
                                  !noPreviousOneTimeVisit &&
                                  lastOneTimeVisit != null
                              ? lastOneTimeVisit!
                                  .toIso8601String()
                                  .substring(0, 10)
                              : null,
                          body: notes.text.trim(),
                        );
                        if (d.mounted) Navigator.pop(d, true);
                      } on ApiException catch (error) {
                        if (d.mounted) {
                          refresh(() {
                            saving = false;
                            submitError = error.message;
                          });
                        }
                      } catch (_) {
                        if (d.mounted) {
                          refresh(() {
                            saving = false;
                            submitError =
                                'Барањето не успеа. Провери ја врската и обиди се повторно.';
                          });
                        }
                      }
                    },
              child: Text(saving ? 'Се испраќа…' : 'Испрати'),
            ),
          ],
        ),
      ),
    );
    applicantName.dispose();
    applicantId.dispose();
    applicantWing.dispose();
    otherRequestType.dispose();
    notes.dispose();
    if (sent == true) await load();
  }

  Future<void> review(Map<String, dynamic> item) async {
    final note = TextEditingController();
    final decision = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Одлука на директорот'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: note,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Забелешка (по избор)',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, null),
              child: const Text('Назад')),
          TextButton(onPressed: () => Navigator.pop(d, 'reject'),
              child: const Text('Одбиј')),
          FilledButton(onPressed: () => Navigator.pop(d, 'approve'),
              child: const Text('Одобри')),
        ],
      ),
    );
    if (decision != null) {
      try {
        await widget.api.decideRequest(
          id: item['id'].toString(),
          decision: decision,
          note: note.text.trim(),
        );
        await load();
      } on ApiException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.message)));
        }
      }
    }
    note.dispose();
  }

  Future<void> forward(Map<String, dynamic> item) async {
    final selected = <String>{};
    final sent = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Препрати одобрено барање'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final entry in const [
              MapEntry('main_gate', 'Главна капија'),
              MapEntry('visitation', 'Посетувална'),
            ])
              CheckboxListTile(
                value: selected.contains(entry.key),
                title: Text(entry.value),
                onChanged: (v) => refresh(() {
                  if (v == true) {
                    selected.add(entry.key);
                  } else {
                    selected.remove(entry.key);
                  }
                }),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false),
                child: const Text('Откажи')),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(d, true),
              child: const Text('Препрати'),
            ),
          ],
        ),
      ),
    );
    if (sent == true) {
      try {
        await widget.api.forwardRequest(
            id: item['id'].toString(), recipients: selected.toList());
        await load();
      } on ApiException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.message)));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = roles[role] ?? 'Централен администратор';
    final name = widget.user['displayName']?.toString() ??
        widget.user['username']?.toString() ??
        '';
    return Scaffold(
      appBar: AppBar(
        leading: showVisits
            ? IconButton(
                tooltip: 'Назад',
                onPressed: () => setState(() => showVisits = false),
                icon: const Icon(Icons.arrow_back),
              )
            : null,
        title: showVisits
            ? const Text('Посети')
            : Row(
                children: [
                  Image.asset('assets/zdnp-idrizovo-emblem.png',
                      width: 42, height: 42, fit: BoxFit.contain),
                  const SizedBox(width: 10),
                  const Text('Идризово'),
                ],
              ),
        actions: [
          IconButton(
            tooltip: 'Внатрешен чат',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => InternalChatPage(api: widget.api, userId: widget.user['id']?.toString() ?? ''),
              ),
            ),
            icon: const Icon(Icons.forum_outlined),
          ),
          IconButton(
            tooltip: 'Промени лозинка',
            onPressed: () => changePassword(),
            icon: const Icon(Icons.password_outlined),
          ),
          IconButton(
            tooltip: 'Одјави се',
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: showVisits
          ? visitsPage()
          : Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1050),
          child: RefreshIndicator(
            onRefresh: load,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Card(
                  color: const Color(0xFF102B46),
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFF147A70),
                      child: Icon(Icons.verified_user_outlined,
                          color: Colors.white),
                    ),
                    title: Text('Добредојде, $name',
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700)),
                    subtitle: Text(label,
                        style: const TextStyle(color: Color(0xFFD3DEE8))),
                  ),
                ),
                const SizedBox(height: 12),
                visitsTile(),
                const SizedBox(height: 12),
                if (admin || source)
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: admin ? addUser : newRequest,
                      icon: Icon(admin ? Icons.person_add_alt_1 : Icons.add),
                      label: Text(admin ? 'Додади корисник' : 'Ново барање'),
                    ),
                  ),
                if (loading)
                  const Padding(
                    padding: EdgeInsets.all(36),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (error != null)
                  Card(
                    child: ListTile(
                      title: const Text('Податоците не се достапни'),
                      subtitle: Text(error!),
                      trailing: IconButton(
                          onPressed: load, icon: const Icon(Icons.refresh)),
                    ),
                  )
                else ...[
                  if (admin) userDirectory(),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: Text('Молбите и барањата се чуваат 30 дена.'),
                  ),
                  requestSearchPanel(),
                  if (source) sectorRequestStatusPanel(),
                  if (requestSearchError != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        requestSearchError!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  if (visibleRequests.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(requestSearchController.text.isNotEmpty ||
                                selectedRequestGroup != 'all'
                            ? 'Нема поднесоци што одговараат на пребарувањето.'
                            : role == 'director'
                                ? 'Нема барања што чекаат одлука.'
                                : receiver
                                    ? 'Нема одобрени барања.'
                                    : source
                                        ? 'Нема поднесоци од секторот за избраниот статус.'
                                        : 'Сè уште немаш испратено барања.'),
                      ),
                    )
                  else
                    ...visibleRequests.map((raw) =>
                        requestCard(Map<String, dynamic>.from(raw as Map))),
                  const IWorksAttribution(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget visitsTile() => Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          leading: const CircleAvatar(
            backgroundColor: Color(0xFFE4F1EF),
            child: Icon(Icons.calendar_month_outlined, color: Color(0xFF147A70)),
          ),
          title: const Text('Посети', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text(
            'Отвори календар во живо · 12 маси и групи според денот',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => setState(() => showVisits = true),
        ),
      );

  Widget visitsPage() => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1050),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              VisitsCalendar(api: widget.api),
              const IWorksAttribution(),
            ],
          ),
        ),
      );

  Widget userDirectory() => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Корисници и сметки',
                  style: Theme.of(context).textTheme.titleLarge),
              if (users.isEmpty) const Text('Нема додадени сметки.'),
              ...users.map((raw) {
                final u = Map<String, dynamic>.from(raw as Map);
                final id = u['id'].toString();
                final username = u['username'].toString();
                final userRole = u['role'].toString();
                final enabled = u['enabled'] == true ||
                    u['enabled'] == 1 ||
                    id == 'ngad';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(enabled
                      ? Icons.person_outline
                      : Icons.person_off_outlined),
                  title: Text(u['display_name']?.toString().isNotEmpty == true
                      ? u['display_name'].toString()
                      : username),
                  subtitle: Text('$username · ${roles[userRole] ?? 'Администратор'} · ${enabled ? 'Активен' : 'Исклучен'}'),
                  trailing: id == 'ngad'
                      ? const Chip(label: Text('Системски'))
                      : PopupMenuButton<String>(
                          onSelected: (action) {
                            if (action == 'password') {
                              userPassword(id, username);
                            } else if (action == 'disable') {
                              disableUser(id);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                                value: 'password',
                                child: Text('Постави лозинка')),
                            PopupMenuItem(
                                value: 'disable',
                                child: Text('Исклучи сметка')),
                          ],
                        ),
                );
              }),
            ],
          ),
        ),
      );

  Widget requestSearchPanel() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (source) ...[
                Text('Прегледуваш поднесоци од сите корисници во одделението: ${roles[role] ?? role}.',
                    style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 12),
              ] else if (receiver) ...[
                Text('Преглед и пребарување на одобрените барања од сите одделенија.',
                    style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: requestSearchController,
                maxLength: 120,
                decoration: InputDecoration(
                  labelText: 'Пребарај поднесоци',
                  hintText: 'ID број или име и презиме',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: requestSearchController.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Исчисти пребарување',
                          onPressed: () {
                            requestSearchController.clear();
                            searchRequests();
                          },
                          icon: const Icon(Icons.close),
                        ),
                  counterText: '',
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => scheduleRequestSearch(),
              ),
              if (!source) const SizedBox(height: 12),
              if (!source) DropdownButtonFormField<String>(
                initialValue: selectedRequestGroup,
                decoration: const InputDecoration(
                  labelText: 'Потекло на поднесокот',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('Сите одделенија')),
                  DropdownMenuItem(value: 'closed_unit', child: Text('Зграда (затворено)')),
                  DropdownMenuItem(value: 'open_unit', child: Text('Отворено одделение')),
                  DropdownMenuItem(value: 'semi_open_unit', child: Text('Полуотворено одделение')),
                  DropdownMenuItem(value: 'female_unit', child: Text('Женско одделение')),
                  DropdownMenuItem(value: 'internal_clinic', child: Text('Интерна амбуланта')),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => selectedRequestGroup = value);
                  searchRequests();
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (searchingRequests)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  Text('Пронајдени поднесоци: $requestCountForStatus'),
                ],
              ),
            ],
          ),
        ),
      );

  Widget sectorRequestStatusPanel() {
    final counts = <String, int>{
      'all': requests.length,
      'pending_director': requests.where((raw) => (raw as Map)['status'] == 'pending_director').length,
      'approved': requests.where((raw) => (raw as Map)['status'] == 'approved').length,
      'rejected': requests.where((raw) => (raw as Map)['status'] == 'rejected').length,
      'forwarded': requests.where((raw) => (raw as Map)['status'] == 'forwarded').length,
    };
    const labels = <String, String>{
      'all': 'Сите',
      'pending_director': 'Чекаат',
      'approved': 'Одобрени',
      'rejected': 'Одбиени',
      'forwarded': 'Препратени',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Статус на поднесоци од секторот',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: labels.entries.map((entry) => ChoiceChip(
                label: Text('${entry.value} (${counts[entry.key]})'),
                selected: selectedRequestStatus == entry.key,
                onSelected: (_) => setState(() => selectedRequestStatus = entry.key),
              )).toList(),
            ),
          ],
        ),
      ),
    );
  }


  Future<Uint8List> buildRequestPdf(Map<String, dynamic> item) async {
    String value(String key, [String fallback = '—']) {
      final raw = item[key]?.toString().trim() ?? '';
      return raw.isEmpty ? fallback : raw;
    }

    final status = item['status']?.toString() ?? '';
    final approved = status == 'approved' || status == 'forwarded';
    final requestType = switch (item['requestType']?.toString()) {
      'molba' => 'МОЛБА',
      'baranje' => 'БАРАЊЕ',
      'other' => 'ДРУГО БАРАЊЕ: ${value('otherRequestType')}',
      _ => 'ПОДНЕСОК',
    };
    final regular = await PdfGoogleFonts.notoSansRegular();
    final bold = await PdfGoogleFonts.notoSansBold();
    final document = pw.Document(
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
    );

    pw.Widget field(String label, String content) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 5),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 145,
                child: pw.Text(label, style: pw.TextStyle(font: bold, fontSize: 10)),
              ),
              pw.Expanded(child: pw.Text(content, style: const pw.TextStyle(fontSize: 10))),
            ],
          ),
        );

    String answer(String key) => switch (item[key]?.toString()) {
          'yes' => 'Да',
          'no' => 'Не',
          _ => 'Не е проверено',
        };

    document.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(42),
      build: (context) => [
        pw.Text('ЗДНП · е-ПОДНЕСОЦИ',
            style: pw.TextStyle(font: bold, fontSize: 19, color: PdfColors.blueGrey900)),
        pw.SizedBox(height: 3),
        pw.Text('Нов почеток – Скопје · Идризово',
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.blueGrey700)),
        pw.Divider(color: PdfColors.teal700, thickness: 2, height: 24),
        pw.Text(requestType,
            style: pw.TextStyle(font: bold, fontSize: 17, color: PdfColors.blueGrey900)),
        pw.SizedBox(height: 10),
        field('Број на поднесок', value('requestNumber')),
        field('Поднесено од', '${value('createdByName')} · ${value('createdByRole')}'),
        field('Датум и време на поднесување', formatLocalTimestamp(item['createdAt'])),
        if (approved)
          pw.Container(
            width: double.infinity,
            margin: const pw.EdgeInsets.symmetric(vertical: 10),
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              color: PdfColors.green100,
              border: pw.Border.all(color: PdfColors.green700, width: 1.5),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('ОДОБРЕНО ОД ДИРЕКТОР',
                    style: pw.TextStyle(font: bold, fontSize: 13, color: PdfColors.green900)),
                pw.SizedBox(height: 3),
                pw.Text('Одлука донесена: ${formatLocalTimestamp(item['decidedAt'])}',
                    style: const pw.TextStyle(fontSize: 10)),
                if (status == 'forwarded')
                  pw.Text('Препратено до: ${(item['recipientRoles'] as List<dynamic>? ?? const []).map((r) => roles[r.toString()] ?? r.toString()).join(', ')}',
                      style: const pw.TextStyle(fontSize: 10)),
              ],
            ),
          )
        else
          pw.Container(
            width: double.infinity,
            margin: const pw.EdgeInsets.symmetric(vertical: 10),
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: status == 'rejected' ? PdfColors.red50 : PdfColors.orange50,
              border: pw.Border.all(color: status == 'rejected' ? PdfColors.red700 : PdfColors.orange700),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Text(
              status == 'rejected' ? 'ОДБИЕНО ОД ДИРЕКТОР' : 'ЧЕКА ОДЛУКА ОД ДИРЕКТОР',
              style: pw.TextStyle(font: bold, fontSize: 12,
                  color: status == 'rejected' ? PdfColors.red900 : PdfColors.orange900),
            ),
          ),
        pw.SizedBox(height: 4),
        pw.Text('ПОДАТОЦИ ЗА ПОДНОСИТЕЛОТ',
            style: pw.TextStyle(font: bold, fontSize: 12, color: PdfColors.blueGrey900)),
        pw.Divider(height: 14),
        field('Име и презиме', value('applicantName')),
        field('ID број', value('applicantId')),
        field('Крило / одделение', value('applicantWing')),
        pw.SizedBox(height: 8),
        pw.Text('СОДРЖИНА НА ПОДНЕСОКОТ',
            style: pw.TextStyle(font: bold, fontSize: 12, color: PdfColors.blueGrey900)),
        pw.Divider(height: 14),
        pw.Text(value('body'), style: const pw.TextStyle(fontSize: 11, lineSpacing: 4)),
        pw.SizedBox(height: 14),
        pw.Text('ПРАШАЛНИК',
            style: pw.TextStyle(font: bold, fontSize: 12, color: PdfColors.blueGrey900)),
        pw.Divider(height: 14),
        field('Право на барање', answer('rightToRequest')),
        field('Рапорт / санкција', answer('reportOrSanction')),
        field('Активна забрана', answer('activeBan')),
        if (item['oneTimeVisit'] == true)
          field(
            'Еднократна посета',
            item['noPreviousOneTimeVisit'] == true
                ? 'Да · нема претходна реализирана посета'
                : 'Да · последна реализирана посета: ${value('lastOneTimeVisit')}',
          ),
        if ((item['directorNote']?.toString().trim() ?? '').isNotEmpty) ...[
          pw.SizedBox(height: 12),
          pw.Text('ЗАБЕЛЕШКА / ОДГОВОР ОД ДИРЕКТОР',
              style: pw.TextStyle(font: bold, fontSize: 12, color: PdfColors.blueGrey900)),
          pw.Divider(height: 14),
          pw.Text(value('directorNote'), style: const pw.TextStyle(fontSize: 10, lineSpacing: 3)),
        ],
        pw.SizedBox(height: 28),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(child: pw.Column(children: [
              pw.Divider(),
              pw.Text('Подносител', style: const pw.TextStyle(fontSize: 9)),
            ])),
            pw.SizedBox(width: 40),
            pw.Expanded(child: pw.Column(children: [
              pw.Divider(),
              pw.Text('Директор', style: const pw.TextStyle(fontSize: 9)),
            ])),
          ],
        ),
        pw.SizedBox(height: 20),
        pw.Divider(color: PdfColors.grey400),
        pw.Align(
          alignment: pw.Alignment.center,
          child: pw.Text('е‑Поднесоци е развиена и изработена од I‑WORKS North Macedonia · www.i-works.com.co',
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.blueGrey700)),
        ),
      ],
    ));

    return document.save();
  }

  Future<void> printRequest(Map<String, dynamic> item) async {
    final bytes = await buildRequestPdf(item);
    final number = item['requestNumber']?.toString() ?? 'epodnesok';
    await Printing.layoutPdf(
      name: '$number.pdf',
      onLayout: (_) async => bytes,
    );
  }

  Future<void> downloadRequest(Map<String, dynamic> item) async {
    final bytes = await buildRequestPdf(item);
    final number = (item['requestNumber']?.toString() ?? 'epodnesok')
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final saved = await file_picker.FilePicker.saveFile(
      fileName: '$number.pdf',
      bytes: bytes,
      mimeType: 'application/pdf',
      dialogTitle: 'Зачувај поднесок како PDF',
    );
    if (!mounted || saved == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('PDF документот е зачуван.')),
    );
  }

  Widget requestCard(Map<String, dynamic> item) {
    final requestType = switch (item['requestType']?.toString()) {
      'molba' => 'Молба',
      'baranje' => 'Барање',
      'other' => 'Друго барање: ${item['otherRequestType'] ?? ''}',
      _ => '',
    };
    String answerLabel(Object? value) => switch (value?.toString()) {
      'yes' => 'Да',
      'no' => 'Не',
      _ => 'Не е проверено',
    };
    final status = item['status']?.toString() ?? '';
    final recipientRoles =
        (item['recipientRoles'] as List<dynamic>? ?? const [])
            .map((r) => roles[r.toString()] ?? r.toString())
            .join(', ');
    final approved = status == 'approved';
    final forwarded = status == 'forwarded';
    final pending = status == 'pending_director';
    final color = approved || forwarded
        ? const Color(0xFF16804A)
        : status == 'rejected'
            ? const Color(0xFFB3261E)
            : const Color(0xFF8A5A00);
    final statusText = switch (status) {
      'pending_director' => 'Чека одлука од директор',
      'approved' => 'Одобрено',
      'rejected' => 'Одбиено',
      'forwarded' => 'Препратено: $recipientRoles',
      _ => status,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(item['title']?.toString() ?? 'Барање',
                  style: Theme.of(context).textTheme.titleMedium),
              Chip(
                label: Text(statusText),
                backgroundColor: color.withValues(alpha: .12),
                labelStyle: TextStyle(color: color),
              ),
            ],
          ),
          Text('${item['requestNumber'] ?? ''} · ${item['createdByName'] ?? ''} (${item['createdByRole'] ?? ''}) · ${formatLocalTimestamp(item['createdAt'])}',
              style: Theme.of(context).textTheme.bodySmall),
          if (requestType.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Вид на поднесок: $requestType',
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
          if ((item['applicantName']?.toString() ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Подносител: ${item['applicantName']} · ID број: ${item['applicantId']} · Крило/одделение: ${item['applicantWing']}'),
            const SizedBox(height: 6),
            Text('Прашалник: право на барање — ${answerLabel(item['rightToRequest'])}; рапорт/санкција — ${answerLabel(item['reportOrSanction'])}; активна забрана — ${answerLabel(item['activeBan'])}.'),
            if (item['oneTimeVisit'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(item['noPreviousOneTimeVisit'] == true
                    ? 'Еднократна посета: нема претходна реализирана посета.'
                    : 'Последна реализирана еднократна посета: ${item['lastOneTimeVisit'] ?? ''}.'),
              ),
          ],
          const SizedBox(height: 10),
          SelectableText(item['body']?.toString() ?? ''),
          if ((item['directorNote']?.toString() ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF16804A).withValues(alpha: .08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text('Одговор од директор: ${item['directorNote']}'),
            ),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      await downloadRequest(item);
                    } catch (_) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Преземањето не успеа. Обиди се повторно.')),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Преземи PDF'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      await printRequest(item);
                    } catch (_) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Печатењето не успеа. Обиди се повторно.')),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('Печати поднесок'),
                ),
              ],
            ),
          ),
          if (role == 'director' && pending)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                  onPressed: () => review(item),
                  child: const Text('Разгледај барање')),
            ),
          if (source && approved && item['canForward'] == true)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                onPressed: () => forward(item),
                icon: const Icon(Icons.forward_to_inbox_outlined),
                label: const Text('Препрати до служба'),
              ),
            ),
        ]),
      ),
    );
  }
}

class VisitsCalendar extends StatefulWidget {
  const VisitsCalendar({required this.api, super.key});
  final PortalApi api;

  @override
  State<VisitsCalendar> createState() => _VisitsCalendarState();
}

class _VisitsCalendarState extends State<VisitsCalendar> {
  static const weekdays = [
    'Понеделник', 'Вторник', 'Среда', 'Четврток', 'Петок', 'Сабота', 'Недела'
  ];
  late DateTime weekStart;
  DateTime serverToday = DateTime.now();
  bool serverDateLoaded = false;
  List<dynamic> visits = const [];
  List<dynamic> visitBookings = const [];
  bool loadingVisits = true;
  bool live = false;
  String? visitsError;
  WebSocket? socket;
  StreamSubscription<dynamic>? socketSubscription;
  Timer? reconnectTimer;
  int reconnectAttempt = 0;
  bool disposed = false;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    weekStart = DateTime(today.year, today.month, today.day - (today.weekday - 1));
    refreshVisits();
    connectLive();
  }

  String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  String formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';

  Future<void> chooseCalendarDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: weekStart,
      firstDate: DateTime(2000),
      lastDate: DateTime(serverToday.year + 5),
      helpText: 'Избери датум за календарот',
    );
    if (picked == null || !mounted) return;
    setState(() => weekStart = DateTime(
      picked.year, picked.month, picked.day - picked.weekday + 1));
    await refreshVisits();
  }

  String weekLabel() {
    final end = weekStart.add(const Duration(days: 6));
    return '${formatDate(weekStart)} – ${formatDate(end)}';
  }

  Future<void> refreshVisits() async {
    if (mounted) setState(() { loadingVisits = true; visitsError = null; });
    try {
      final serverDate = DateTime.parse(await widget.api.serverDate());
      final oldWeekMonday = DateTime(serverToday.year, serverToday.month,
          serverToday.day - serverToday.weekday + 1);
      final currentWeekWasSelected = weekStart == oldWeekMonday;
      final useServerWeek = !serverDateLoaded || currentWeekWasSelected;
      final serverWeekMonday = DateTime(serverDate.year, serverDate.month,
          serverDate.day - serverDate.weekday + 1);
      if (mounted) {
        setState(() {
          serverToday = DateTime(serverDate.year, serverDate.month, serverDate.day);
          serverDateLoaded = true;
          if (useServerWeek) weekStart = serverWeekMonday;
        });
      }
      final from = dateKey(weekStart);
      final to = dateKey(weekStart.add(const Duration(days: 6)));
      final results = await Future.wait([
        widget.api.visits(from: from, to: to),
        widget.api.visitBookings(from: from, to: to),
      ]);
      if (mounted) {
        setState(() {
          visits = results[0];
          visitBookings = results[1];
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => visitsError = e.message);
    } catch (_) {
      if (mounted) setState(() => visitsError = 'Не можам да го вчитам календарот.');
    } finally {
      if (mounted) setState(() => loadingVisits = false);
    }
  }

  Future<void> connectLive() async {
    if (disposed) return;
    try {
      final opened = await widget.api.connectVisitsLive();
      if (disposed) { await opened.close(); return; }
      socket = opened;
      reconnectAttempt = 0;
      if (mounted) setState(() => live = true);
      refreshVisits();
      socketSubscription = opened.listen((event) {
        try {
          if (event is String && event.contains('visits.changed')) refreshVisits();
        } catch (_) {}
      }, onDone: reconnectLive, onError: (_) => reconnectLive());
    } catch (_) {
      reconnectLive();
    }
  }

  void reconnectLive() {
    if (disposed) return;
    socket = null;
    if (mounted) setState(() => live = false);
    reconnectTimer?.cancel();
    final seconds = [2, 4, 8, 15, 30][reconnectAttempt.clamp(0, 4).toInt()];
    reconnectAttempt += 1;
    reconnectTimer = Timer(Duration(seconds: seconds), connectLive);
  }

  List<Map<String, dynamic>> dayVisits(DateTime date) => visits
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .where((item) => item['date'] == dateKey(date))
      .toList();

  Map<String, dynamic>? groupEntry(List<Map<String, dynamic>> items, int group) {
    for (final item in items) {
      if (item['type'] == 'group' && item['groupNumber'] == group) return item;
    }
    return null;
  }

  List<Map<String, dynamic>> bookingsFor(DateTime date, int groupNumber) => visitBookings
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .where((item) => item['date'] == dateKey(date) && item['groupNumber'] == groupNumber)
      .toList();

  String visitRosterSector(Map<String, dynamic> item) {
    final sector = item['sector']?.toString().trim() ?? '';
    return sector.isEmpty ? 'Сектор не е наведен' : sector;
  }

  List<String> visitRosterSectors(List<Map<String, dynamic>> items) {
    final sectors = <String>{for (final item in items) visitRosterSector(item)}.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return sectors;
  }

  int visitRosterSectorCount(List<Map<String, dynamic>> items, String sector) =>
      items.where((item) => visitRosterSector(item).toLowerCase() == sector.toLowerCase()).length;

  String visitRosterFilePart(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0400-\u04FF]+'), '-');

  Future<Uint8List> buildVisitRosterPdf(DateTime date, int groupNumber, {String? sectorFilter}) async {
    final items = bookingsFor(date, groupNumber)
      .where((item) => sectorFilter == null || visitRosterSector(item).toLowerCase() == sectorFilter.toLowerCase())
      .toList()
      ..sort((a, b) => (a['tableNumber'] as num).compareTo(b['tableNumber'] as num));
    final regular = await PdfGoogleFonts.notoSansRegular();
    final bold = await PdfGoogleFonts.notoSansBold();
    final document = pw.Document();
    String value(Map<String, dynamic> item, String key) {
      final text = item[key]?.toString().trim() ?? '';
      return text.isEmpty ? '—' : text;
    }
    document.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      margin: const pw.EdgeInsets.all(24),
      build: (context) => [
        pw.Text('СПИСОК ЗА ПОСЕТИ', style: pw.TextStyle(font: bold, fontSize: 18)),
        pw.SizedBox(height: 5),
        pw.Text('Датум: ${formatDate(date)}    Група: $groupNumber    Сектор: ${sectorFilter ?? 'Сите сектори'}    Вкупно резервации: ${items.length}', style: const pw.TextStyle(fontSize: 11)),
        pw.SizedBox(height: 14),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
          columnWidths: const {
            0: pw.FixedColumnWidth(36), 1: pw.FlexColumnWidth(1.5),
            2: pw.FixedColumnWidth(75), 3: pw.FlexColumnWidth(1.6),
            4: pw.FlexColumnWidth(1), 5: pw.FlexColumnWidth(0.8), 6: pw.FixedColumnWidth(72),
          },
          children: [
            pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.blueGrey100),
              children: ['Маса', 'Посетител', 'ID број', 'Лице што се посетува', 'Сектор', 'Крило', 'Забелешка']
                .map((label) => pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(label, style: pw.TextStyle(font: bold, fontSize: 8)))).toList(),
            ),
            ...items.map((item) => pw.TableRow(children: [
              '${item['tableNumber'] ?? '—'}', '*****', value(item, 'bookingIdNumber'),
              value(item, 'visitedPersonName'), value(item, 'sector'), value(item, 'wing'),
              item['oneTimeVisit'] == true ? 'Еднократна' : '—',
            ].map((text) => pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(text, style: const pw.TextStyle(fontSize: 8)))).toList())),
          ],
        ),
        pw.SizedBox(height: 18),
        pw.Row(children: [
          pw.Expanded(child: pw.Column(children: [pw.Divider(), pw.Text('Одговорно лице', style: const pw.TextStyle(fontSize: 9))])),
          pw.SizedBox(width: 36),
          pw.Expanded(child: pw.Column(children: [pw.Divider(), pw.Text('Потпис', style: const pw.TextStyle(fontSize: 9))])),
        ]),
        pw.SizedBox(height: 10),
        pw.Align(alignment: pw.Alignment.centerRight, child: pw.Text('е‑Поднесоци · ${formatDate(date)} · Група $groupNumber', style: const pw.TextStyle(fontSize: 8, color: PdfColors.blueGrey700))),
      ],
    ));
    return document.save();
  }

  Future<void> printVisitRoster(DateTime date, int groupNumber, {String? sectorFilter}) async {
    final bytes = await buildVisitRosterPdf(date, groupNumber, sectorFilter: sectorFilter);
    final sectorPart = sectorFilter == null ? 'site-sektori' : visitRosterFilePart(sectorFilter);
    await Printing.layoutPdf(name: 'poseti-${dateKey(date)}-grupa-$groupNumber-$sectorPart.pdf', onLayout: (_) async => bytes);
  }

  Future<void> downloadVisitRoster(DateTime date, int groupNumber, {String? sectorFilter}) async {
    final bytes = await buildVisitRosterPdf(date, groupNumber, sectorFilter: sectorFilter);
    final sectorPart = sectorFilter == null ? 'site-sektori' : visitRosterFilePart(sectorFilter);
    final saved = await file_picker.FilePicker.saveFile(fileName: 'spisok-poseti-${dateKey(date)}-grupa-$groupNumber-$sectorPart.pdf',
      bytes: bytes, mimeType: 'application/pdf', dialogTitle: 'Зачувај список за посети');
    if (!mounted || saved == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('PDF списокот е зачуван.')),
    );
  }

  Future<void> editBooking({
    required DateTime date,
    required int groupNumber,
    Map<String, dynamic>? item,
  }) async {
    final bookingName = TextEditingController(text: item?['bookingName']?.toString() ?? '');
    final bookingIdNumber = TextEditingController(text: item?['bookingIdNumber']?.toString() ?? '');
    final visitedPersonName = TextEditingController(text: item?['visitedPersonName']?.toString() ?? '');
    final sector = TextEditingController(text: item?['sector']?.toString() ?? '');
    final wing = TextEditingController(text: item?['wing']?.toString() ?? '');
    var oneTimeVisit = item?['oneTimeVisit'] == true;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(item == null ? 'Закажи посета' : 'Уреди резервација'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Align(alignment: Alignment.centerLeft, child: Text('${formatDate(date)} · Група $groupNumber')),
                const SizedBox(height: 8),
                const Align(alignment: Alignment.centerLeft, child: Text('Системот автоматски ја резервира првата слободна од 12-те маси.')),
                const SizedBox(height: 12),
                TextField(controller: bookingName, textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Име и презиме на лицето што закажува', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: bookingIdNumber, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'ID број на лицето што закажува', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: visitedPersonName, textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Име и презиме на лицето што ќе го посети', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: sector, textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Сектор на лицето што се посетува', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: wing, textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Крило на лицето што се посетува', border: OutlineInputBorder())),
                CheckboxListTile(contentPadding: EdgeInsets.zero, value: oneTimeVisit,
                  onChanged: (value) => setDialogState(() => oneTimeVisit = value ?? false),
                  title: const Text('Еднократна посета'), controlAffinity: ListTileControlAffinity.leading),
              ]),
            ),
          ),
          actions: [
            if (item != null)
              TextButton(
                onPressed: () async {
                  try {
                    await widget.api.deleteVisitBooking(item['id'].toString());
                    if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                  } on ApiException catch (e) {
                    if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.message)));
                  }
                },
                child: const Text('Ослободи маса'),
              ),
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Откажи')),
            FilledButton(
              onPressed: () async {
                try {
                  await widget.api.saveVisitBooking(
                    id: item?['id']?.toString(), date: dateKey(date), groupNumber: groupNumber,
                    bookingName: bookingName.text.trim(), bookingIdNumber: bookingIdNumber.text.trim(),
                    visitedPersonName: visitedPersonName.text.trim(),
                    sector: sector.text.trim(), wing: wing.text.trim(),
                    oneTimeVisit: oneTimeVisit,
                  );
                  if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                } on ApiException catch (e) {
                  if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.message)));
                }
              },
              child: const Text('Зачувај резервација'),
            ),
          ],
        ),
      ),
    );
    bookingName.dispose();
    bookingIdNumber.dispose();
    visitedPersonName.dispose();
    sector.dispose();
    wing.dispose();
    if (saved == true) await refreshVisits();
  }

  bool _isPastDate(DateTime date) =>
      DateTime(date.year, date.month, date.day).isBefore(serverToday);

  Widget bookingSection(DateTime date, int groupNumber) {
    final items = bookingsFor(date, groupNumber);
    final byTable = <int, Map<String, dynamic>>{
      for (final item in items) (item['tableNumber'] as num).toInt(): item,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Маси · ${items.length}/12 резервирани', style: const TextStyle(fontWeight: FontWeight.w600))),
          TextButton.icon(onPressed: _isPastDate(date) ? null : () => editBooking(date: date, groupNumber: groupNumber),
            icon: const Icon(Icons.add, size: 18), label: const Text('Закажи посета')),
        ]),
        if (items.isNotEmpty) ...[
          Wrap(spacing: 8, runSpacing: 4, children: [
            OutlinedButton.icon(onPressed: () => downloadVisitRoster(date, groupNumber),
              icon: const Icon(Icons.download_outlined, size: 18), label: const Text('Преземи сите')),
            OutlinedButton.icon(onPressed: () => printVisitRoster(date, groupNumber),
              icon: const Icon(Icons.print_outlined, size: 18), label: const Text('Печати сите')),
          ]),
          const Padding(
            padding: EdgeInsets.only(top: 8, bottom: 2),
            child: Text('Посебен список по сектор:', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
          ...visitRosterSectors(items).map((sector) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('$sector · ${visitRosterSectorCount(items, sector)}'),
              OutlinedButton.icon(onPressed: () => downloadVisitRoster(date, groupNumber, sectorFilter: sector),
                icon: const Icon(Icons.download_outlined, size: 16), label: const Text('Преземи')),
              OutlinedButton.icon(onPressed: () => printVisitRoster(date, groupNumber, sectorFilter: sector),
                icon: const Icon(Icons.print_outlined, size: 16), label: const Text('Печати')),
            ]),
          )),
        ],
        if (_isPastDate(date))
          const Padding(padding: EdgeInsets.only(bottom: 6), child: Text('Резервација може да се направи за денес или иден датум.', style: TextStyle(color: Color(0xFF637184), fontSize: 12))),
        Wrap(spacing: 6, runSpacing: 4, children: List.generate(12, (index) {
          final table = index + 1;
          final item = byTable[table];
          final occupied = item != null;
          final name = item?['bookingName']?.toString() ?? '';
          final shortName = name.length > 11 ? '${name.substring(0, 10)}…' : name;
          final oneTime = item?['oneTimeVisit'] == true;
          return ActionChip(
            avatar: Icon(occupied ? Icons.event_seat : Icons.event_seat_outlined, size: 16),
            label: Text(occupied ? '$table · $shortName${oneTime ? ' · 1×' : ''}' : '$table · Слободна'),
            tooltip: occupied ? 'Маса $table · $name · ID ${item['bookingIdNumber']} · Посета кај: ${item['visitedPersonName']} · Сектор: ${item['sector'] ?? '—'} · Крило: ${item['wing'] ?? '—'}${oneTime ? ' · еднократна' : ''} · Запишано: ${formatLocalTimestamp(item['createdAt'])}' : 'Маса $table е слободна',
            onPressed: _isPastDate(date) ? null : () => editBooking(date: date, groupNumber: groupNumber, item: item),
          );
        })),
      ]),
    );
  }

  Future<void> editVisit({
    required DateTime date,
    required String type,
    int? groupNumber,
    Map<String, dynamic>? item,
  }) async {
    final time = TextEditingController(text: item?['time']?.toString() ?? '');
    final details = TextEditingController(text: item?['details']?.toString() ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(type == 'free_viewing'
            ? item == null ? 'Додај слободно видување' : 'Уреди слободно видување'
            : item == null ? 'Распоред за група $groupNumber' : 'Уреди група $groupNumber'),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Align(alignment: Alignment.centerLeft, child: Text(formatDate(date))),
            const SizedBox(height: 12),
            TextField(
              controller: time,
              decoration: const InputDecoration(
                labelText: 'Време (по избор)',
                hintText: 'пример: 10:00–11:00',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: details,
              minLines: 2,
              maxLines: 5,
              maxLength: 1200,
              decoration: const InputDecoration(
                labelText: 'Опис / забелешка',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Откажи')),
          FilledButton(
            onPressed: () async {
              try {
                await widget.api.saveVisit(
                  id: item?['id']?.toString(),
                  date: dateKey(date),
                  type: type,
                  groupNumber: groupNumber,
                  time: time.text.trim(),
                  details: details.text.trim(),
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext, true);
              } on ApiException catch (e) {
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.message)));
                }
              }
            },
            child: const Text('Зачувај'),
          ),
        ],
      ),
    );
    time.dispose();
    details.dispose();
    if (saved == true) await refreshVisits();
  }

  Future<void> removeVisit(Map<String, dynamic> item) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Избриши ја посетата?'),
        content: const Text('Оваа промена веднаш ќе се прикаже кај сите корисници.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Откажи')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Избриши')),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await widget.api.deleteVisit(item['id'].toString());
      await refreshVisits();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Widget visitRow(DateTime date, String type, int? groupNumber, Map<String, dynamic>? item) {
    final free = type == 'free_viewing';
    final title = free ? 'Слободно видување' : 'Група $groupNumber';
    final subtitle = item == null
        ? free ? 'Нема внесено слободно видување' : 'Нема внесен распоред'
        : [
            if ((item['time']?.toString() ?? '').isNotEmpty) item['time'].toString(),
            if ((item['details']?.toString() ?? '').isNotEmpty) item['details'].toString(),
            'Изменил/а: ${item['updatedBy'] ?? 'корисник'}',
          ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(top: 6),
      child: ListTile(
        dense: true,
        leading: Icon(free ? Icons.event_available_outlined : Icons.groups_outlined,
            color: free ? const Color(0xFFB36A00) : const Color(0xFF147A70)),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: Wrap(children: [
          IconButton(
            tooltip: item == null ? 'Додај распоред' : 'Уреди',
            onPressed: () => editVisit(date: date, type: type, groupNumber: groupNumber, item: item),
            icon: Icon(item == null ? Icons.add_circle_outline : Icons.edit_outlined),
          ),
          if (item != null)
            IconButton(
              tooltip: 'Избриши',
              onPressed: () => removeVisit(item),
              icon: const Icon(Icons.delete_outline, color: Color(0xFFB3261E)),
            ),
        ]),
      ),
    );
  }

  Widget dayCard(DateTime date) {
    final entries = dayVisits(date);
    final dayIndex = date.weekday - 1;
    final maxGroup = date.weekday >= 6 ? 3 : 1;
    final groups = entries.where((v) => v['type'] == 'group').toList();
    final free = entries.where((v) => v['type'] == 'free_viewing').toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${weekdays[dayIndex]} · ${formatDate(date)}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          ]),
          for (var group = 1; group <= maxGroup; group++) ...[
            visitRow(date, 'group', group, groupEntry(groups, group)),
            bookingSection(date, group),
          ],
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 4),
            child: Row(children: [
              const Expanded(child: Text('Слободни видувања', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF8A5A00)))),
              TextButton.icon(
                onPressed: () => editVisit(date: date, type: 'free_viewing'),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Додај'),
              ),
            ]),
          ),
          if (free.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Text('Нема внесено слободно видување за овој ден.', style: TextStyle(color: Color(0xFF637184))),
            )
          else
            for (final item in free) visitRow(date, 'free_viewing', null, item),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.calendar_month_outlined, color: Color(0xFF147A70)),
              const SizedBox(width: 8),
              Expanded(child: Text('Календар на посети', style: Theme.of(context).textTheme.titleLarge)),
              Icon(live ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                  color: live ? const Color(0xFF16804A) : const Color(0xFF8A5A00)),
              const SizedBox(width: 4),
              Text(live ? 'Во живо' : 'Се поврзува…', style: Theme.of(context).textTheme.bodySmall),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              IconButton(onPressed: () { setState(() => weekStart = weekStart.subtract(const Duration(days: 7))); refreshVisits(); }, icon: const Icon(Icons.chevron_left)),
              Expanded(child: TextButton.icon(
                 onPressed: chooseCalendarDate,
                 icon: const Icon(Icons.calendar_month_outlined, size: 18),
                 label: Text(weekLabel(), maxLines: 1, overflow: TextOverflow.ellipsis,
                     textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleSmall),
               )),
              IconButton(onPressed: () { setState(() => weekStart = weekStart.add(const Duration(days: 7))); refreshVisits(); }, icon: const Icon(Icons.chevron_right)),
              IconButton(tooltip: 'Оваа недела', onPressed: () { setState(() => weekStart = DateTime(serverToday.year, serverToday.month, serverToday.day - serverToday.weekday + 1)); refreshVisits(); }, icon: const Icon(Icons.today_outlined)),
            ]),
            const Text('Понеделник–петок: 1 група · Сабота и недела: по 3 групи. Секоја група има 12 маси; резервацијата автоматски ја зема првата слободна маса. Слободните видувања се внесуваат одделно.',
                style: TextStyle(color: Color(0xFF637184))),
            const SizedBox(height: 10),
            if (loadingVisits && visits.isEmpty)
              const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
            else if (visitsError != null && visits.isEmpty)
              ListTile(title: Text(visitsError!), trailing: IconButton(onPressed: refreshVisits, icon: const Icon(Icons.refresh)))
            else
              for (var day = 0; day < 7; day++) dayCard(weekStart.add(Duration(days: day))),
          ]),
        ),
      );

  @override
  void dispose() {
    disposed = true;
    reconnectTimer?.cancel();
    socketSubscription?.cancel();
    socket?.close();
    super.dispose();
  }
}


class InternalChatPage extends StatefulWidget {
  const InternalChatPage({required this.api, required this.userId, super.key});
  final PortalApi api;
  final String userId;

  @override
  State<InternalChatPage> createState() => _InternalChatPageState();
}

class _InternalChatPageState extends State<InternalChatPage> with WidgetsBindingObserver {
  List<dynamic> conversations = const [];
  bool loading = true;
  WebSocket? socket;
  StreamSubscription<dynamic>? subscription;
  Timer? reconnect;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _connect();
  }

  Future<void> _load() async {
    try {
      final value = await widget.api.chatConversations();
      if (mounted) {
        setState(() {
          conversations = value;
          loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _connect() async {
    try {
      socket = await widget.api.connectChatLive();
      subscription = socket!.listen((event) {
        if (event is String && event != 'pong' && mounted) _load();
      }, onDone: _retry, onError: (_) => _retry());
    } catch (_) {
      _retry();
    }
  }

  void _retry() {
    if (!mounted) return;
    reconnect?.cancel();
    reconnect = Timer(const Duration(seconds: 5), _connect);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    reconnect?.cancel();
    subscription?.cancel();
    socket?.close();
    _load();
    _connect();
  }

  Future<void> _newGroup() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Креирај група'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Име на групата', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Откажи')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Креирај')),
        ],
      ),
    );
    if (ok == true && controller.text.trim().length >= 2) {
      try {
        await widget.api.createChatGroup(controller.text.trim());
        await _load();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e is ApiException ? e.message : 'Групата не е креирана.')),
          );
        }
      }
    }
    controller.dispose();
  }

  Future<void> _newDirect() async {
    try {
      final users = await widget.api.chatUsers();
      if (!mounted) return;
      final peerId = await showDialog<String>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Започни директен разговор'),
          content: SizedBox(
            width: 420,
            height: 420,
            child: ListView(
              children: [
                for (final raw in users)
                  Builder(builder: (context) {
                    final user = Map<String, dynamic>.from(raw as Map);
                    final role = user['role']?.toString() ?? '';
                    return ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                      title: Text(user['displayName']?.toString() ?? user['username']?.toString() ?? 'Корисник'),
                      subtitle: Text(role == 'admin' ? 'Централен администратор' : roles[role] ?? ''),
                      onTap: () => Navigator.pop(d, user['id'].toString()),
                    );
                  }),
              ],
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Затвори'))],
        ),
      );
      if (peerId == null) return;
      await widget.api.startDirectChat(peerId);
      await _load();
      for (final raw in conversations) {
        final item = Map<String, dynamic>.from(raw as Map);
        if (item['type'] == 'direct' && item['peerUserId']?.toString() == peerId) {
          if (mounted) await _open(item);
          break;
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : 'Разговорот не е отворен.')),
        );
      }
    }
  }

  Future<void> _open(Map<String, dynamic> item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ChatThreadPage(
        api: widget.api,
        userId: widget.userId,
        conversation: item,
      )),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Внатрешен чат')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () async {
        final action = await showModalBottomSheet<String>(
          context: context,
          builder: (d) => SafeArea(child: Wrap(children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Нов директен разговор'),
              onTap: () => Navigator.pop(d, 'direct'),
            ),
            ListTile(
              leading: const Icon(Icons.group_add_outlined),
              title: const Text('Креирај група'),
              onTap: () => Navigator.pop(d, 'group'),
            ),
          ])),
        );
        if (action == 'direct') await _newDirect();
        if (action == 'group') await _newGroup();
      },
      icon: const Icon(Icons.add),
      label: const Text('Нов разговор'),
    ),
    body: RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          const Card(child: ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Пораките се чуваат 7 дена.'),
            subtitle: Text('Секој корисник може да креира, да се приклучи, да напушти или да избрише група.'),
          )),
          if (loading && conversations.isEmpty)
            const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator()))
          else if (conversations.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Нема разговори. Креирај група или започни директен разговор.')))
          else
            for (final raw in conversations) _tile(Map<String, dynamic>.from(raw as Map)),
        ],
      ),
    ),
  );

  Widget _tile(Map<String, dynamic> item) {
    final group = item['type'] == 'group';
    final joined = item['joined'] == 1 || item['joined'] == true;
    final title = item['title']?.toString().isNotEmpty == true ? item['title'].toString() : 'Разговор';
    final id = item['id'].toString();
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(child: Icon(group ? Icons.groups_outlined : Icons.person_outline)),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(group
            ? '${joined ? 'Група' : 'Отворена група'} · ${item['memberCount']?.toString() ?? '0'} членови'
            : item['lastMessage']?.toString().isNotEmpty == true ? item['lastMessage'].toString() : 'Директен разговор'),
        trailing: group && !joined
            ? TextButton(
                onPressed: () async {
                  try {
                    await widget.api.joinChatGroup(id);
                    await _load();
                    for (final raw in conversations) {
                      final entry = Map<String, dynamic>.from(raw as Map);
                      if (entry['id'] == id) {
                        await _open(entry);
                        break;
                      }
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(e is ApiException ? e.message : 'Не успеа приклучувањето.')),
                      );
                    }
                  }
                },
                child: const Text('Приклучи се'),
              )
            : const Icon(Icons.chevron_right),
        onTap: joined ? () => _open(item) : null,
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    reconnect?.cancel();
    subscription?.cancel();
    socket?.close();
    super.dispose();
  }
}

class ChatThreadPage extends StatefulWidget {
  const ChatThreadPage({required this.api, required this.userId, required this.conversation, super.key});
  final PortalApi api;
  final String userId;
  final Map<String, dynamic> conversation;

  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> with WidgetsBindingObserver {
  final TextEditingController composer = TextEditingController();
  List<dynamic> messages = const [];
  bool loading = true;
  bool sending = false;
  file_picker.PlatformFile? pendingAttachment;
  Uint8List? pendingAttachmentBytes;
  final Map<String, Future<Uint8List>> attachmentCache = {};
  WebSocket? socket;
  StreamSubscription<dynamic>? subscription;
  Timer? reconnect;

  String get id => widget.conversation['id'].toString();
  bool get group => widget.conversation['type'] == 'group';

  @override
  void initState() {
    super.initState();
    _load();
    _connect();
  }

  Future<void> _load() async {
    try {
      final value = await widget.api.chatMessages(id);
      if (mounted) {
        setState(() {
          messages = value;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : 'Пораките не се достапни.')),
        );
      }
    }
  }

  Future<void> _connect() async {
    try {
      socket = await widget.api.connectChatLive();
      subscription = socket!.listen((event) {
        if (event is String && event != 'pong') {
          try {
            final data = Map<String, dynamic>.from(jsonDecode(event) as Map);
            if (data['conversationId'] == id && mounted) _load();
          } catch (_) {}
        }
      }, onDone: _retry, onError: (_) => _retry());
    } catch (_) {
      _retry();
    }
  }

  void _retry() {
    if (!mounted) return;
    reconnect?.cancel();
    reconnect = Timer(const Duration(seconds: 5), _connect);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    reconnect?.cancel();
    subscription?.cancel();
    socket?.close();
    _load();
    _connect();
  }

  Future<void> _pickAttachment() async {
    try {
      final files = await file_picker.FilePicker.pickFiles(type: file_picker.FileType.any);
      if (files.isEmpty) return;
      final file = files.single;
      final bytes = await file.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Дозволени се прилози до 10 MB.')),
          );
        }
        return;
      }
      if (bytes.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Не може да се прочита избраната датотека.')),
          );
        }
        return;
      }
      if (mounted) {
        setState(() {
          pendingAttachment = file;
          pendingAttachmentBytes = bytes;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Избирањето на прилогот не успеа.')),
        );
      }
    }
  }

  Future<void> _downloadAttachment(Map<String, dynamic> item) async {
    final attachmentId = item['attachmentId']?.toString() ?? '';
    final fileName = item['attachmentName']?.toString() ?? 'prilog';
    if (attachmentId.isEmpty) return;
    try {
      final bytes = await widget.api.chatAttachment(id, attachmentId);
      await file_picker.FilePicker.saveFile(fileName: fileName, bytes: bytes);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : 'Преземањето на прилогот не успеа.')),
        );
      }
    }
  }

  Widget _attachmentWidget(Map<String, dynamic> item) {
    final attachmentId = item['attachmentId']?.toString() ?? '';
    final name = item['attachmentName']?.toString() ?? 'Прилог';
    final type = item['attachmentType']?.toString() ?? '';
    final size = (item['attachmentSize'] as num?)?.toInt() ?? 0;
    final image = const {'image/jpeg', 'image/png', 'image/gif', 'image/webp'}.contains(type);
    final future = attachmentCache.putIfAbsent(
      attachmentId,
      () => widget.api.chatAttachment(id, attachmentId),
    );
    return InkWell(
      onTap: () => _downloadAttachment(item),
      borderRadius: BorderRadius.circular(12),
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 6),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: image
              ? FutureBuilder<Uint8List>(
                  future: future,
                  builder: (context, snapshot) => snapshot.hasData
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.memory(snapshot.data!, width: 260, height: 180, fit: BoxFit.cover),
                          ),
                          const SizedBox(height: 6),
                          Text('$name · ${(size / (1024 * 1024)).toStringAsFixed(2)} MB',
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ])
                      : SizedBox(
                          width: 260,
                          height: 72,
                          child: Center(
                            child: snapshot.hasError
                                ? const Text('Фотографијата не може да се вчита.')
                                : const CircularProgressIndicator(),
                          ),
                        ),
                )
              : ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.attach_file),
                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${(size / (1024 * 1024)).toStringAsFixed(2)} MB · Притисни за преземање'),
                  trailing: const Icon(Icons.download_outlined),
                ),
        ),
      ),
    );
  }

  Future<void> _send() async {
    final value = composer.text.trim();
    final attachment = pendingAttachment;
    if ((value.isEmpty && attachment == null) || sending) return;
    setState(() => sending = true);
    try {
      if (attachment != null) {
        final extension = (attachment.extension ?? '').toLowerCase();
        final mimeType = switch (extension) {
          'jpg' || 'jpeg' => 'image/jpeg',
          'png' => 'image/png',
          'gif' => 'image/gif',
          'webp' => 'image/webp',
          'heic' => 'image/heic',
          _ => 'application/octet-stream',
        };
        await widget.api.uploadChatAttachment(id, pendingAttachmentBytes!, attachment.name, mimeType, value);
        composer.clear();
        setState(() {
          pendingAttachment = null;
          pendingAttachmentBytes = null;
        });
      } else {
        await widget.api.sendChatMessage(id, value);
        composer.clear();
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : 'Пораката не е испратена.')),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> _manageMembers() async {
    try {
      final initial = await widget.api.chatMembers(id);
      final users = await widget.api.chatUsers();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          var members = List<dynamic>.from(initial['members'] as List? ?? const []);
          var canManage = initial['canManage'] == true;
          var busy = false;

          Future<void> refreshMembers(StateSetter setDialogState) async {
            final latest = await widget.api.chatMembers(id);
            if (!dialogContext.mounted) return;
            setDialogState(() {
              members = List<dynamic>.from(latest['members'] as List? ?? const []);
              canManage = latest['canManage'] == true;
            });
          }

          Future<void> addMembers(StateSetter setDialogState) async {
            final existing = members.map((item) => (item as Map)['id'].toString()).toSet();
            final selected = <String>{};
            final selectedIds = await showDialog<List<String>>(
              context: dialogContext,
              builder: (selectionContext) => StatefulBuilder(
                builder: (selectionContext, setSelectionState) => AlertDialog(
                  title: const Text('Додај членови'),
                  content: SizedBox(
                    width: 420,
                    height: 420,
                    child: ListView(
                      children: [
                        for (final raw in users)
                          Builder(builder: (context) {
                            final user = Map<String, dynamic>.from(raw as Map);
                            final userId = user['id'].toString();
                            if (existing.contains(userId)) return const SizedBox.shrink();
                            final name = user['displayName']?.toString().isNotEmpty == true
                                ? user['displayName'].toString()
                                : user['username']?.toString() ?? 'Корисник';
                            final role = user['role']?.toString() ?? '';
                            return CheckboxListTile(
                              value: selected.contains(userId),
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(name),
                              subtitle: Text(roles[role] ?? (role == 'admin' ? 'Администратор' : '')),
                              onChanged: (checked) => setSelectionState(() {
                                if (checked == true) {
                                  selected.add(userId);
                                } else {
                                  selected.remove(userId);
                                }
                              }),
                            );
                          }),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(selectionContext), child: const Text('Откажи')),
                    FilledButton(
                      onPressed: selected.isEmpty ? null : () => Navigator.pop(selectionContext, selected.toList()),
                      child: Text('Додај (${selected.length})'),
                    ),
                  ],
                ),
              ),
            );
            if (selectedIds == null || selectedIds.isEmpty) return;
            setDialogState(() => busy = true);
            try {
              await widget.api.addChatMembers(id, selectedIds);
              await refreshMembers(setDialogState);
              await _load();
            } on ApiException catch (e) {
              if (dialogContext.mounted) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.message)));
              }
            } finally {
              if (dialogContext.mounted) setDialogState(() => busy = false);
            }
          }

          return StatefulBuilder(
            builder: (dialogContext, setDialogState) => AlertDialog(
              title: Text('Членови · ${members.length}'),
              content: SizedBox(
                width: 440,
                height: 420,
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                        child: FilledButton.icon(
                          onPressed: busy ? null : () => addMembers(setDialogState),
                          icon: const Icon(Icons.person_add_alt_1),
                          label: const Text('Додај членови'),
                        ),
                      ),
                    if (!canManage)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text('Можеш да додаваш членови и да ја напуштиш групата. Само креирачот или администраторот може да отстрани друг член.'),
                      ),
                    Expanded(
                      child: members.isEmpty
                          ? const Center(child: Text('Нема членови.'))
                          : ListView(
                              children: [
                                for (final raw in members)
                                  Builder(builder: (context) {
                                    final member = Map<String, dynamic>.from(raw as Map);
                                    final memberId = member['id'].toString();
                                    final name = member['displayName']?.toString().isNotEmpty == true
                                        ? member['displayName'].toString()
                                        : member['username']?.toString() ?? 'Корисник';
                                    final role = member['role']?.toString() ?? '';
                                    final removable = canManage && memberId != widget.userId;
                                    final creatorId = widget.conversation['createdBy']?.toString() ?? '';
                                    final details = roles[role] ?? (role == 'admin' ? 'Администратор' : 'Корисник');
                                    return ListTile(
                                      leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                                      title: Text(name),
                                      subtitle: Text('$details${memberId == creatorId ? ' · Креирач' : ''}'),
                                      trailing: removable
                                          ? IconButton(
                                              tooltip: 'Отстрани член',
                                              icon: const Icon(Icons.person_remove_outlined),
                                              onPressed: busy
                                                  ? null
                                                  : () async {
                                                      final confirm = await showDialog<bool>(
                                                        context: dialogContext,
                                                        builder: (confirmContext) => AlertDialog(
                                                          title: const Text('Отстрани член?'),
                                                          content: Text('Корисникот „$name“ ќе биде отстранет од групата и ќе го изгуби пристапот до неа.'),
                                                          actions: [
                                                            TextButton(onPressed: () => Navigator.pop(confirmContext, false), child: const Text('Откажи')),
                                                            FilledButton(onPressed: () => Navigator.pop(confirmContext, true), child: const Text('Отстрани')),
                                                          ],
                                                        ),
                                                      );
                                                      if (confirm != true) return;
                                                      setDialogState(() => busy = true);
                                                      try {
                                                        await widget.api.removeChatMember(id, memberId);
                                                        await refreshMembers(setDialogState);
                                                        await _load();
                                                      } on ApiException catch (e) {
                                                        if (dialogContext.mounted) {
                                                          ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.message)));
                                                        }
                                                      } finally {
                                                        if (dialogContext.mounted) setDialogState(() => busy = false);
                                                      }
                                                    },
                                            )
                                          : null,
                                    );
                                  }),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Затвори')),
              ],
            ),
          );
        },
      );
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Членовите не се достапни.')));
    }
  }

  Future<void> _groupAction(String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(action == 'delete' ? 'Избриши ја групата?' : 'Напушти ја групата?'),
        content: Text(action == 'delete'
            ? 'Групата и сите нејзини пораки ќе бидат избришани за сите членови.'
            : 'Ќе излезеш од групата. Може повторно да ѝ се приклучиш.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Откажи')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(action == 'delete' ? 'Избриши' : 'Напушти')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      if (action == 'delete') {
        await widget.api.deleteChatGroup(id);
      } else {
        await widget.api.leaveChatGroup(id);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : 'Дејството не успеа.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.conversation['title']?.toString() ?? 'Разговор', maxLines: 1, overflow: TextOverflow.ellipsis),
        if (group) const Text('Пораките се чуваат 7 дена.', style: TextStyle(fontSize: 11, fontWeight: FontWeight.normal)),
      ]),
      actions: [
        if (group)
          IconButton(
            tooltip: 'Членови на групата',
            onPressed: _manageMembers,
            icon: const Icon(Icons.groups_outlined),
          ),
        if (group)
          PopupMenuButton<String>(
            onSelected: _groupAction,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'leave', child: Text('Напушти група')),
              PopupMenuItem(value: 'delete', child: Text('Избриши група за сите')),
            ],
          ),
      ],
    ),
    body: Column(children: [
      Expanded(
        child: loading && messages.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : messages.isEmpty
                ? const Center(child: Text('Нема пораки. Започни го разговорот.'))
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final item = Map<String, dynamic>.from(messages[messages.length - index - 1] as Map);
                      final own = item['senderId']?.toString() == widget.userId;
                      return Align(
                        alignment: own ? Alignment.centerRight : Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Card(
                            color: own ? const Color(0xFFDCEFEA) : const Color(0xFFF0F2F5),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                if (group || !own)
                                  Text(item['senderName']?.toString() ?? '', style: Theme.of(context).textTheme.labelSmall),
                                if (item['attachmentId']?.toString().isNotEmpty == true)
                                  _attachmentWidget(item),
                                if (item['body']?.toString().isNotEmpty == true)
                                  Text(item['body'].toString()),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Text(formatLocalTimestamp(item['createdAt']), style: Theme.of(context).textTheme.labelSmall),
                                ),
                              ]),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (pendingAttachment != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  const Icon(Icons.attach_file, size: 18),
                  const SizedBox(width: 6),
                  Expanded(child: Text(pendingAttachment!.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  IconButton(
                    tooltip: 'Отстрани прилог',
                    onPressed: sending ? null : () => setState(() {
                      pendingAttachment = null;
                      pendingAttachmentBytes = null;
                    }),
                    icon: const Icon(Icons.close),
                  ),
                ]),
              ),
            Row(children: [
              IconButton(
                onPressed: sending ? null : _pickAttachment,
                tooltip: 'Додај фотографија или прилог до 10 MB',
                icon: const Icon(Icons.attach_file),
              ),
              Expanded(
                child: TextField(
                controller: composer,
                minLines: 1,
                maxLines: 5,
                maxLength: 4000,
                decoration: const InputDecoration(hintText: 'Напиши порака…', border: OutlineInputBorder(), counterText: ''),
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: sending ? null : _send,
              tooltip: 'Испрати',
              icon: sending ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
            ),
            ]),
          ]),
        ),
      ),
    ]),
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    reconnect?.cancel();
    subscription?.cancel();
    socket?.close();
    composer.dispose();
    super.dispose();
  }
}
), '');

  Future<Uint8List> buildVisitRosterPdf(DateTime date, int groupNumber, {String? sectorFilter}) async {
    final items = bookingsFor(date, groupNumber)
      .where((item) => sectorFilter == null || visitRosterSector(item).toLowerCase() == sectorFilter.toLowerCase())
      .toList()
      ..sort((a, b) => (a['tableNumber'] as num).compareTo(b['tableNumber'] as num));
    final regular = await PdfGoogleFonts.notoSansRegular();
    final bold = await PdfGoogleFonts.notoSansBold();
    final document = pw.Document();
    String value(Map<String, dynamic> item, String key) {
      final text = item[key]?.toString().trim() ?? '';
      return text.isEmpty ? '—' : text;
    }
    document.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      margin: const pw.EdgeInsets.all(24),
      build: (context) => [
        pw.Text('СПИСОК ЗА ПОСЕТИ', style: pw.TextStyle(font: bold, fontSize: 18)),
        pw.SizedBox(height: 5),
        pw.Text('Датум: ${formatDate(date)}    Група: $groupNumber    Вкупно резервации: ${items.length}', style: const pw.TextStyle(fontSize: 11)),
        pw.SizedBox(height: 14),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
          columnWidths: const {
            0: pw.FixedColumnWidth(36), 1: pw.FlexColumnWidth(1.5),
            2: pw.FixedColumnWidth(75), 3: pw.FlexColumnWidth(1.6),
            4: pw.FlexColumnWidth(1), 5: pw.FlexColumnWidth(0.8), 6: pw.FixedColumnWidth(72),
          },
          children: [
            pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.blueGrey100),
              children: ['Маса', 'Посетител', 'ID број', 'Лице што се посетува', 'Сектор', 'Крило', 'Забелешка']
                .map((label) => pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(label, style: pw.TextStyle(font: bold, fontSize: 8)))).toList(),
            ),
            ...items.map((item) => pw.TableRow(children: [
              '${item['tableNumber'] ?? '—'}', value(item, 'bookingName'), value(item, 'bookingIdNumber'),
              value(item, 'visitedPersonName'), value(item, 'sector'), value(item, 'wing'),
              item['oneTimeVisit'] == true ? 'Еднократна' : '—',
            ].map((text) => pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(text, style: const pw.TextStyle(fontSize: 8)))).toList())),
          ],
        ),
        pw.SizedBox(height: 18),
        pw.Row(children: [
          pw.Expanded(child: pw.Column(children: [pw.Divider(), pw.Text('Одговорно лице', style: const pw.TextStyle(fontSize: 9))])),
          pw.SizedBox(width: 36),
          pw.Expanded(child: pw.Column(children: [pw.Divider(), pw.Text('Потпис', style: const pw.TextStyle(fontSize: 9))])),
        ]),
        pw.SizedBox(height: 10),
        pw.Align(alignment: pw.Alignment.centerRight, child: pw.Text('е‑Поднесоци · ${formatDate(date)} · Група $groupNumber', style: const pw.TextStyle(fontSize: 8, color: PdfColors.blueGrey700))),
      ],
    ));
    return document.save();
  }

  Future<void> printVisitRoster(DateTime date, int groupNumber) async {
    final bytes = await buildVisitRosterPdf(date, groupNumber);
    await Printing.layoutPdf(name: 'poseti-${dateKey(date)}-grupa-$groupNumber.pdf', onLayout: (_) async => bytes);
  }

  Future<void> downloadVisitRoster(DateTime date, int groupNumber) async {
    final bytes = await buildVisitRosterPdf(date, groupNumber);
    final saved = await file_picker.FilePicker.saveFile(fileName: 'spisok-poseti-${dateKey(date)}-grupa-$groupNumber.pdf',
      bytes: bytes, mimeType: 'application/pdf', dialogTitle: 'Зачувај список за посети');
    if (!mounted || saved == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('PDF списокот е зачуван.')),
    );
  }

  Future<void> editBooking({
    required DateTime date,
    required int groupNumber,
    Map<String, dynamic>? item,
  }) async {
    final bookingName = TextEditingController(text: item?['bookingName']?.toString() ?? '');
    final bookingIdNumber = TextEditingController(text: item?['bookingIdNumber']?.toString() ?? '');
    final visitedPersonName = TextEditingController(text: item?['visitedPersonName']?.toString() ?? '');
    final sector = TextEditingController(text: item?['sector']?.toString() ?? '');
    final wing = TextEditingController(text: item?['wing']?.toString() ?? '');
    var oneTimeVisit = item?['oneTimeVisit'] == true;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(item == null ? 'Закажи посета' : 'Уреди резервација'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Align(alignment: Alignment.centerLeft, child: Text('${formatDate(date)} · Група $groupNumber')),
                const SizedBox(height: 8),
                const Align(alignment: Alignment.centerLeft, child: Text('Системот автоматски ја резервира првата слободна од 12-те маси.')),
                const SizedBox(height: 12),
                TextField(controller: bookingName, textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Име и презиме на лицето што закажува', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: bookingIdNumber, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'ID број на лицето што закажува', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: visitedPersonName, textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Име и презиме на лицето што ќе го посети', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: sector, textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Сектор на лицето што се посетува', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: wing, textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Крило на лицето што се посетува', border: OutlineInputBorder())),
                CheckboxListTile(contentPadding: EdgeInsets.zero, value: oneTimeVisit,
                  onChanged: (value) => setDialogState(() => oneTimeVisit = value ?? false),
                  title: const Text('Еднократна посета'), controlAffinity: ListTileControlAffinity.leading),
              ]),
            ),
          ),
          actions: [
            if (item != null)
              TextButton(
                onPressed: () async {
                  try {
                    await widget.api.deleteVisitBooking(item['id'].toString());
                    if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                  } on ApiException catch (e) {
                    if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.message)));
                  }
                },
                child: const Text('Ослободи маса'),
              ),
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Откажи')),
            FilledButton(
              onPressed: () async {
                try {
                  await widget.api.saveVisitBooking(
                    id: item?['id']?.toString(), date: dateKey(date), groupNumber: groupNumber,
                    bookingName: bookingName.text.trim(), bookingIdNumber: bookingIdNumber.text.trim(),
                    visitedPersonName: visitedPersonName.text.trim(),
                    sector: sector.text.trim(), wing: wing.text.trim(),
                    oneTimeVisit: oneTimeVisit,
                  );
                  if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                } on ApiException catch (e) {
                  if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.message)));
                }
              },
              child: const Text('Зачувај резервација'),
            ),
          ],
        ),
      ),
    );
    bookingName.dispose();
    bookingIdNumber.dispose();
    visitedPersonName.dispose();
    sector.dispose();
    wing.dispose();
    if (saved == true) await refreshVisits();
  }

  bool _isPastDate(DateTime date) =>
      DateTime(date.year, date.month, date.day).isBefore(serverToday);

  Widget bookingSection(DateTime date, int groupNumber) {
    final items = bookingsFor(date, groupNumber);
    final byTable = <int, Map<String, dynamic>>{
      for (final item in items) (item['tableNumber'] as num).toInt(): item,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Маси · ${items.length}/12 резервирани', style: const TextStyle(fontWeight: FontWeight.w600))),
          TextButton.icon(onPressed: _isPastDate(date) ? null : () => editBooking(date: date, groupNumber: groupNumber),
            icon: const Icon(Icons.add, size: 18), label: const Text('Закажи посета')),
        ]),
        if (items.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 4, children: [
            OutlinedButton.icon(onPressed: () => downloadVisitRoster(date, groupNumber),
              icon: const Icon(Icons.download_outlined, size: 18), label: const Text('Преземи список')),
            OutlinedButton.icon(onPressed: () => printVisitRoster(date, groupNumber),
              icon: const Icon(Icons.print_outlined, size: 18), label: const Text('Печати список')),
          ]),
        if (_isPastDate(date))
          const Padding(padding: EdgeInsets.only(bottom: 6), child: Text('Резервација може да се направи за денес или иден датум.', style: TextStyle(color: Color(0xFF637184), fontSize: 12))),
        Wrap(spacing: 6, runSpacing: 4, children: List.generate(12, (index) {
          final table = index + 1;
          final item = byTable[table];
          final occupied = item != null;
          final name = item?['bookingName']?.toString() ?? '';
          final shortName = name.length > 11 ? '${name.substring(0, 10)}…' : name;
          final oneTime = item?['oneTimeVisit'] == true;
          return ActionChip(
            avatar: Icon(occupied ? Icons.event_seat : Icons.event_seat_outlined, size: 16),
            label: Text(occupied ? '$table · $shortName${oneTime ? ' · 1×' : ''}' : '$table · Слободна'),
            tooltip: occupied ? 'Маса $table · $name · ID ${item['bookingIdNumber']} · Посета кај: ${item['visitedPersonName']} · Сектор: ${item['sector'] ?? '—'} · Крило: ${item['wing'] ?? '—'}${oneTime ? ' · еднократна' : ''} · Запишано: ${formatLocalTimestamp(item['createdAt'])}' : 'Маса $table е слободна',
            onPressed: _isPastDate(date) ? null : () => editBooking(date: date, groupNumber: groupNumber, item: item),
          );
        })),
      ]),
    );
  }

  Future<void> editVisit({
    required DateTime date,
    required String type,
    int? groupNumber,
    Map<String, dynamic>? item,
  }) async {
    final time = TextEditingController(text: item?['time']?.toString() ?? '');
    final details = TextEditingController(text: item?['details']?.toString() ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(type == 'free_viewing'
            ? item == null ? 'Додај слободно видување' : 'Уреди слободно видување'
            : item == null ? 'Распоред за група $groupNumber' : 'Уреди група $groupNumber'),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Align(alignment: Alignment.centerLeft, child: Text(formatDate(date))),
            const SizedBox(height: 12),
            TextField(
              controller: time,
              decoration: const InputDecoration(
                labelText: 'Време (по избор)',
                hintText: 'пример: 10:00–11:00',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: details,
              minLines: 2,
              maxLines: 5,
              maxLength: 1200,
              decoration: const InputDecoration(
                labelText: 'Опис / забелешка',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Откажи')),
          FilledButton(
            onPressed: () async {
              try {
                await widget.api.saveVisit(
                  id: item?['id']?.toString(),
                  date: dateKey(date),
                  type: type,
                  groupNumber: groupNumber,
                  time: time.text.trim(),
                  details: details.text.trim(),
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext, true);
              } on ApiException catch (e) {
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.message)));
                }
              }
            },
            child: const Text('Зачувај'),
          ),
        ],
      ),
    );
    time.dispose();
    details.dispose();
    if (saved == true) await refreshVisits();
  }

  Future<void> removeVisit(Map<String, dynamic> item) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Избриши ја посетата?'),
        content: const Text('Оваа промена веднаш ќе се прикаже кај сите корисници.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Откажи')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Избриши')),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await widget.api.deleteVisit(item['id'].toString());
      await refreshVisits();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Widget visitRow(DateTime date, String type, int? groupNumber, Map<String, dynamic>? item) {
    final free = type == 'free_viewing';
    final title = free ? 'Слободно видување' : 'Група $groupNumber';
    final subtitle = item == null
        ? free ? 'Нема внесено слободно видување' : 'Нема внесен распоред'
        : [
            if ((item['time']?.toString() ?? '').isNotEmpty) item['time'].toString(),
            if ((item['details']?.toString() ?? '').isNotEmpty) item['details'].toString(),
            'Изменил/а: ${item['updatedBy'] ?? 'корисник'}',
          ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(top: 6),
      child: ListTile(
        dense: true,
        leading: Icon(free ? Icons.event_available_outlined : Icons.groups_outlined,
            color: free ? const Color(0xFFB36A00) : const Color(0xFF147A70)),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: Wrap(children: [
          IconButton(
            tooltip: item == null ? 'Додај распоред' : 'Уреди',
            onPressed: () => editVisit(date: date, type: type, groupNumber: groupNumber, item: item),
            icon: Icon(item == null ? Icons.add_circle_outline : Icons.edit_outlined),
          ),
          if (item != null)
            IconButton(
              tooltip: 'Избриши',
              onPressed: () => removeVisit(item),
              icon: const Icon(Icons.delete_outline, color: Color(0xFFB3261E)),
            ),
        ]),
      ),
    );
  }

  Widget dayCard(DateTime date) {
    final entries = dayVisits(date);
    final dayIndex = date.weekday - 1;
    final maxGroup = date.weekday >= 6 ? 3 : 1;
    final groups = entries.where((v) => v['type'] == 'group').toList();
    final free = entries.where((v) => v['type'] == 'free_viewing').toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${weekdays[dayIndex]} · ${formatDate(date)}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          ]),
          for (var group = 1; group <= maxGroup; group++) ...[
            visitRow(date, 'group', group, groupEntry(groups, group)),
            bookingSection(date, group),
          ],
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 4),
            child: Row(children: [
              const Expanded(child: Text('Слободни видувања', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF8A5A00)))),
              TextButton.icon(
                onPressed: () => editVisit(date: date, type: 'free_viewing'),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Додај'),
              ),
            ]),
          ),
          if (free.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Text('Нема внесено слободно видување за овој ден.', style: TextStyle(color: Color(0xFF637184))),
            )
          else
            for (final item in free) visitRow(date, 'free_viewing', null, item),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.calendar_month_outlined, color: Color(0xFF147A70)),
              const SizedBox(width: 8),
              Expanded(child: Text('Календар на посети', style: Theme.of(context).textTheme.titleLarge)),
              Icon(live ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                  color: live ? const Color(0xFF16804A) : const Color(0xFF8A5A00)),
              const SizedBox(width: 4),
              Text(live ? 'Во живо' : 'Се поврзува…', style: Theme.of(context).textTheme.bodySmall),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              IconButton(onPressed: () { setState(() => weekStart = weekStart.subtract(const Duration(days: 7))); refreshVisits(); }, icon: const Icon(Icons.chevron_left)),
              Expanded(child: TextButton.icon(
                 onPressed: chooseCalendarDate,
                 icon: const Icon(Icons.calendar_month_outlined, size: 18),
                 label: Text(weekLabel(), maxLines: 1, overflow: TextOverflow.ellipsis,
                     textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleSmall),
               )),
              IconButton(onPressed: () { setState(() => weekStart = weekStart.add(const Duration(days: 7))); refreshVisits(); }, icon: const Icon(Icons.chevron_right)),
              IconButton(tooltip: 'Оваа недела', onPressed: () { setState(() => weekStart = DateTime(serverToday.year, serverToday.month, serverToday.day - serverToday.weekday + 1)); refreshVisits(); }, icon: const Icon(Icons.today_outlined)),
            ]),
            const Text('Понеделник–петок: 1 група · Сабота и недела: по 3 групи. Секоја група има 12 маси; резервацијата автоматски ја зема првата слободна маса. Слободните видувања се внесуваат одделно.',
                style: TextStyle(color: Color(0xFF637184))),
            const SizedBox(height: 10),
            if (loadingVisits && visits.isEmpty)
              const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
            else if (visitsError != null && visits.isEmpty)
              ListTile(title: Text(visitsError!), trailing: IconButton(onPressed: refreshVisits, icon: const Icon(Icons.refresh)))
            else
              for (var day = 0; day < 7; day++) dayCard(weekStart.add(Duration(days: day))),
          ]),
        ),
      );

  @override
  void dispose() {
    disposed = true;
    reconnectTimer?.cancel();
    socketSubscription?.cancel();
    socket?.close();
    super.dispose();
  }
}


class InternalChatPage extends StatefulWidget {
  const InternalChatPage({required this.api, required this.userId, super.key});
  final PortalApi api;
  final String userId;

  @override
  State<InternalChatPage> createState() => _InternalChatPageState();
}

class _InternalChatPageState extends State<InternalChatPage> with WidgetsBindingObserver {
  List<dynamic> conversations = const [];
  bool loading = true;
  WebSocket? socket;
  StreamSubscription<dynamic>? subscription;
  Timer? reconnect;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _connect();
  }

  Future<void> _load() async {
    try {
      final value = await widget.api.chatConversations();
      if (mounted) {
        setState(() {
          conversations = value;
          loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _connect() async {
    try {
      socket = await widget.api.connectChatLive();
      subscription = socket!.listen((event) {
        if (event is String && event != 'pong' && mounted) _load();
      }, onDone: _retry, onError: (_) => _retry());
    } catch (_) {
      _retry();
    }
  }

  void _retry() {
    if (!mounted) return;
    reconnect?.cancel();
    reconnect = Timer(const Duration(seconds: 5), _connect);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    reconnect?.cancel();
    subscription?.cancel();
    socket?.close();
    _load();
    _connect();
  }

  Future<void> _newGroup() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Креирај група'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Име на групата', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Откажи')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Креирај')),
        ],
      ),
    );
    if (ok == true && controller.text.trim().length >= 2) {
      try {
        await widget.api.createChatGroup(controller.text.trim());
        await _load();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e is ApiException ? e.message : 'Групата не е креирана.')),
          );
        }
      }
    }
    controller.dispose();
  }

  Future<void> _newDirect() async {
    try {
      final users = await widget.api.chatUsers();
      if (!mounted) return;
      final peerId = await showDialog<String>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Започни директен разговор'),
          content: SizedBox(
            width: 420,
            height: 420,
            child: ListView(
              children: [
                for (final raw in users)
                  Builder(builder: (context) {
                    final user = Map<String, dynamic>.from(raw as Map);
                    final role = user['role']?.toString() ?? '';
                    return ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                      title: Text(user['displayName']?.toString() ?? user['username']?.toString() ?? 'Корисник'),
                      subtitle: Text(role == 'admin' ? 'Централен администратор' : roles[role] ?? ''),
                      onTap: () => Navigator.pop(d, user['id'].toString()),
                    );
                  }),
              ],
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Затвори'))],
        ),
      );
      if (peerId == null) return;
      await widget.api.startDirectChat(peerId);
      await _load();
      for (final raw in conversations) {
        final item = Map<String, dynamic>.from(raw as Map);
        if (item['type'] == 'direct' && item['peerUserId']?.toString() == peerId) {
          if (mounted) await _open(item);
          break;
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : 'Разговорот не е отворен.')),
        );
      }
    }
  }

  Future<void> _open(Map<String, dynamic> item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ChatThreadPage(
        api: widget.api,
        userId: widget.userId,
        conversation: item,
      )),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Внатрешен чат')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () async {
        final action = await showModalBottomSheet<String>(
          context: context,
          builder: (d) => SafeArea(child: Wrap(children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Нов директен разговор'),
              onTap: () => Navigator.pop(d, 'direct'),
            ),
            ListTile(
              leading: const Icon(Icons.group_add_outlined),
              title: const Text('Креирај група'),
              onTap: () => Navigator.pop(d, 'group'),
            ),
          ])),
        );
        if (action == 'direct') await _newDirect();
        if (action == 'group') await _newGroup();
      },
      icon: const Icon(Icons.add),
      label: const Text('Нов разговор'),
    ),
    body: RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          const Card(child: ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Пораките се чуваат 7 дена.'),
            subtitle: Text('Секој корисник може да креира, да се приклучи, да напушти или да избрише група.'),
          )),
          if (loading && conversations.isEmpty)
            const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator()))
          else if (conversations.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Нема разговори. Креирај група или започни директен разговор.')))
          else
            for (final raw in conversations) _tile(Map<String, dynamic>.from(raw as Map)),
        ],
      ),
    ),
  );

  Widget _tile(Map<String, dynamic> item) {
    final group = item['type'] == 'group';
    final joined = item['joined'] == 1 || item['joined'] == true;
    final title = item['title']?.toString().isNotEmpty == true ? item['title'].toString() : 'Разговор';
    final id = item['id'].toString();
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(child: Icon(group ? Icons.groups_outlined : Icons.person_outline)),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(group
            ? '${joined ? 'Група' : 'Отворена група'} · ${item['memberCount']?.toString() ?? '0'} членови'
            : item['lastMessage']?.toString().isNotEmpty == true ? item['lastMessage'].toString() : 'Директен разговор'),
        trailing: group && !joined
            ? TextButton(
                onPressed: () async {
                  try {
                    await widget.api.joinChatGroup(id);
                    await _load();
                    for (final raw in conversations) {
                      final entry = Map<String, dynamic>.from(raw as Map);
                      if (entry['id'] == id) {
                        await _open(entry);
                        break;
                      }
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(e is ApiException ? e.message : 'Не успеа приклучувањето.')),
                      );
                    }
                  }
                },
                child: const Text('Приклучи се'),
              )
            : const Icon(Icons.chevron_right),
        onTap: joined ? () => _open(item) : null,
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    reconnect?.cancel();
    subscription?.cancel();
    socket?.close();
    super.dispose();
  }
}

class ChatThreadPage extends StatefulWidget {
  const ChatThreadPage({required this.api, required this.userId, required this.conversation, super.key});
  final PortalApi api;
  final String userId;
  final Map<String, dynamic> conversation;

  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> with WidgetsBindingObserver {
  final TextEditingController composer = TextEditingController();
  List<dynamic> messages = const [];
  bool loading = true;
  bool sending = false;
  file_picker.PlatformFile? pendingAttachment;
  Uint8List? pendingAttachmentBytes;
  final Map<String, Future<Uint8List>> attachmentCache = {};
  WebSocket? socket;
  StreamSubscription<dynamic>? subscription;
  Timer? reconnect;

  String get id => widget.conversation['id'].toString();
  bool get group => widget.conversation['type'] == 'group';

  @override
  void initState() {
    super.initState();
    _load();
    _connect();
  }

  Future<void> _load() async {
    try {
      final value = await widget.api.chatMessages(id);
      if (mounted) {
        setState(() {
          messages = value;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : 'Пораките не се достапни.')),
        );
      }
    }
  }

  Future<void> _connect() async {
    try {
      socket = await widget.api.connectChatLive();
      subscription = socket!.listen((event) {
        if (event is String && event != 'pong') {
          try {
            final data = Map<String, dynamic>.from(jsonDecode(event) as Map);
            if (data['conversationId'] == id && mounted) _load();
          } catch (_) {}
        }
      }, onDone: _retry, onError: (_) => _retry());
    } catch (_) {
      _retry();
    }
  }

  void _retry() {
    if (!mounted) return;
    reconnect?.cancel();
    reconnect = Timer(const Duration(seconds: 5), _connect);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    reconnect?.cancel();
    subscription?.cancel();
    socket?.close();
    _load();
    _connect();
  }

  Future<void> _pickAttachment() async {
    try {
      final files = await file_picker.FilePicker.pickFiles(type: file_picker.FileType.any);
      if (files.isEmpty) return;
      final file = files.single;
      final bytes = await file.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Дозволени се прилози до 10 MB.')),
          );
        }
        return;
      }
      if (bytes.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Не може да се прочита избраната датотека.')),
          );
        }
        return;
      }
      if (mounted) {
        setState(() {
          pendingAttachment = file;
          pendingAttachmentBytes = bytes;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Избирањето на прилогот не успеа.')),
        );
      }
    }
  }

  Future<void> _downloadAttachment(Map<String, dynamic> item) async {
    final attachmentId = item['attachmentId']?.toString() ?? '';
    final fileName = item['attachmentName']?.toString() ?? 'prilog';
    if (attachmentId.isEmpty) return;
    try {
      final bytes = await widget.api.chatAttachment(id, attachmentId);
      await file_picker.FilePicker.saveFile(fileName: fileName, bytes: bytes);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : 'Преземањето на прилогот не успеа.')),
        );
      }
    }
  }

  Widget _attachmentWidget(Map<String, dynamic> item) {
    final attachmentId = item['attachmentId']?.toString() ?? '';
    final name = item['attachmentName']?.toString() ?? 'Прилог';
    final type = item['attachmentType']?.toString() ?? '';
    final size = (item['attachmentSize'] as num?)?.toInt() ?? 0;
    final image = const {'image/jpeg', 'image/png', 'image/gif', 'image/webp'}.contains(type);
    final future = attachmentCache.putIfAbsent(
      attachmentId,
      () => widget.api.chatAttachment(id, attachmentId),
    );
    return InkWell(
      onTap: () => _downloadAttachment(item),
      borderRadius: BorderRadius.circular(12),
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 6),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: image
              ? FutureBuilder<Uint8List>(
                  future: future,
                  builder: (context, snapshot) => snapshot.hasData
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.memory(snapshot.data!, width: 260, height: 180, fit: BoxFit.cover),
                          ),
                          const SizedBox(height: 6),
                          Text('$name · ${(size / (1024 * 1024)).toStringAsFixed(2)} MB',
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ])
                      : SizedBox(
                          width: 260,
                          height: 72,
                          child: Center(
                            child: snapshot.hasError
                                ? const Text('Фотографијата не може да се вчита.')
                                : const CircularProgressIndicator(),
                          ),
                        ),
                )
              : ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.attach_file),
                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${(size / (1024 * 1024)).toStringAsFixed(2)} MB · Притисни за преземање'),
                  trailing: const Icon(Icons.download_outlined),
                ),
        ),
      ),
    );
  }

  Future<void> _send() async {
    final value = composer.text.trim();
    final attachment = pendingAttachment;
    if ((value.isEmpty && attachment == null) || sending) return;
    setState(() => sending = true);
    try {
      if (attachment != null) {
        final extension = (attachment.extension ?? '').toLowerCase();
        final mimeType = switch (extension) {
          'jpg' || 'jpeg' => 'image/jpeg',
          'png' => 'image/png',
          'gif' => 'image/gif',
          'webp' => 'image/webp',
          'heic' => 'image/heic',
          _ => 'application/octet-stream',
        };
        await widget.api.uploadChatAttachment(id, pendingAttachmentBytes!, attachment.name, mimeType, value);
        composer.clear();
        setState(() {
          pendingAttachment = null;
          pendingAttachmentBytes = null;
        });
      } else {
        await widget.api.sendChatMessage(id, value);
        composer.clear();
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : 'Пораката не е испратена.')),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> _manageMembers() async {
    try {
      final initial = await widget.api.chatMembers(id);
      final users = await widget.api.chatUsers();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          var members = List<dynamic>.from(initial['members'] as List? ?? const []);
          var canManage = initial['canManage'] == true;
          var busy = false;

          Future<void> refreshMembers(StateSetter setDialogState) async {
            final latest = await widget.api.chatMembers(id);
            if (!dialogContext.mounted) return;
            setDialogState(() {
              members = List<dynamic>.from(latest['members'] as List? ?? const []);
              canManage = latest['canManage'] == true;
            });
          }

          Future<void> addMembers(StateSetter setDialogState) async {
            final existing = members.map((item) => (item as Map)['id'].toString()).toSet();
            final selected = <String>{};
            final selectedIds = await showDialog<List<String>>(
              context: dialogContext,
              builder: (selectionContext) => StatefulBuilder(
                builder: (selectionContext, setSelectionState) => AlertDialog(
                  title: const Text('Додај членови'),
                  content: SizedBox(
                    width: 420,
                    height: 420,
                    child: ListView(
                      children: [
                        for (final raw in users)
                          Builder(builder: (context) {
                            final user = Map<String, dynamic>.from(raw as Map);
                            final userId = user['id'].toString();
                            if (existing.contains(userId)) return const SizedBox.shrink();
                            final name = user['displayName']?.toString().isNotEmpty == true
                                ? user['displayName'].toString()
                                : user['username']?.toString() ?? 'Корисник';
                            final role = user['role']?.toString() ?? '';
                            return CheckboxListTile(
                              value: selected.contains(userId),
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(name),
                              subtitle: Text(roles[role] ?? (role == 'admin' ? 'Администратор' : '')),
                              onChanged: (checked) => setSelectionState(() {
                                if (checked == true) {
                                  selected.add(userId);
                                } else {
                                  selected.remove(userId);
                                }
                              }),
                            );
                          }),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(selectionContext), child: const Text('Откажи')),
                    FilledButton(
                      onPressed: selected.isEmpty ? null : () => Navigator.pop(selectionContext, selected.toList()),
                      child: Text('Додај (${selected.length})'),
                    ),
                  ],
                ),
              ),
            );
            if (selectedIds == null || selectedIds.isEmpty) return;
            setDialogState(() => busy = true);
            try {
              await widget.api.addChatMembers(id, selectedIds);
              await refreshMembers(setDialogState);
              await _load();
            } on ApiException catch (e) {
              if (dialogContext.mounted) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.message)));
              }
            } finally {
              if (dialogContext.mounted) setDialogState(() => busy = false);
            }
          }

          return StatefulBuilder(
            builder: (dialogContext, setDialogState) => AlertDialog(
              title: Text('Членови · ${members.length}'),
              content: SizedBox(
                width: 440,
                height: 420,
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                        child: FilledButton.icon(
                          onPressed: busy ? null : () => addMembers(setDialogState),
                          icon: const Icon(Icons.person_add_alt_1),
                          label: const Text('Додај членови'),
                        ),
                      ),
                    if (!canManage)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text('Можеш да додаваш членови и да ја напуштиш групата. Само креирачот или администраторот може да отстрани друг член.'),
                      ),
                    Expanded(
                      child: members.isEmpty
                          ? const Center(child: Text('Нема членови.'))
                          : ListView(
                              children: [
                                for (final raw in members)
                                  Builder(builder: (context) {
                                    final member = Map<String, dynamic>.from(raw as Map);
                                    final memberId = member['id'].toString();
                                    final name = member['displayName']?.toString().isNotEmpty == true
                                        ? member['displayName'].toString()
                                        : member['username']?.toString() ?? 'Корисник';
                                    final role = member['role']?.toString() ?? '';
                                    final removable = canManage && memberId != widget.userId;
                                    final creatorId = widget.conversation['createdBy']?.toString() ?? '';
                                    final details = roles[role] ?? (role == 'admin' ? 'Администратор' : 'Корисник');
                                    return ListTile(
                                      leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                                      title: Text(name),
                                      subtitle: Text('$details${memberId == creatorId ? ' · Креирач' : ''}'),
                                      trailing: removable
                                          ? IconButton(
                                              tooltip: 'Отстрани член',
                                              icon: const Icon(Icons.person_remove_outlined),
                                              onPressed: busy
                                                  ? null
                                                  : () async {
                                                      final confirm = await showDialog<bool>(
                                                        context: dialogContext,
                                                        builder: (confirmContext) => AlertDialog(
                                                          title: const Text('Отстрани член?'),
                                                          content: Text('Корисникот „$name“ ќе биде отстранет од групата и ќе го изгуби пристапот до неа.'),
                                                          actions: [
                                                            TextButton(onPressed: () => Navigator.pop(confirmContext, false), child: const Text('Откажи')),
                                                            FilledButton(onPressed: () => Navigator.pop(confirmContext, true), child: const Text('Отстрани')),
                                                          ],
                                                        ),
                                                      );
                                                      if (confirm != true) return;
                                                      setDialogState(() => busy = true);
                                                      try {
                                                        await widget.api.removeChatMember(id, memberId);
                                                        await refreshMembers(setDialogState);
                                                        await _load();
                                                      } on ApiException catch (e) {
                                                        if (dialogContext.mounted) {
                                                          ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.message)));
                                                        }
                                                      } finally {
                                                        if (dialogContext.mounted) setDialogState(() => busy = false);
                                                      }
                                                    },
                                            )
                                          : null,
                                    );
                                  }),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Затвори')),
              ],
            ),
          );
        },
      );
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Членовите не се достапни.')));
    }
  }

  Future<void> _groupAction(String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(action == 'delete' ? 'Избриши ја групата?' : 'Напушти ја групата?'),
        content: Text(action == 'delete'
            ? 'Групата и сите нејзини пораки ќе бидат избришани за сите членови.'
            : 'Ќе излезеш од групата. Може повторно да ѝ се приклучиш.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Откажи')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(action == 'delete' ? 'Избриши' : 'Напушти')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      if (action == 'delete') {
        await widget.api.deleteChatGroup(id);
      } else {
        await widget.api.leaveChatGroup(id);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : 'Дејството не успеа.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.conversation['title']?.toString() ?? 'Разговор', maxLines: 1, overflow: TextOverflow.ellipsis),
        if (group) const Text('Пораките се чуваат 7 дена.', style: TextStyle(fontSize: 11, fontWeight: FontWeight.normal)),
      ]),
      actions: [
        if (group)
          IconButton(
            tooltip: 'Членови на групата',
            onPressed: _manageMembers,
            icon: const Icon(Icons.groups_outlined),
          ),
        if (group)
          PopupMenuButton<String>(
            onSelected: _groupAction,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'leave', child: Text('Напушти група')),
              PopupMenuItem(value: 'delete', child: Text('Избриши група за сите')),
            ],
          ),
      ],
    ),
    body: Column(children: [
      Expanded(
        child: loading && messages.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : messages.isEmpty
                ? const Center(child: Text('Нема пораки. Започни го разговорот.'))
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final item = Map<String, dynamic>.from(messages[messages.length - index - 1] as Map);
                      final own = item['senderId']?.toString() == widget.userId;
                      return Align(
                        alignment: own ? Alignment.centerRight : Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Card(
                            color: own ? const Color(0xFFDCEFEA) : const Color(0xFFF0F2F5),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                if (group || !own)
                                  Text(item['senderName']?.toString() ?? '', style: Theme.of(context).textTheme.labelSmall),
                                if (item['attachmentId']?.toString().isNotEmpty == true)
                                  _attachmentWidget(item),
                                if (item['body']?.toString().isNotEmpty == true)
                                  Text(item['body'].toString()),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Text(formatLocalTimestamp(item['createdAt']), style: Theme.of(context).textTheme.labelSmall),
                                ),
                              ]),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (pendingAttachment != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  const Icon(Icons.attach_file, size: 18),
                  const SizedBox(width: 6),
                  Expanded(child: Text(pendingAttachment!.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  IconButton(
                    tooltip: 'Отстрани прилог',
                    onPressed: sending ? null : () => setState(() {
                      pendingAttachment = null;
                      pendingAttachmentBytes = null;
                    }),
                    icon: const Icon(Icons.close),
                  ),
                ]),
              ),
            Row(children: [
              IconButton(
                onPressed: sending ? null : _pickAttachment,
                tooltip: 'Додај фотографија или прилог до 10 MB',
                icon: const Icon(Icons.attach_file),
              ),
              Expanded(
                child: TextField(
                controller: composer,
                minLines: 1,
                maxLines: 5,
                maxLength: 4000,
                decoration: const InputDecoration(hintText: 'Напиши порака…', border: OutlineInputBorder(), counterText: ''),
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: sending ? null : _send,
              tooltip: 'Испрати',
              icon: sending ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
            ),
            ]),
          ]),
        ),
      ),
    ]),
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    reconnect?.cancel();
    subscription?.cancel();
    socket?.close();
    composer.dispose();
    super.dispose();
  }
}
