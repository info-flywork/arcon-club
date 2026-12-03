import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../ai_tools/uts_screens.dart';
import '../auth/session_controller.dart';
import '../ui/home_screen.dart' show LucideModuleIcon;
import '../ui/mono.dart';
import '../ui/motion.dart';
import '../ui/skeleton.dart';
import '../i18n/i18n.dart';

int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
String _s(Object? v) => v == null ? '' : '$v';
List<int> _ids(Object? v) => ((v as List?) ?? const []).map(_i).where((e) => e > 0).toList();

const _api = 'api/v1/admin';

String _ago(String? iso) {
  final t = DateTime.tryParse(iso ?? '')?.toLocal();
  if (t == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return tx('şimdi');
  if (d.inMinutes < 60) return tx('{0} dk önce', [d.inMinutes]);
  if (d.inHours < 24) return tx('{0} sa önce', [d.inHours]);
  return '${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
}

void _toast(BuildContext context, String m) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

Future<bool> _confirm(BuildContext context, String title, String text, {String ok = 'Sil'}) async =>
    await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tx('Vazgeç'))),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.of(ctx).pop(true), child: Text(tx(ok))),
        ],
      ),
    ) ??
    false;

/// Ortak sayfa: geri + başlık + aksiyon + gövde.
class _Page extends StatelessWidget {
  const _Page({required this.title, required this.body, this.fab, this.actions = const []});
  final String title;
  final Widget body;
  final Widget? fab;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.bg,
        floatingActionButton: fab,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                child: Row(
                  children: [
                    IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_rounded, color: c.ink)),
                    Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(19, weight: FontWeight.w800))),
                    ...actions,
                  ],
                ),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _fab(ArconMono c, String label, VoidCallback onTap) => FloatingActionButton.extended(
      onPressed: onTap,
      backgroundColor: c.ink,
      foregroundColor: c.bg,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      icon: const Icon(Icons.add_rounded),
      label: Text(label, style: c.text(14, weight: FontWeight.w700, color: c.bg)),
    );

/// Alttan açılan form sayfası.
Future<T?> _sheet<T>(BuildContext context, String title, Widget Function(BuildContext, StateSetter) builder) {
  final c = ArconMono.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: c.bg,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom + MediaQuery.paddingOf(ctx).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: c.text(22, weight: FontWeight.w800, spacing: -0.5)),
              const SizedBox(height: 16),
              builder(ctx, set),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _field(ArconMono c, TextEditingController ctl, String hint, IconData icon, {bool obscure = false, TextInputType? type, int lines = 1}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: ctl,
        obscureText: obscure,
        keyboardType: type,
        minLines: lines,
        maxLines: obscure ? 1 : (lines > 1 ? lines + 6 : 1),
        autocorrect: false,
        keyboardAppearance: c.dark ? Brightness.dark : Brightness.light,
        style: c.text(15),
        cursorColor: c.ink,
        decoration: c.input(hint, lines > 1 ? null : icon),
      ),
    );

/* ============================== Kullanıcılar ============================== */

