import 'package:material_ui/material_ui.dart';
import 'src/api.dart';

const roles = <String, String>{
  'director': 'Директор',
  'closed_unit': 'Зграда (затворено)',
  'open_unit': 'Отворено одделение',
  'semi_open_unit': 'Полуотворено одделение',
  'main_gate': 'Главна капија',
  'visitation': 'Посетувална',
};
const sourceRoles = {'closed_unit', 'open_unit', 'semi_open_unit'};
const receiverRoles = {'main_gate', 'visitation'};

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
        title: 'ZDNP e-ПОДНЕСОЦИ',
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

class LoginScreen extends StatefulWidget {
  const LoginScreen({required this.onLogin, super.key});
  final Future<void> Function(String, String) onLogin;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final form = GlobalKey<FormState>();
  final username = TextEditingController(text: 'NGAD');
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
                const TestBanner(),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Form(
                      key: form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Icon(Icons.account_balance_outlined,
                              size: 46, color: Color(0xFF147A70)),
                          const SizedBox(height: 12),
                          Text('ZDNP · e-ПОДНЕСОЦИ',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineSmall),
                          const SizedBox(height: 22),
                          TextFormField(
                            controller: username,
                            autocorrect: false,
                            decoration: const InputDecoration(
                              labelText: 'Корисничко име',
                              prefixIcon: Icon(Icons.person_outline),
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) => v == null || v.trim().isEmpty
                                ? 'Внеси корисничко име.'
                                : null,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: password,
                            obscureText: true,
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
  bool promptedPassword = false;

  String get role => widget.user['role']?.toString() ?? '';
  bool get admin => role == 'admin';
  bool get source => sourceRoles.contains(role);
  bool get receiver => receiverRoles.contains(role);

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
      if (admin) {
        users = await widget.api.users();
      } else {
        requests = await widget.api.requests();
      }
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Не можам да ги вчитам податоците.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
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
              TextFormField(
                controller: old,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Тековна лозинка',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => v == null || v.isEmpty
                    ? 'Внеси ја тековната лозинка.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: next,
                obscureText: true,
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
                  TextFormField(
                    controller: password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Почетна лозинка (12+ знаци)',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => v == null || v.length < 12
                        ? 'Најмалку 12 знаци.'
                        : null,
                  ),
                  const SizedBox(height: 8),
                  const Text('Корисникот ќе ја смени лозинката при првата најава.'),
                ]),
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
                  await widget.api.createUser(
                    username: username.text.trim(),
                    displayName: name.text.trim(),
                    role: selectedRole,
                    password: password.text,
                  );
                  if (d.mounted) Navigator.pop(d, true);
                } on ApiException catch (e) {
                  if (d.mounted) {
                    ScaffoldMessenger.of(d)
                        .showSnackBar(SnackBar(content: Text(e.message)));
                  }
                }
              },
              child: const Text('Креирај сметка'),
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
            child: TextFormField(
              controller: value,
              obscureText: true,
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
    final title = TextEditingController();
    final body = TextEditingController();
    final form = GlobalKey<FormState>();
    final sent = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Барање до директорот'),
        content: Form(
          key: form,
          child: SingleChildScrollView(
            child: SizedBox(
              width: 440,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextFormField(
                  controller: title,
                  decoration: const InputDecoration(
                      labelText: 'Наслов', border: OutlineInputBorder()),
                  validator: (v) =>
                      v == null || v.trim().length < 3 ? 'Внеси наслов.' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: body,
                  minLines: 4,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'Образложение',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => v == null || v.trim().length < 10
                      ? 'Внеси образложение.'
                      : null,
                ),
              ]),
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
                await widget.api.submitRequest(
                    title: title.text.trim(), body: body.text.trim());
                if (d.mounted) Navigator.pop(d, true);
              } on ApiException catch (e) {
                if (d.mounted) {
                  ScaffoldMessenger.of(d)
                      .showSnackBar(SnackBar(content: Text(e.message)));
                }
              }
            },
            child: const Text('Испрати'),
          ),
        ],
      ),
    );
    title.dispose();
    body.dispose();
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
        title: const Text('ZDNP · e-ПОДНЕСОЦИ'),
        actions: [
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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1050),
          child: RefreshIndicator(
            onRefresh: load,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const TestBanner(),
                const SizedBox(height: 14),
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
                else if (admin)
                  userDirectory()
                else if (requests.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(role == 'director'
                          ? 'Нема барања што чекаат одлука.'
                          : receiver
                              ? 'Нема препратени барања.'
                              : 'Сè уште немаш испратено барања.'),
                    ),
                  )
                else
                  ...requests.map((raw) =>
                      requestCard(Map<String, dynamic>.from(raw as Map))),
              ],
            ),
          ),
        ),
      ),
    );
  }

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

  Widget requestCard(Map<String, dynamic> item) {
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
          Text('${item['requestNumber'] ?? ''} · ${item['createdByName'] ?? ''} (${item['createdByRole'] ?? ''}) · ${item['createdAt'] ?? ''}',
              style: Theme.of(context).textTheme.bodySmall),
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
          if (role == 'director' && pending)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                  onPressed: () => review(item),
                  child: const Text('Разгледај барање')),
            ),
          if (source && approved)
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

class TestBanner extends StatelessWidget {
  const TestBanner({super.key});
  @override
  Widget build(BuildContext context) => const Card(
        color: Color(0xFFFFF3D8),
        child: Padding(
          padding: EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, color: Color(0xFF8B5A00)),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'ТЕСТ СИСТЕМ — не внесувај вистински лични или службени податоци.',
                  style: TextStyle(color: Color(0xFF664300)),
                ),
              ),
            ],
          ),
        ),
      );
}