class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key, required this.session});
  final SessionController session;

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  List<Map<String, dynamic>>? _users;
  List<Map<String, dynamic>> _roles = const [];
  bool _canAdd = false;
  String? _error;
  final _q = TextEditingController();
  int? _roleFilter;

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final j = await widget.session.api.webCall(_api, query: {'view': 'users'});
      if (!mounted) return;
      setState(() {
        _users = [for (final u in ((j['users'] as List?) ?? const []).whereType<Map>()) u.cast<String, dynamic>()];
        _roles = [for (final r in ((j['roles'] as List?) ?? const []).whereType<Map>()) r.cast<String, dynamic>()];
        _canAdd = j['can_add'] == true;
        _error = null;
      });
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _error = e.code == 'tool_unavailable' ? tx('Yönetim servisi sunucuda henüz yok.') : e.message);
    }
  }

  Future<void> _edit([Map<String, dynamic>? u]) async {
    final c = ArconMono.of(context);
    final name = TextEditingController(text: _s(u?['username']));
    final email = TextEditingController(text: _s(u?['email']));
    final pass = TextEditingController();
    int? role = u == null ? null : _i(u['role_id']);
    var busy = false;
    String? err;
    final saved = await _sheet<bool>(context, u == null ? tx('Yeni kullanıcı') : tx('Kullanıcıyı düzenle'), (ctx, set) {
      Future<void> save() async {
        set(() {
          busy = true;
          err = null;
        });
        try {
          await widget.session.api.webCall(_api, jsonBody: {
            'action': 'user_save',
            'id': ?u?['id'],
            'username': name.text.trim(),
            'email': email.text.trim(),
            if (pass.text.isNotEmpty) 'password': pass.text,
            'role_id': ?role,
          });
          if (ctx.mounted) Navigator.of(ctx).pop(true);
        } on ArconApiException catch (e) {
          set(() {
            err = e.message;
            busy = false;
          });
        }
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(c, name, tx('Kullanıcı adı (Ad Soyad)'), Icons.person_outline_rounded),
          _field(c, email, tx('E-posta'), Icons.mail_outline_rounded, type: TextInputType.emailAddress),
          _field(c, pass, u == null ? tx('Şifre (en az 6 karakter)') : tx('Yeni şifre (boş bırak: değişmez)'), Icons.lock_outline_rounded, obscure: true),
          c.label(tx('Rol')),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final r in _roles)
                GestureDetector(
                  onTap: u?['is_me'] == true ? null : () => set(() => role = _i(r['id'])),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: role == _i(r['id']) ? c.ink : c.field,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: role == _i(r['id']) ? c.ink : c.line),
                    ),
                    child: Text(_s(r['name']), style: c.text(13, weight: FontWeight.w700, color: role == _i(r['id']) ? c.bg : c.ink)),
                  ),
                ),
            ],
          ),
          if (u == null && role == null) ...[const SizedBox(height: 6), Text(tx('Rol seçmezsen varsayılan yeni üye rolü verilir.'), style: c.text(12, color: c.muted))],
          if (err != null) ...[const SizedBox(height: 12), c.errorBox(err!)],
          const SizedBox(height: 16),
          c.primaryButton(tx('Kaydet'), busy: busy, onPressed: save),
          if (u != null && u['is_me'] != true) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      if (!await _confirm(ctx, tx('Kullanıcı silinsin mi?'), tx('{0} kalıcı olarak silinecek.', [u['username']]))) return;
                      try {
                        await widget.session.api.webCall(_api, jsonBody: {'action': 'user_delete', 'id': u['id']});
                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      } on ArconApiException catch (e) {
                        set(() => err = e.message);
                      }
                    },
              icon: Icon(Icons.delete_outline_rounded, color: c.danger),
              label: Text(tx('Kullanıcıyı sil'), style: c.text(14, weight: FontWeight.w700, color: c.danger)),
            ),
          ],
        ],
      );
    });
    name.dispose();
    email.dispose();
    pass.dispose();
    if (saved == true) {
      HapticFeedback.mediumImpact();
      if (mounted) _toast(context, tx('Kaydedildi'));
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final q = _q.text.trim().toLowerCase();
    final list = (_users ?? const <Map<String, dynamic>>[])
        .where((u) => (_roleFilter == null || _i(u['role_id']) == _roleFilter) && (q.isEmpty || '${u['username']} ${u['email']}'.toLowerCase().contains(q)))
        .toList();
    final pad = MediaQuery.paddingOf(context);
    return _Page(
      title: tx('Kullanıcılar'),
      actions: [
        TextButton.icon(
          onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AdminRolesScreen(session: widget.session)));
            _load();
          },
          icon: Icon(Icons.badge_outlined, size: 18, color: c.ink),
          label: Text(tx('Roller'), style: c.text(13.5, weight: FontWeight.w700)),
        ),
      ],
      fab: _canAdd ? _fab(c, tx('Yeni kullanıcı'), () => _edit()) : null,
      body: _users == null
          ? (_error != null ? Center(child: Text(_error!, style: c.text(14, color: c.muted))) : const SkeletonList(count: 10, leadingSize: 40))
          : RefreshIndicator(
              color: c.ink,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                padding: EdgeInsets.fromLTRB(20, 4, 20, 96 + pad.bottom),
                children: [
                  TextField(
                    controller: _q,
                    keyboardAppearance: c.dark ? Brightness.dark : Brightness.light,
                    style: c.text(15),
                    cursorColor: c.ink,
                    decoration: c.input(tx('Ad ya da e-posta ara'), Icons.search_rounded),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 34,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final (id, label) in [(null, tx('Tümü {0}', [_users!.length])), for (final r in _roles) (_i(r['id']), '${r['name']} ${r['user_count']}')])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: GestureDetector(
                              onTap: () => setState(() => _roleFilter = id),
                              child: AnimatedContainer(
                                duration: Motion.of(context, Motion.fast),
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _roleFilter == id ? c.ink : c.bg,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(color: _roleFilter == id ? c.ink : c.line),
                                ),
                                child: Text(label, style: c.text(12, weight: FontWeight.w700, color: _roleFilter == id ? c.bg : c.ink)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(tx('{0} kullanıcı', [list.length]), style: c.text(12, weight: FontWeight.w700, color: c.muted)),
                  const SizedBox(height: 6),
                  for (final u in list)
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _edit(u),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: c.ink,
                              child: Text(
                                _s(u['username']).trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).take(2).map((x) => x[0]).join().toUpperCase(),
                                style: c.text(13, weight: FontWeight.w800, color: c.bg),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(u['is_me'] == true ? tx('{0} (sen)', [u['username']]) : _s(u['username']), maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(14.5, weight: FontWeight.w700)),
                                  Text(_s(u['email']), maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(12, color: c.muted)),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line)),
                              child: Text(_s(u['role_name']).isEmpty ? '—' : _s(u['role_name']), style: c.text(11, weight: FontWeight.w700, color: c.muted)),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

/* ============================== Roller ============================== */

class AdminRolesScreen extends StatefulWidget {
  const AdminRolesScreen({super.key, required this.session});
  final SessionController session;

  @override
  State<AdminRolesScreen> createState() => _AdminRolesScreenState();
}

class _AdminRolesScreenState extends State<AdminRolesScreen> {
  List<Map<String, dynamic>>? _roles;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final j = await widget.session.api.webCall(_api, query: {'view': 'roles'});
      if (mounted) setState(() => _roles = [for (final r in ((j['roles'] as List?) ?? const []).whereType<Map>()) r.cast<String, dynamic>()]);
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _edit([Map<String, dynamic>? r]) async {
    final c = ArconMono.of(context);
    final name = TextEditingController(text: _s(r?['name']));
    var busy = false;
    String? err;
    final saved = await _sheet<bool>(context, r == null ? tx('Yeni rol') : tx('Rolü düzenle'), (ctx, set) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(c, name, tx('Rol adı (ör. Pazarlama)'), Icons.badge_outlined),
          if (err != null) ...[const SizedBox(height: 4), c.errorBox(err!)],
          const SizedBox(height: 12),
          c.primaryButton(tx('Kaydet'), busy: busy, onPressed: () async {
            set(() => busy = true);
            try {
              await widget.session.api.webCall(_api, jsonBody: {'action': 'role_save', 'id': ?r?['id'], 'name': name.text.trim()});
              if (ctx.mounted) Navigator.of(ctx).pop(true);
            } on ArconApiException catch (e) {
              set(() {
                err = e.message;
                busy = false;
              });
            }
          }),
        ],
      );
    });
    name.dispose();
    if (saved == true) _load();
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    if (!await _confirm(context, tx('Rol silinsin mi?'), tx('“{0}” rolü silinecek.', [r['name']]))) return;
    try {
      await widget.session.api.webCall(_api, jsonBody: {'action': 'role_delete', 'id': r['id']});
      _load();
    } on ArconApiException catch (e) {
      if (mounted) _toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    return _Page(
      title: tx('Roller'),
      fab: _fab(c, tx('Yeni rol'), () => _edit()),
      body: _roles == null
          ? (_error != null ? Center(child: Text(_error!, style: c.text(14, color: c.muted))) : const SkeletonList(count: 8, leadingSize: 36))
          : RefreshIndicator(
              color: c.ink,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                padding: EdgeInsets.fromLTRB(20, 4, 20, 96 + pad.bottom),
                children: [
                  for (final r in _roles!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: c.field,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.line)),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: _i(r['id']) == 1 ? null : () => _edit(r),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(_s(r['name']), style: c.text(15, weight: FontWeight.w700)),
                                      Text(tx('{0} kullanıcı · ID {1}', [r['user_count'], r['id']]), style: c.text(12, color: c.muted)),
                                    ],
                                  ),
                                ),
                                if (_i(r['id']) == 1)
                                  Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.lock_outline_rounded, size: 18, color: c.faint))
                                else
                                  IconButton(onPressed: () => _delete(r), icon: Icon(Icons.delete_outline_rounded, color: c.muted)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

/* ============================== Modüller ============================== */

class AdminModulesScreen extends StatefulWidget {
  const AdminModulesScreen({super.key, required this.session});
  final SessionController session;

  @override
  State<AdminModulesScreen> createState() => _AdminModulesScreenState();
}

class _AdminModulesScreenState extends State<AdminModulesScreen> {
  List<Map<String, dynamic>>? _mods;
  Map<int, String> _roleNames = const {};
  String? _error;
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final j = await widget.session.api.webCall(_api, query: {'view': 'modules'});
      if (!mounted) return;
      setState(() {
        _mods = [for (final m in ((j['modules'] as List?) ?? const []).whereType<Map>()) m.cast<String, dynamic>()];
        _roleNames = {for (final r in ((j['roles'] as List?) ?? const []).whereType<Map>()) _i(r['id']): _s(r['name'])};
      });
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _open([int? id]) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _ModuleEditor(session: widget.session, id: id)));
    if (changed == true) {
      _load();
      widget.session.refreshModules(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    final q = _q.text.trim().toLowerCase();
    final list = (_mods ?? const <Map<String, dynamic>>[]).where((m) => q.isEmpty || _s(m['name']).toLowerCase().contains(q)).toList();
    return _Page(
      title: tx('Modül yönetimi'),
      fab: _fab(c, tx('Yeni modül'), () => _open()),
      body: _mods == null
          ? (_error != null ? Center(child: Text(_error!, style: c.text(14, color: c.muted))) : const SkeletonList(count: 8, leadingSize: 40))
          : RefreshIndicator(
              color: c.ink,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                padding: EdgeInsets.fromLTRB(20, 4, 20, 96 + pad.bottom),
                children: [
                  TextField(
                    controller: _q,
                    keyboardAppearance: c.dark ? Brightness.dark : Brightness.light,
                    style: c.text(15),
                    cursorColor: c.ink,
                    decoration: c.input(tx('Modül ara'), Icons.search_rounded),
                  ),
                  const SizedBox(height: 12),
                  for (final m in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: c.field,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.line)),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _open(_i(m['id'])),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: Text(_s(m['name']), style: c.text(15, weight: FontWeight.w800))),
                                    Text('${m['blocks']} blok', style: c.text(11.5, color: c.muted)),
                                  ],
                                ),
                                if (_s(m['description']).isNotEmpty)
                                  Text(_s(m['description']), maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text(12.5, color: c.muted, height: 1.4)),
                                const SizedBox(height: 6),
                                Text(
                                  _ids(m['roles']).isEmpty && _ids(m['users']).isEmpty
                                      ? tx('Herkes görür')
                                      : [
                                          if (_ids(m['roles']).isNotEmpty) _ids(m['roles']).map((id) => _roleNames[id] ?? '#$id').join(', '),
                                          if (_ids(m['users']).isNotEmpty) tx('{0} kişi', [_ids(m['users']).length]),
                                        ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: c.text(11.5, weight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

/// Erişim seçici: roller (çip) + kişiler (aranabilir liste). Boş = herkes.
class _AccessPicker extends StatelessWidget {
  const _AccessPicker({required this.roles, required this.users, required this.selRoles, required this.selUsers, required this.onChanged});
  final List<Map<String, dynamic>> roles;
  final List<Map<String, dynamic>> users;
  final Set<int> selRoles;
  final Set<int> selUsers;
  final VoidCallback onChanged;

  Future<void> _pickUsers(BuildContext context) async {
    final c = ArconMono.of(context);
    final q = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.bg,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final s = q.text.trim().toLowerCase();
          final list = users.where((u) => s.isEmpty || _s(u['username']).toLowerCase().contains(s)).toList();
          return SizedBox(
            height: MediaQuery.sizeOf(ctx).height * 0.75,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: q,
                    onChanged: (_) => set(() {}),
                    style: c.text(15),
                    cursorColor: c.ink,
                    decoration: c.input(tx('Kişi ara'), Icons.search_rounded),
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final u in list)
                        CheckboxListTile(
                          value: selUsers.contains(_i(u['id'])),
                          activeColor: c.ink,
                          title: Text(_s(u['username']), style: c.text(14.5)),
                          onChanged: (v) {
                            set(() => v == true ? selUsers.add(_i(u['id'])) : selUsers.remove(_i(u['id'])));
                            onChanged();
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    q.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(selRoles.isEmpty && selUsers.isEmpty ? tx('Herkes görür') : tx('Yalnızca seçilen roller ve kişiler görür'), style: c.text(12, color: c.muted)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final r in roles)
              GestureDetector(
                onTap: () {
                  final id = _i(r['id']);
                  selRoles.contains(id) ? selRoles.remove(id) : selRoles.add(id);
                  onChanged();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: selRoles.contains(_i(r['id'])) ? c.ink : c.bg,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: selRoles.contains(_i(r['id'])) ? c.ink : c.line),
                  ),
                  child: Text(_s(r['name']), style: c.text(12, weight: FontWeight.w700, color: selRoles.contains(_i(r['id'])) ? c.bg : c.ink)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _pickUsers(context),
          style: OutlinedButton.styleFrom(
            foregroundColor: c.ink,
            side: BorderSide(color: c.line),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
          label: Text(selUsers.isEmpty ? tx('Kişi ekle') : tx('{0} kişi seçili', [selUsers.length]), style: c.text(13, weight: FontWeight.w700)),
        ),
      ],
    );
  }
}

class _Block {
  _Block({this.id, String title = '', String content = '', Set<int>? roles, Set<int>? users})
      : title = TextEditingController(text: title),
        content = TextEditingController(text: content),
        roles = roles ?? {},
        users = users ?? {};
  final int? id;
  final TextEditingController title;
  final TextEditingController content;
  final Set<int> roles;
  final Set<int> users;
  bool deleted = false;
  bool open = false;
}

class _ModuleEditor extends StatefulWidget {
  const _ModuleEditor({required this.session, this.id});
  final SessionController session;
  final int? id;

  @override
  State<_ModuleEditor> createState() => _ModuleEditorState();
}

class _ModuleEditorState extends State<_ModuleEditor> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  final Set<int> _roles = {};
  final Set<int> _users = {};
  final List<_Block> _blocks = [];
  List<Map<String, dynamic>> _allRoles = const [];
  List<Map<String, dynamic>> _allUsers = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    for (final b in _blocks) {
      b.title.dispose();
      b.content.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final j = await widget.session.api.webCall(_api, query: widget.id == null ? {'view': 'modules'} : {'view': 'module', 'id': '${widget.id}'});
      if (!mounted) return;
      setState(() {
        _allRoles = [for (final r in ((j['roles'] as List?) ?? const []).whereType<Map>()) r.cast<String, dynamic>()];
        _allUsers = [for (final u in ((j['users'] as List?) ?? const []).whereType<Map>()) u.cast<String, dynamic>()];
        final m = (j['module'] as Map?)?.cast<String, dynamic>();
        if (m != null) {
          _name.text = _s(m['name']);
          _desc.text = _s(m['description']);
          _roles.addAll(_ids(m['roles']));
          _users.addAll(_ids(m['users']));
          for (final b in ((j['blocks'] as List?) ?? const []).whereType<Map>()) {
            _blocks.add(_Block(id: _i(b['id']), title: _s(b['title']), content: _s(b['content']), roles: _ids(b['roles']).toSet(), users: _ids(b['users']).toSet()));
          }
        }
        _loading = false;
      });
    } on ArconApiException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.session.api.webCall(_api, jsonBody: {
        'action': 'module_save',
        'id': ?widget.id,
        'name': _name.text.trim(),
        'description': _desc.text.trim(),
        'roles': _roles.toList(),
        'users': _users.toList(),
        'blocks': [
          for (final b in _blocks)
            {'id': ?b.id, 'title': b.title.text, 'content': b.content.text, 'roles': b.roles.toList(), 'users': b.users.toList(), if (b.deleted) 'delete': true},
        ],
      });
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop(true);
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    if (!await _confirm(context, tx('Modül silinsin mi?'), tx('“{0}” ve tüm içerik blokları kalıcı olarak silinecek.', [_name.text]))) return;
    try {
      await widget.session.api.webCall(_api, jsonBody: {'action': 'module_delete', 'id': widget.id});
      if (mounted) Navigator.of(context).pop(true);
    } on ArconApiException catch (e) {
      if (mounted) _toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    return _Page(
      title: widget.id == null ? tx('Yeni modül') : tx('Modülü düzenle'),
      actions: [if (widget.id != null) IconButton(onPressed: _delete, icon: Icon(Icons.delete_outline_rounded, color: c.danger))],
      body: _loading
          ? const SkeletonArticle()
          : ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + pad.bottom),
              children: [
                c.label(tx('Modül adı')),
                const SizedBox(height: 6),
                _field(c, _name, tx('Ör. HR - AI'), Icons.widgets_outlined),
                c.label(tx('Açıklama')),
                const SizedBox(height: 6),
                _field(c, _desc, tx('Modül kartında görünen kısa açıklama'), Icons.notes_rounded, lines: 2),
                const SizedBox(height: 4),
                c.label(tx('Kimler görür')),
                const SizedBox(height: 6),
                _AccessPicker(roles: _allRoles, users: _allUsers, selRoles: _roles, selUsers: _users, onChanged: () => setState(() {})),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(child: c.label(tx('İçerik blokları (HTML)'))),
                    TextButton.icon(
                      onPressed: () => setState(() => _blocks.add(_Block()..open = true)),
                      icon: Icon(Icons.add_rounded, color: c.ink, size: 18),
                      label: Text(tx('Blok ekle'), style: c.text(13, weight: FontWeight.w700)),
                    ),
                  ],
                ),
                for (final b in _blocks.where((b) => !b.deleted))
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListTile(
                          title: Text(b.title.text.isEmpty ? tx('Başlıksız blok') : b.title.text, style: c.text(14, weight: FontWeight.w700)),
                          subtitle: Text('${b.content.text.length} karakter', style: c.text(11.5, color: c.muted)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(onPressed: () => setState(() => b.deleted = true), icon: Icon(Icons.delete_outline_rounded, color: c.muted, size: 20)),
                              Icon(b.open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: c.muted),
                            ],
                          ),
                          onTap: () => setState(() => b.open = !b.open),
                        ),
                        if (b.open)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: b.title,
                                  onChanged: (_) => setState(() {}),
                                  style: c.text(14.5),
                                  cursorColor: c.ink,
                                  decoration: c.input(tx('Blok başlığı (sekme adı)'), null).copyWith(fillColor: c.bg),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: b.content,
                                  minLines: 6,
                                  maxLines: 16,
                                  autocorrect: false,
                                  onChanged: (_) => setState(() {}),
                                  style: const TextStyle(fontFamily: 'Menlo', fontSize: 12.5, height: 1.4),
                                  cursorColor: c.ink,
                                  decoration: c.input('<iframe src="./hr-ai/"></iframe>', null).copyWith(fillColor: c.bg),
                                ),
                                const SizedBox(height: 10),
                                _AccessPicker(roles: _allRoles, users: _allUsers, selRoles: b.roles, selUsers: b.users, onChanged: () => setState(() {})),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                if (_error != null) ...[const SizedBox(height: 14), c.errorBox(_error!)],
                const SizedBox(height: 20),
                c.primaryButton(tx('Kaydet'), busy: _saving, onPressed: _save),
              ],
            ),
    );
  }
}

/* ============================== Loglar ============================== */

class AdminLogsScreen extends StatefulWidget {
  const AdminLogsScreen({super.key, required this.session});
  final SessionController session;

  @override
  State<AdminLogsScreen> createState() => _AdminLogsScreenState();
}

/// Webdeki Loglar sayfasıyla aynı liste ve filtreler (api/v1/admin?view=logs_all):
/// modül (çoklu, Sistem isteğe bağlı), marka (çoklu), sıralama ve kullanıcı araması. Filtreler alttan açılan sayfada seçilir.
class _AdminLogsScreenState extends State<AdminLogsScreen> {
  final List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _modules = const [];
  List<String> _brands = const [];
  List<Map<String, dynamic>> _sorts = const [];
  Set<String> _source = {};
  Set<String> _marka = {};
  String _sort = 'date_desc';
  int _page = 1;
  int _pages = 1;
  int _total = 0;
  bool _loading = true;
  bool _more = false;
  String? _error;
  final _q = TextEditingController();
  final _scroll = ScrollController();
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
        _loadMore();
      }
    });
    _reload();
  }

  @override
  void dispose() {
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Map<String, String> _query({int page = 1, bool fresh = false}) => {
    'view': 'logs_all',
    'sort': _sort,
    if (_q.text.trim().isNotEmpty) 'q': _q.text.trim(),
    if (_source.isNotEmpty) 'source': _source.join(','),
    if (_marka.isNotEmpty) 'marka': _marka.join(','),
    if (page > 1) 'sayfa': '$page',
    if (fresh) 'yenile': '1',
  };

  List<Map<String, dynamic>> _maps(Object? v) => [
    for (final x in ((v as List?) ?? const []).whereType<Map>())
      x.cast<String, dynamic>(),
  ];

  void _take(Map<String, dynamic> j) {
    final f = (j['filters'] as Map?)?.cast<String, dynamic>() ?? const {};
    _modules = _maps(f['modules']);
    _brands = ((f['brands'] as List?) ?? const []).map((e) => '$e').toList();
    _sorts = _maps(f['sorts']);
    final sel = (j['selected'] as Map?)?.cast<String, dynamic>() ?? const {};
    // Sunucu "hepsi seçili"yi boş filtreye çevirir; ekranda da öyle görünsün
    _source = ((sel['source'] as List?) ?? const []).map((e) => '$e').toSet();
    _marka = ((sel['marka'] as List?) ?? const []).map((e) => '$e').toSet();
    _sort = _s(sel['sort']).isEmpty ? _sort : _s(sel['sort']);
    _page = _i(j['page']) == 0 ? 1 : _i(j['page']);
    _pages = _i(j['pages']) == 0 ? 1 : _i(j['pages']);
    _total = _i(j['total']);
  }

  Future<void> _reload({bool fresh = false}) async {
    final seq = ++_seq;
    setState(() {
      _loading = _items.isEmpty;
      _error = null;
    });
    try {
      final j = await widget.session.api.webCall(
        _api,
        query: _query(fresh: fresh),
      );
      if (!mounted || seq != _seq) return;
      setState(() {
        _items
          ..clear()
          ..addAll(_maps(j['items']));
        _take(j);
        _loading = false;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } on ArconApiException catch (e) {
      if (mounted && seq == _seq) {
        setState(() {
          _loading = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_more || _loading || _page >= _pages) return;
    final seq = _seq;
    setState(() => _more = true);
    try {
      final j = await widget.session.api.webCall(
        _api,
        query: _query(page: _page + 1),
      );
      if (!mounted || seq != _seq) return;
      setState(() {
        _items.addAll(_maps(j['items']));
        _page = _i(j['page']);
        _pages = _i(j['pages']);
      });
    } on ArconApiException catch (_) {
    } finally {
      if (mounted) setState(() => _more = false);
    }
  }

  int get _filterCount =>
      _source.length + _marka.length + (_sort == 'date_desc' ? 0 : 1);

  String _label(List<Map<String, dynamic>> list, String key) => _s(
    list.firstWhere(
      (m) => _s(m['key']) == key,
      orElse: () => {'label': key},
    )['label'],
  );

  Future<void> _openFilters() async {
    HapticFeedback.selectionClick();
    final r = await showModalBottomSheet<_LogFilters>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _LogFilterSheet(
        session: widget.session,
        modules: _modules,
        brands: _brands,
        sorts: _sorts,
        initial: _LogFilters(_source, _marka, _sort),
      ),
    );
    if (r == null || !mounted) return;
    setState(() {
      _source = r.source;
      _marka = r.marka;
      _sort = r.sort;
    });
    _reload();
  }

  void _clearFilters() {
    setState(() {
      _source = {};
      _marka = {};
      _sort = 'date_desc';
    });
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    Widget chip(String text, {VoidCallback? onTap}) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap ?? _openFilters,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.field,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: c.line),
          ),
          child: Text(text, style: c.text(12, weight: FontWeight.w700)),
        ),
      ),
    );
    final chips = <Widget>[
      if (_sort != 'date_desc') chip(_label(_sorts, _sort)),
      if (_source.length == 1)
        chip(_label(_modules, _source.first))
      else if (_source.length > 1)
        chip(tx('{0} modül', [_source.length])),
      if (_marka.length == 1)
        chip(_marka.first)
      else if (_marka.length > 1)
        chip(tx('{0} marka', [_marka.length])),
      if (_filterCount > 0) chip(tx('Temizle'), onTap: _clearFilters),
    ];
    return _Page(
      title: tx('Loglar'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _q,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _reload(),
                    keyboardAppearance: c.dark
                        ? Brightness.dark
                        : Brightness.light,
                    style: c.text(15),
                    cursorColor: c.ink,
                    decoration: c.input(
                      tx('Kullanıcı adına göre ara'),
                      Icons.search_rounded,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: tx('Filtreler'),
                  child: GestureDetector(
                    onTap: _modules.isEmpty && _loading ? null : _openFilters,
                    child: Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: _filterCount > 0 ? c.ink : c.field,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _filterCount > 0 ? c.ink : c.line,
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 22,
                            color: _filterCount > 0 ? c.bg : c.ink,
                          ),
                          if (_filterCount > 0)
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: c.bg,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '$_filterCount',
                                  style: c.text(10, weight: FontWeight.w800),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (chips.isNotEmpty)
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                children: chips,
              ),
            ),
          if (!_loading && _error == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  tx('{0} kayıt', [_total]),
                  style: c.text(12, weight: FontWeight.w600, color: c.faint),
                ),
              ),
            ),
          const SizedBox(height: 4),
          Expanded(
            child: _loading
                ? const SkeletonList(count: 10, leading: false)
                : _error != null
                ? Center(
                    child: Text(_error!, style: c.text(14, color: c.muted)),
                  )
                : RefreshIndicator(
                    color: c.ink,
                    onRefresh: () => _reload(fresh: true),
                    child: ListView.builder(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: ClampingScrollPhysics(),
                      ),
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + pad.bottom),
                      itemCount: _items.length + 1,
                      itemBuilder: (_, i) {
                        if (i == _items.length) {
                          return Padding(
                            padding: const EdgeInsets.all(16),
                            child: Center(
                              child: _more
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator.adaptive(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(
                                      _items.isEmpty
                                          ? tx('Kayıt yok')
                                          : (_page >= _pages
                                                ? tx('Hepsi bu kadar')
                                                : ''),
                                      style: c.text(12.5, color: c.muted),
                                    ),
                            ),
                          );
                        }
                        // Tarih sırasında gün başlıkları (Bugün / Dün / tarih)
                        String? header;
                        if (_sort.startsWith('date')) {
                          final d = DateTime.tryParse(_s(_items[i]['at']))?.toLocal();
                          final prev = i == 0 ? null : DateTime.tryParse(_s(_items[i - 1]['at']))?.toLocal();
                          if (d != null && (prev == null || prev.year != d.year || prev.month != d.month || prev.day != d.day)) {
                            header = _day(d);
                          }
                        }
                        return _logRow(c, _items[i], dayHeader: header);
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// Sunucu ikon göndermezse (eski sunucu, Sistem kaydı) yedek ikon.
  static IconData _sourceIcon(String src) => switch (src) {
    'uts' => Icons.qr_code_2_rounded,
    'decl' => Icons.description_outlined,
    'img' => Icons.image_outlined,
    'video' => Icons.movie_outlined,
    'studio' => Icons.slideshow_outlined,
    'packing' => Icons.inventory_2_outlined,
    'delivery' => Icons.local_shipping_outlined,
    'healthlingua' => Icons.health_and_safety_outlined,
    'analytica' => Icons.insights_rounded,
    'hr-ai' || 'cv-analyze' => Icons.badge_outlined,
    'draftly' => Icons.mail_outline_rounded,
    'adaptly' => Icons.merge_type_rounded,
    'lawpath' => Icons.gavel_rounded,
    'customersuccess' => Icons.support_agent_rounded,
    'prandbrand' => Icons.campaign_outlined,
    'trendmarket' => Icons.trending_up_rounded,
    'sys' => Icons.settings_outlined,
    _ => Icons.auto_awesome_outlined,
  };

  static String _dur(int secs) {
    if (secs < 60) return tx('{0} sn', [secs]);
    if (secs < 3600) return tx('{0} dk', [(secs / 60).round()]);
    final h = secs ~/ 3600, m = (secs % 3600) ~/ 60;
    return m == 0 ? tx('{0} sa', [h]) : tx('{0} sa {1} dk', [h, m]);
  }

  /// Gün başlığı: Bugün / Dün / 3 Ara 2026
  String _day(DateTime d) {
    final now = DateTime.now();
    final diff = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    if (diff == 0) return tx('Bugün');
    if (diff == 1) return tx('Dün');
    return MaterialLocalizations.of(context).formatMediumDate(d);
  }

  Future<void> _openUrl(String url) async {
    final u = Uri.tryParse(url);
    if (u == null || !u.hasScheme) return;
    await launchUrl(u, mode: LaunchMode.externalApplication);
  }

  Widget _logRow(ArconMono c, Map<String, dynamic> x, {String? dayHeader}) {
    final secs = x['duration_secs'] == null ? null : _i(x['duration_secs']);
    final at = DateTime.tryParse(_s(x['at']))?.toLocal();
    final detail = _s(x['detail_path']);
    List<String> strs(Object? v) => ((v as List?) ?? const []).map((e) => '$e').where((e) => e.isNotEmpty).toList();
    final images = strs(x['images']);
    final videos = strs(x['videos']);
    final inFiles = _maps(x['input_files']);
    final outFiles = _maps(x['output_files']);
    final sub = [_s(x['module']), _s(x['kind'])].where((e) => e.isNotEmpty).join(' · ');
    final tags = <(IconData, String)>[
      if (_s(x['model']).isNotEmpty) (Icons.auto_awesome_outlined, _s(x['model'])),
      if (_i(x['messages']) > 0) (Icons.chat_bubble_outline_rounded, tx('{0} mesaj', [_i(x['messages'])])),
      if (_i(x['barcodes']) > 0) (Icons.qr_code_rounded, tx('{0} barkod', [_i(x['barcodes'])])),
      if (secs != null && secs > 0) (Icons.timer_outlined, _dur(secs)),
      for (final e in strs(x['extra'])) (Icons.attach_file_rounded, e),
    ];

    Widget bubble(String label, String text, List<Map<String, dynamic>> files, {bool out = false}) => Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(out ? Icons.subdirectory_arrow_right_rounded : Icons.north_east_rounded, size: 13, color: c.faint),
              const SizedBox(width: 4),
              Text(label.toUpperCase(), style: c.text(10, weight: FontWeight.w800, spacing: 1, color: c.faint)),
            ],
          ),
          if (text.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(text, maxLines: out ? 4 : 3, overflow: TextOverflow.ellipsis, style: c.text(13, height: 1.4)),
          ],
          if (files.isNotEmpty) ...[
            const SizedBox(height: 7),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in files)
                  GestureDetector(
                    onTap: () => _openUrl(_s(f['url'])),
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 260),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(9), border: Border.all(color: c.line)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.insert_drive_file_outlined, size: 15, color: c.muted),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(_s(f['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(12, weight: FontWeight.w600)),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );

    Widget thumb(Widget child, String url) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: () => _openUrl(url),
        child: ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(width: 64, height: 64, child: child)),
      ),
    );

    final card = Material(
      color: c.field,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        // Detay uygulamada açılır (web'e gitmez)
        onTap: detail.isEmpty
            ? null
            : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LogDetailScreen(session: widget.session, path: detail))),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _ModuleBadge(svg: _s(x['icon_svg']), source: _s(x['source']), size: 40),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _s(x['user']).isEmpty ? tx('Sistem') : _s(x['user']),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: c.text(14.5, weight: FontWeight.w700),
                        ),
                        if (sub.isNotEmpty)
                          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(12, weight: FontWeight.w600, color: c.muted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (at != null)
                        Text(
                          MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(at), alwaysUse24HourFormat: true),
                          style: c.text(12, weight: FontWeight.w700, color: c.muted),
                        ),
                      Text(_ago(_s(x['at'])), style: c.text(10.5, color: c.faint)),
                    ],
                  ),
                  if (detail.isNotEmpty) Icon(Icons.chevron_right_rounded, size: 20, color: c.faint),
                ],
              ),
              if (_s(x['title']).isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(_s(x['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text(14, weight: FontWeight.w700, height: 1.3)),
              ],
              if (_s(x['input']).isNotEmpty || inFiles.isNotEmpty) bubble(tx('İstek'), _s(x['input']), inFiles),
              if (_s(x['output']).isNotEmpty || outFiles.isNotEmpty) bubble(tx('Sonuç'), _s(x['output']), outFiles, out: true),
              if (images.isNotEmpty || videos.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 64,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final u in images.take(6))
                        thumb(
                          Image.network(
                            u,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => ColoredBox(color: c.line, child: Icon(Icons.broken_image_outlined, color: c.faint)),
                          ),
                          u,
                        ),
                      for (final u in videos.take(4))
                        thumb(ColoredBox(color: c.ink, child: Icon(Icons.play_arrow_rounded, color: c.bg, size: 30)), u),
                    ],
                  ),
                ),
              ],
              if (tags.isNotEmpty || _s(x['ip']).isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final (icon, text) in tags)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 14, color: c.muted),
                          const SizedBox(width: 4),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 220),
                            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(11.5, weight: FontWeight.w600, color: c.muted)),
                          ),
                        ],
                      ),
                    if (_s(x['ip']).isNotEmpty) Text(_s(x['ip']), style: c.text(11, color: c.faint)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (dayHeader != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 0, 8),
            child: Text(dayHeader.toUpperCase(), style: c.text(11.5, weight: FontWeight.w800, spacing: 1.2, color: c.muted)),
          ),
        Padding(padding: const EdgeInsets.only(bottom: 10), child: card),
      ],
    );
  }
}

/// Kaydın modül ikonu: Modüller sayfasıyla aynı (sunucudaki Lucide SVG); yoksa yedek ikon aynı kutuda.
class _ModuleBadge extends StatelessWidget {
  const _ModuleBadge({required this.svg, required this.source, this.size = 40});
  final String svg;
  final String source;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (svg.isNotEmpty) return LucideModuleIcon(svg: svg, size: size);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFFF4F4F5) : const Color(0xFF111111),
        borderRadius: BorderRadius.circular(size * 12 / 46),
      ),
      child: Icon(_AdminLogsScreenState._sourceIcon(source), size: size * 22 / 46, color: dark ? const Color(0xFF111111) : Colors.white),
    );
  }
}

/// Filtre satırındaki marka logosu (ÜTS marka ikonları); eşleşme yoksa baş harf kutusu.
class _BrandBadge extends StatelessWidget {
  const _BrandBadge({required this.session, required this.name, this.size = 26});
  final SessionController session;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final brand = UtsBrand.byName(name);
    if (brand != null) return UtsBrandLogo(session: session, brand: brand, size: size);
    final c = ArconMono.of(context);
    final t = name.trim();
    final letters = t.isEmpty ? '?' : (t.length >= 2 ? t.substring(0, 2) : t).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.ink,
        borderRadius: BorderRadius.circular(size * 0.24),
      ),
      child: Text(letters, style: c.text(size * 0.32, weight: FontWeight.w800, color: c.bg)),
    );
  }
}

class _LogFilters {
  const _LogFilters(this.source, this.marka, this.sort);
  final Set<String> source;
  final Set<String> marka;
  final String sort;
}

/// Log filtreleri — alttan açılan sayfa: sıralama (tek), modüller ve markalar (çoklu). "Uygula" ile döner.
class _LogFilterSheet extends StatefulWidget {
  const _LogFilterSheet({
    required this.session,
    required this.modules,
    required this.brands,
    required this.sorts,
    required this.initial,
  });
  final SessionController session;
  final List<Map<String, dynamic>> modules;
  final List<String> brands;
  final List<Map<String, dynamic>> sorts;
  final _LogFilters initial;

  @override
  State<_LogFilterSheet> createState() => _LogFilterSheetState();
}

class _LogFilterSheetState extends State<_LogFilterSheet> {
  late final Set<String> _source = {...widget.initial.source};
  late final Set<String> _marka = {...widget.initial.marka};
  late String _sort = widget.initial.sort;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final h = MediaQuery.sizeOf(context).height;
    final bottom = MediaQuery.paddingOf(context).bottom;
    Widget section(String t) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(
        t.toUpperCase(),
        style: c.text(
          11.5,
          weight: FontWeight.w800,
          spacing: 1.2,
          color: c.muted,
        ),
      ),
    );
    Widget row(
      String label,
      bool on,
      VoidCallback tap, {
      bool radio = false,
      Widget? lead,
      String? note,
    }) => InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        tap();
      },
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Row(
          children: [
            if (lead != null)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: lead,
              ),
            Expanded(
              child: Text(
                label,
                style: c.text(
                  14.5,
                  weight: on ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(note, style: c.text(11.5, color: c.faint)),
              ),
            Icon(
              radio
                  ? (on
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded)
                  : (on
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded),
              size: 22,
              color: on ? c.ink : c.faint,
            ),
          ],
        ),
      ),
    );
    final mods = widget.modules.where((m) => m['optional'] != true).toList();
    final opt = widget.modules.where((m) => m['optional'] == true).toList();
    final anyModule = _source.any((k) => mods.any((m) => _s(m['key']) == k));
    return Container(
      constraints: BoxConstraints(maxHeight: h * 0.86),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: c.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tx('Filtreler'),
                    style: c.text(22, weight: FontWeight.w800, spacing: -0.5),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _source.clear();
                    _marka.clear();
                    _sort = 'date_desc';
                  }),
                  child: Text(
                    tx('Sıfırla'),
                    style: c.text(14, weight: FontWeight.w700, color: c.muted),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              children: [
                section(tx('Sıralama')),
                for (final so in widget.sorts)
                  row(
                    _s(so['label']),
                    _sort == _s(so['key']),
                    () => setState(() => _sort = _s(so['key'])),
                    radio: true,
                  ),
                section(tx('Modüller')),
                row(
                  tx('Tüm modüller'),
                  !anyModule,
                  () => setState(
                    () => _source.removeWhere(
                      (k) => mods.any((m) => _s(m['key']) == k),
                    ),
                  ),
                ),
                for (final m in mods)
                  row(
                    _s(m['label']),
                    _source.contains(_s(m['key'])),
                    lead: _ModuleBadge(svg: _s(m['icon_svg']), source: _s(m['key']), size: 26),
                    () {
                      setState(() {
                        final k = _s(m['key']);
                        _source.contains(k)
                            ? _source.remove(k)
                            : _source.add(k);
                      });
                    },
                  ),
                for (final m in opt)
                  row(
                    _s(m['label']),
                    _source.contains(_s(m['key'])),
                    lead: _ModuleBadge(svg: _s(m['icon_svg']), source: _s(m['key']), size: 26),
                    note: tx('isteğe bağlı'),
                    () {
                      setState(() {
                        final k = _s(m['key']);
                        _source.contains(k)
                            ? _source.remove(k)
                            : _source.add(k);
                      });
                    },
                  ),
                section(tx('Markalar')),
                row(
                  tx('Tüm markalar'),
                  _marka.isEmpty,
                  () => setState(_marka.clear),
                ),
                for (final b in widget.brands)
                  row(
                    b,
                    _marka.contains(b),
                    lead: _BrandBadge(session: widget.session, name: b, size: 26),
                    () => setState(
                      () =>
                          _marka.contains(b) ? _marka.remove(b) : _marka.add(b),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 12 + bottom),
            child: FilledButton(
              onPressed: () =>
                  Navigator.pop(context, _LogFilters(_source, _marka, _sort)),
              style: FilledButton.styleFrom(
                backgroundColor: c.ink,
                foregroundColor: c.bg,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: c.text(15.5, weight: FontWeight.w700),
              ),
              child: Text(tx('Uygula')),
            ),
          ),
        ],
      ),
    );
  }
}

/* ============================== Log detayı ============================== */

/// Log kaydının detayı — webdeki detay sayfalarının uygulamadaki karşılığı (api/v1/admin?view=logs_detail).
/// Üst bilgi, istatistikler, AI özeti, sohbet mesajları (Markdown), dosya / görsel / video ve kayıt alanları.
class LogDetailScreen extends StatefulWidget {
  const LogDetailScreen({super.key, required this.session, required this.path});
  final SessionController session;

  /// Listedeki detail_path (log_detail.php?mod=…, arcon_chat_detail.php?… …)
  final String path;

  @override
  State<LogDetailScreen> createState() => _LogDetailScreenState();
}

class _LogDetailScreenState extends State<LogDetailScreen> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _ackBusy = false;
  bool _autoAckDone = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> get _ack =>
      (_d?['ack'] as Map?)?.cast<String, dynamic>() ?? const {};

  Future<void> _load() async {
    try {
      final j = await widget.session.api.webCall(_api, query: {'view': 'logs_detail', 'path': widget.path});
      if (!mounted) return;
      setState(() {
        _d = (j['detail'] as Map?)?.cast<String, dynamic>() ?? const {};
        _error = null;
      });
      // Detayı açınca okundu işaretle (webdeki onay kutusuyla aynı tablo)
      final a = _ack;
      if (!_autoAckDone &&
          a['checked'] != true &&
          _s(a['source']).isNotEmpty &&
          _s(a['key']).isNotEmpty) {
        _autoAckDone = true;
        await _setAck(true, silent: true);
      }
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _setAck(bool checked, {bool silent = false}) async {
    final a = _ack;
    final src = _s(a['source']);
    final key = _s(a['key']);
    if (src.isEmpty || key.isEmpty || _ackBusy) return;
    setState(() => _ackBusy = true);
    try {
      final r = await widget.session.api.webCall(
        _api,
        jsonBody: {'action': 'logs_ack', 'source': src, 'key': key, 'checked': checked},
      );
      if (!mounted) return;
      HapticFeedback.selectionClick();
      setState(() {
        _d = {
          ...?_d,
          'ack': {
            ...a,
            'checked': r['checked'] == true,
            'username': _s(r['username']),
            'at': r['at'],
          },
        };
      });
      if (!silent) {
        _toast(
          context,
          checked
              ? tx('Okundu · {0}', [_s(r['username']).isEmpty ? (widget.session.user?.username ?? '') : _s(r['username'])])
              : tx('Okundu işareti kaldırıldı'),
        );
      }
    } on ArconApiException catch (e) {
      if (mounted && !silent) _toast(context, e.message);
    } finally {
      if (mounted) setState(() => _ackBusy = false);
    }
  }

  List<Map<String, dynamic>> _maps(Object? v) => [for (final x in ((v as List?) ?? const []).whereType<Map>()) x.cast<String, dynamic>()];
  List<String> _strs(Object? v) => ((v as List?) ?? const []).map((e) => '$e').where((e) => e.isNotEmpty).toList();

  Future<void> _openUrl(String url) async {
    final u = Uri.tryParse(url);
    if (u == null || !u.hasScheme) return;
    await launchUrl(u, mode: LaunchMode.externalApplication);
  }

  void _viewImage(String url) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (ctx) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            actions: [IconButton(onPressed: () => _openUrl(url), icon: const Icon(Icons.open_in_new_rounded))],
          ),
          body: InteractiveViewer(maxScale: 5, child: Center(child: Image.network(url, fit: BoxFit.contain))),
        ),
      ),
    );
  }

  String _when(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    final l = MaterialLocalizations.of(context);
    return '${l.formatMediumDate(d)} ${l.formatTimeOfDay(TimeOfDay.fromDateTime(d), alwaysUse24HourFormat: true)}';
  }

  Widget _media(ArconMono c, Map<String, dynamic> x, {bool onInk = false}) {
    final files = _maps(x['files']);
    final images = _strs(x['images']);
    final videos = _strs(x['videos']);
    if (files.isEmpty && images.isEmpty && videos.isEmpty) return const SizedBox.shrink();
    final fg = onInk ? c.bg : c.ink;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final u in images)
            GestureDetector(
              onTap: () => _viewImage(u),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  u,
                  width: 150,
                  height: 150,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(width: 150, height: 150, color: c.line, child: Icon(Icons.broken_image_outlined, color: c.faint)),
                ),
              ),
            ),
          for (final u in videos)
            GestureDetector(
              onTap: () => _openUrl(u),
              child: Container(
                width: 150,
                height: 100,
                decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(12)),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 36)],
                ),
              ),
            ),
          for (final f in files)
            GestureDetector(
              onTap: _s(f['url']).isEmpty ? null : () => _openUrl(_s(f['url'])),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 280),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: onInk ? Colors.white.withValues(alpha: 0.14) : c.bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: onInk ? Colors.white24 : c.line),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.insert_drive_file_outlined, size: 16, color: fg),
                    const SizedBox(width: 6),
                    Flexible(child: Text(_s(f['name']), maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text(12.5, weight: FontWeight.w600, color: fg))),
                    if (_s(f['url']).isNotEmpty) ...[const SizedBox(width: 6), Icon(Icons.download_rounded, size: 15, color: fg)],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  MarkdownStyleSheet _md(ArconMono c, {Color? color}) => MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
    p: c.text(14, height: 1.5, color: color),
    h1: c.text(18, weight: FontWeight.w800, color: color),
    h2: c.text(16.5, weight: FontWeight.w800, color: color),
    h3: c.text(15, weight: FontWeight.w700, color: color),
    listBullet: c.text(14, color: color),
    strong: c.text(14, weight: FontWeight.w700, color: color),
    code: TextStyle(fontFamily: 'Menlo', fontSize: 12.5, color: c.ink, backgroundColor: c.bg),
    codeblockDecoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(10)),
    blockquoteDecoration: BoxDecoration(color: c.bg, border: Border(left: BorderSide(color: c.ink, width: 3))),
    tableBorder: TableBorder.all(color: c.line),
    tableColumnWidth: const IntrinsicColumnWidth(),
    tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    tableHead: c.text(12.5, weight: FontWeight.w700),
    tableBody: c.text(12.5),
  );

  Widget _message(ArconMono c, Map<String, dynamic> m) {
    final user = _s(m['role']) == 'user';
    final error = m['error'] == true;
    final text = _s(m['text']);
    final when = _when(_s(m['at']));
    final note = _s(m['note']);
    final hasMedia = _maps(m['files']).isNotEmpty || _strs(m['images']).isNotEmpty || _strs(m['videos']).isNotEmpty;
    if (text.isEmpty && !hasMedia && note.isEmpty) return const SizedBox.shrink();
    final bg = user ? c.ink : (error ? const Color(0x1FE5484D) : c.field);
    final fg = user ? c.bg : c.ink;
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * (user ? 0.82 : 0.94)),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(13, 10, 13, 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(user ? 16 : 4),
              bottomRight: Radius.circular(user ? 4 : 16),
            ),
            border: user ? null : Border.all(color: error ? const Color(0x66E5484D) : c.line),
          ),
          child: Column(
            crossAxisAlignment: user ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Text((user ? tx('Kullanıcı') : tx('Asistan')).toUpperCase(), style: c.text(9.5, weight: FontWeight.w800, spacing: 1, color: user ? c.bg.withValues(alpha: 0.7) : c.faint)),
              if (text.isNotEmpty) ...[
                const SizedBox(height: 4),
                if (user || error)
                  SelectableText(text, style: c.text(14, height: 1.45, color: error ? const Color(0xFFE5484D) : fg))
                else
                  MarkdownBody(
                    data: text,
                    selectable: true,
                    onTapLink: (_, href, _) => href == null ? null : _openUrl(href),
                    styleSheet: _md(c),
                  ),
              ],
              _media(c, m, onInk: user),
              if (note.isNotEmpty || when.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text([note, when].where((e) => e.isNotEmpty).join(' · '), style: c.text(10.5, weight: FontWeight.w600, color: user ? c.bg.withValues(alpha: 0.65) : c.faint)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    final d = _d;
    Widget body;
    if (d == null && _error == null) {
      body = const SkeletonList(count: 6, leading: false);
    } else if (d == null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 34, color: c.faint),
              const SizedBox(height: 10),
              Text(_error!, textAlign: TextAlign.center, style: c.text(14, color: c.muted)),
              const SizedBox(height: 14),
              TextButton(onPressed: () {
                setState(() => _error = null);
                _load();
              }, child: Text(tx('Tekrar dene'), style: c.text(14, weight: FontWeight.w700))),
            ],
          ),
        ),
      );
    } else {
      final stats = [
        ..._maps(d['stats']),
        if (_s(d['ip']).isNotEmpty) {'label': 'IP', 'value': _s(d['ip'])},
      ];
      final messages = _maps(d['messages']);
      final blocks = _maps(d['blocks']);
      final sub = [_s(d['module']), _s(d['kind'])].where((e) => e.isNotEmpty).join(' · ');
      Widget section(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 22, 0, 10),
        child: Text(t.toUpperCase(), style: c.text(11.5, weight: FontWeight.w800, spacing: 1.2, color: c.muted)),
      );
      body = RefreshIndicator(
        color: c.ink,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
          padding: EdgeInsets.fromLTRB(16, 4, 16, 28 + pad.bottom),
          children: [
            Row(
              children: [
                _ModuleBadge(svg: _s(d['icon_svg']), source: _s(d['source']), size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(12.5, weight: FontWeight.w700, color: c.muted)),
                      Text(_s(d['user']).isEmpty ? tx('Sistem') : _s(d['user']), maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(15.5, weight: FontWeight.w800)),
                      if (_when(_s(d['at'])).isNotEmpty) Text(_when(_s(d['at'])), style: c.text(12, color: c.faint)),
                    ],
                  ),
                ),
              ],
            ),
            if (_s(d['title']).isNotEmpty) ...[
              const SizedBox(height: 14),
              SelectableText(_s(d['title']), style: c.text(21, weight: FontWeight.w800, height: 1.25, spacing: -0.4)),
            ],
            if (_s(_ack['source']).isNotEmpty && _s(_ack['key']).isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                decoration: BoxDecoration(
                  color: c.field,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.line),
                ),
                child: Row(
                  children: [
                    Icon(
                      _ack['checked'] == true ? Icons.mark_email_read_outlined : Icons.mark_email_unread_outlined,
                      size: 20,
                      color: _ack['checked'] == true ? c.ink : c.muted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _ack['checked'] == true ? tx('Okundu') : tx('Okunmadı'),
                            style: c.text(14, weight: FontWeight.w800),
                          ),
                          if (_ack['checked'] == true && _s(_ack['username']).isNotEmpty)
                            Text(
                              [
                                tx('Okuyan: {0}', [_s(_ack['username'])]),
                                if (_when(_s(_ack['at'])).isNotEmpty) _when(_s(_ack['at'])),
                              ].join(' · '),
                              style: c.text(12, color: c.muted),
                            )
                          else
                            Text(tx('Detayı açınca okundu işaretlenir'), style: c.text(12, color: c.muted)),
                        ],
                      ),
                    ),
                    if (_ackBusy)
                      const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    else
                      Switch.adaptive(
                        value: _ack['checked'] == true,
                        activeTrackColor: c.ink,
                        onChanged: (v) => _setAck(v),
                      ),
                  ],
                ),
              ),
            ],
            if (stats.isNotEmpty) ...[
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (_, box) {
                  final w = (box.maxWidth - 8) / 2;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in stats)
                        Container(
                          width: w,
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                          decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tx(_s(s['label'])).toUpperCase(), style: c.text(9.5, weight: FontWeight.w800, spacing: 1, color: c.faint)),
                              const SizedBox(height: 3),
                              Text(tx(_s(s['value'])), maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text(14, weight: FontWeight.w700)),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
            if (_s(d['summary']).isNotEmpty) ...[
              section(tx('AI özeti')),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
                child: MarkdownBody(data: _s(d['summary']), selectable: true, styleSheet: _md(c)),
              ),
            ],
            if (blocks.isNotEmpty) ...[
              section(tx('Kayıt')),
              for (final b in blocks)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
                  decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tx(_s(b['label'])).toUpperCase(), style: c.text(9.5, weight: FontWeight.w800, spacing: 1, color: c.faint)),
                      if (_s(b['text']).isNotEmpty) ...[
                        const SizedBox(height: 4),
                        SelectableText(
                          _s(b['text']),
                          style: b['mono'] == true ? TextStyle(fontFamily: 'Menlo', fontSize: 12.5, height: 1.5, color: c.ink) : c.text(14, height: 1.45),
                        ),
                      ],
                      _media(c, b),
                    ],
                  ),
                ),
            ],
            if (messages.isNotEmpty) ...[
              section(tx('Konuşma')),
              for (final m in messages) _message(c, m),
            ],
          ],
        ),
      );
    }
    return _Page(title: tx('Log detayı'), body: body);
  }
}
