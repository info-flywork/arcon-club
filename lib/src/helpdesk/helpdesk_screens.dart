import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../auth/session_controller.dart';
import '../config.dart';
import '../ui/club/club_common.dart';
import '../ui/mono.dart';
import '../ui/motion.dart';
import '../ui/native_fallback.dart';
import '../ui/skeleton.dart';
import '../i18n/i18n.dart';

/// Seçilen ek: ad, yerel yol ve boyut.
typedef _Pick = ({String name, String path, int size});

Future<_Pick?> _pickFile() async {
  final files = await FilePicker.pickFiles();
  if (files.isEmpty) return null;
  final f = files.first;
  final path = f.path;
  if (path == null) return null;
  return (name: f.name, path: path, size: f.lengthSync() ?? await f.length() ?? 0);
}

String _s(Object? v) => v == null ? '' : '$v';

int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// "2026-11-30" → "30.11.2026"
String _day(String v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(v);
  return m == null ? v : '${m[3]}.${m[2]}.${m[1]}';
}

String _ago(String? iso) {
  final t = DateTime.tryParse(iso ?? '')?.toLocal();
  if (t == null) return '';
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return tx('şimdi');
  if (d.inMinutes < 60) return tx('{0} dk önce', [d.inMinutes]);
  if (d.inHours < 24) return tx('{0} sa önce', [d.inHours]);
  if (d.inDays < 7) return tx('{0} gün önce', [d.inDays]);
  return '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')}.${t.year}';
}

String _size(int b) => b >= 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(1)} MB' : '${(b / 1024).ceil()} KB';

IconData _statusIcon(String s) => switch (s) {
      'closed' => Icons.check_circle_outline_rounded,
      'in_progress' => Icons.autorenew_rounded,
      'waiting' || 'pending' => Icons.hourglass_empty_rounded,
      _ => Icons.radio_button_unchecked_rounded,
    };

Widget _tag(ArconMono c, String label, {bool strong = false, IconData? icon}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: strong ? c.ink : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: strong ? c.ink : c.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: strong ? c.bg : c.muted), const SizedBox(width: 3)],
          Text(label, style: c.text(10.5, weight: FontWeight.w700, color: strong ? c.bg : c.muted)),
        ],
      ),
    );

/* ============================== Liste ============================== */

/// Helpdesk — webdeki helpdesk.php: aktif / yanıtlanan / kapalı talepler ve yeni talep.
class HelpdeskHomeScreen extends StatefulWidget {
  const HelpdeskHomeScreen({super.key, required this.session, required this.config, this.openTicketId});

  final SessionController session;
  final ArconAppConfig config;

  /// Bildirimden / web yolundan gelindiyse doğrudan açılacak talep.
  final int? openTicketId;

  @override
  State<HelpdeskHomeScreen> createState() => _HelpdeskHomeScreenState();
}

class _HelpdeskHomeScreenState extends State<HelpdeskHomeScreen> {
  static List<(String, String)> get _tabs => [('active', tx('Aktif')), ('answered', tx('Yanıtlanan')), ('closed', tx('Kapalı'))];
  String _tab = 'active';
  final Map<String, List<Map<String, dynamic>>> _lists = {};
  final _search = TextEditingController();
  Timer? _debounce;
  String _q = '';

  Map<String, String> _params(String tab) => {'tab': tab, if (_q.isNotEmpty) 'q': _q};

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Web listedeki arama gibi: konu, #numara, açan, atanan.
  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      _q = v.trim();
      _lists.clear();
      setState(() {});
      _load(_tab);
    });
  }

  Map<String, dynamic> _counts = const {};
  bool _isAdmin = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
    if (widget.openTicketId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openTicket(widget.openTicketId!));
    }
  }

  Future<void> _start() async {
    final cached = await widget.session.api.cachedHelpdeskJson('list', params: _params(_tab));
    if (cached != null && mounted) _apply(_tab, cached);
    await _load(_tab);
  }

  void _apply(String tab, Map<String, dynamic> j) {
    setState(() {
      _lists[tab] = [for (final t in ((j['tickets'] as List?) ?? const []).whereType<Map>()) t.cast<String, dynamic>()];
      _counts = ((j['counts'] as Map?) ?? const {}).cast<String, dynamic>();
      _isAdmin = j['is_admin'] == true;
      _error = null;
    });
  }

  Future<void> _load(String tab, {bool force = false}) async {
    try {
      final j = await widget.session.api.helpdeskJson('list', params: _params(tab), force: force);
      if (mounted) _apply(tab, j);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (!mounted) return;
      if (_lists.isEmpty && serverLacksApi(e)) {
        openWebFallback(context, session: widget.session, config: widget.config, title: tx('Helpdesk'), path: 'helpdesk', replace: true);
        return;
      }
      setState(() => _error = e.message);
    }
  }

  Future<void> _switch(String tab) async {
    if (tab == _tab) return;
    setState(() => _tab = tab);
    if (!_lists.containsKey(tab)) {
      final cached = await widget.session.api.cachedHelpdeskJson('list', params: _params(tab));
      if (cached != null && mounted) _apply(tab, cached);
    }
    await _load(tab);
  }

  Future<void> _openTicket(int id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => HelpdeskTicketScreen(session: widget.session, config: widget.config, id: id),
    ));
    _lists.removeWhere((k, _) => k != _tab);
    _load(_tab);
  }

  Future<void> _new() async {
    final id = await Navigator.of(context).push<int>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _NewTicketScreen(session: widget.session),
    ));
    if (id == null || !mounted) return;
    _lists.clear();
    setState(() => _tab = 'active');
    _load('active');
    _openTicket(id);
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final list = _lists[_tab];
    final pad = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.bg,
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _new,
          backgroundColor: c.ink,
          foregroundColor: c.bg,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          icon: const Icon(Icons.add_rounded),
          label: Text(tx('Yeni talep'), style: c.text(14, weight: FontWeight.w700, color: c.bg)),
        ),
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
                child: Row(
                  children: [
                    IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_rounded, color: c.ink)),
                    Text(tx('Helpdesk'), style: c.text(19, weight: FontWeight.w800, spacing: -0.2)),
                  ],
                ),
              ),
              Container(
                margin: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(13), border: Border.all(color: c.line)),
                child: Row(
                  children: [
                    for (final (key, label) in _tabs)
                      Expanded(
                        child: GestureDetector(
                          onTap: () => _switch(key),
                          child: AnimatedContainer(
                            duration: Motion.of(context, Motion.fast),
                            height: 38,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: _tab == key ? c.ink : Colors.transparent, borderRadius: BorderRadius.circular(10)),
                            child: Text(
                              _counts[key] != null ? '$label ${_i(_counts[key])}' : label,
                              style: c.text(13, weight: FontWeight.w700, color: _tab == key ? c.bg : c.ink),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: TextField(
                  controller: _search,
                  onChanged: _onSearch,
                  textInputAction: TextInputAction.search,
                  style: c.text(14.5),
                  cursorColor: c.ink,
                  keyboardAppearance: c.dark ? Brightness.dark : Brightness.light,
                  decoration: c.input(
                    _isAdmin ? tx('Konu, #numara, açan ya da atanan ara') : tx('Konu ya da #numara ara'),
                    Icons.search_rounded,
                    suffix: _search.text.isEmpty
                        ? null
                        : IconButton(
                            icon: Icon(Icons.close_rounded, size: 18, color: c.muted),
                            onPressed: () {
                              _search.clear();
                              _onSearch('');
                            },
                          ),
                  ),
                ),
              ),
              if (_tab == 'active' && _q.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
                  child: Text(tx('Kapalı talepler bu listede gösterilmez.'), style: c.text(12, color: c.faint)),
                ),
              Expanded(
                child: SkeletonSwitcher(
                  loading: list == null && _error == null,
                  skeleton: const SkeletonList(count: 7, leadingSize: 40),
                  child: list == null
                      ? Center(child: Text(_error ?? '', style: c.text(14, color: c.muted)))
                      : RefreshIndicator(
                          color: c.ink,
                          onRefresh: () => _load(_tab, force: true),
                          child: list.isEmpty
                              ? ListView(
                                  physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                                  children: [
                                    const SizedBox(height: 90),
                                    Icon(Icons.support_agent_outlined, size: 44, color: c.faint),
                                    const SizedBox(height: 12),
                                    Center(
                                      child: Text(
                                        _q.isNotEmpty
                                            ? tx('“{0}” için talep bulunamadı', [_q])
                                            : switch (_tab) {
                                                'answered' => tx('Henüz cevaplanmış talep bulunmuyor'),
                                                'closed' => tx('Kapalı talep yok'),
                                                _ => tx('Henüz talep yok'),
                                              },
                                        style: c.text(15, weight: FontWeight.w700),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Center(child: Text(tx('Bir sorun mu var? "Yeni talep" ile bize yaz.'), style: c.text(13, color: c.muted))),
                                  ],
                                )
                              : ListView.separated(
                                  physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                                  padding: EdgeInsets.fromLTRB(20, 6, 20, 96 + pad.bottom),
                                  itemCount: list.length,
                                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                                  itemBuilder: (_, i) => _row(c, list[i]),
                                ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(ArconMono c, Map<String, dynamic> t) {
    final status = _s(t['status']);
    final closed = status == 'closed';
    final meta = [
      if (_s(t['category']).isNotEmpty) _s(t['category']),
      if (_s(t['project']).isNotEmpty) _s(t['project']),
      if (_isAdmin && _s(t['owner']).isNotEmpty) _s(t['owner']),
    ].join(' · ');
    return PressScale(
      child: Material(
        color: c.field,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openTicket(_i(t['id'])),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: closed ? Colors.transparent : c.ink,
                    borderRadius: BorderRadius.circular(12),
                    border: closed ? Border.all(color: c.line) : null,
                  ),
                  child: Icon(_statusIcon(status), size: 20, color: closed ? c.muted : c.bg),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('#${t['id']}', style: c.text(11.5, weight: FontWeight.w700, color: c.muted)),
                          const Spacer(),
                          Text(_ago(_s(t['updated_at'])), style: c.text(11.5, color: c.faint)),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(_s(t['subject']), maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text(15, weight: FontWeight.w700, height: 1.3)),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(12, color: c.muted)),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          _tag(c, _s(t['status_label']), strong: !closed),
                          _tag(c, _s(t['priority_label']), icon: t['priority'] == 'high' || t['priority'] == 'urgent' ? Icons.priority_high_rounded : null),
                          if (_i(t['messages']) > 1) _tag(c, tx('{0} yanıt', [_i(t['messages']) - 1]), icon: Icons.chat_bubble_outline_rounded),
                          if (_s(t['due_date']).isNotEmpty) _tag(c, _day(_s(t['due_date'])), icon: Icons.event_outlined),
                          // Web yönetici listesi: Atanan sütunu / "Atanmamış"
                          if (_isAdmin) t['unassigned'] == true ? _tag(c, tx('Atanmamış'), icon: Icons.person_off_outlined) : _tag(c, _s(t['assignee']), icon: Icons.person_outline_rounded),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/* ============================== Yeni talep ============================== */

class _NewTicketScreen extends StatefulWidget {
  const _NewTicketScreen({required this.session});

  final SessionController session;

  @override
  State<_NewTicketScreen> createState() => _NewTicketScreenState();
}

class _NewTicketScreenState extends State<_NewTicketScreen> {
  Map<String, dynamic>? _meta;
  final _desc = TextEditingController();
  String? _category;
  String _priority = 'medium';
  String? _projectName;
  int? _assignTo;
  _Pick? _file;
  bool _sending = false;
  String? _error;

  /// ARCON ürünleri → club ikon anahtarı ([clubFeatureIcon]).
  static const _productProjects = {
    'ARCONNECT': 'arconnect',
    'ARCON AI': 'arcon_ai',
    'ARCON PEOPLE': 'people',
    'ARCON TO-DO': 'todo',
    'ARCON MAG': 'mag',
    'ARCON ACADEMY': 'akademi',
    'ARCON IDEA': 'idea',
    'ARCON FEEDBACK': 'feedback',
    'ARCON SCORE': 'skor',
    'ARCON SEARCH': 'search',
  };

  @override
  void initState() {
    super.initState();
    _loadMeta();
  }

  @override
  void dispose() {
    _desc.dispose();
    super.dispose();
  }

  Future<void> _loadMeta() async {
    try {
      final j = await widget.session.api.helpdeskJson('meta', force: true);
      if (mounted) setState(() => _meta = j);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted && _meta == null) setState(() => _meta = const {});
    }
  }

  /// API projeleri + ARCON ürünleri + kullanıcının AI modülleri (ikonlarıyla).
  List<_HdProject> get _projects {
    final modules = <String, ArconModule>{};
    for (final m in widget.session.modules) {
      if (m.group != 'main' && m.group != 'ai_modules') continue;
      if (const {'dashboard', 'helpdesk', 'profile', 'ai_hub'}.contains(m.key)) continue;
      final name = m.title.trim();
      if (name.isNotEmpty) modules.putIfAbsent(name.toLowerCase(), () => m);
    }
    final products = {for (final e in _productProjects.entries) e.key.toLowerCase(): e.value};
    _HdProject make(int? id, String name) {
      final k = name.toLowerCase();
      final product = products[k];
      return _HdProject(id: id, name: name, glyph: product != null ? clubFeatureIcon(product) : null, module: product == null ? modules[k] : null);
    }

    final byName = <String, _HdProject>{};
    for (final p in ((_meta?['projects'] as List?) ?? const []).whereType<Map>()) {
      final name = _s(p['name']).trim();
      if (name.isEmpty) continue;
      byName[name.toLowerCase()] = make(_i(p['id']), name);
    }
    for (final name in _productProjects.keys) {
      byName.putIfAbsent(name.toLowerCase(), () => make(null, name));
    }
    for (final m in modules.values) {
      final name = m.title.trim();
      byName.putIfAbsent(name.toLowerCase(), () => make(null, name));
    }
    return byName.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<void> _pick() async {
    final f = await _pickFile();
    if (f == null || !mounted) return;
    if (f.size > 10 * 1024 * 1024) {
      setState(() => _error = tx('Dosya en fazla 10 MB olabilir.'));
      return;
    }
    setState(() {
      _file = f;
      _error = null;
    });
  }

  Future<void> _pickProject() async {
    final picked = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (ctx) => _ProjectPickerSheet(projects: _projects, selected: _projectName),
    );
    if (!mounted || picked == null) return;
    HapticFeedback.selectionClick();
    setState(() => _projectName = picked.isEmpty ? null : picked);
  }

  Future<void> _send() async {
    final desc = _desc.text.trim();
    if (desc.isEmpty) {
      setState(() => _error = tx('Açıklama boş olamaz.'));
      return;
    }
    final cat = _category ?? ((_meta?['categories'] as List?)?.isNotEmpty == true ? '${(_meta!['categories'] as List).first}' : tx('Destek'));
    final firstLine = desc.split('\n').first.trim();
    var subject = firstLine.isEmpty ? cat : firstLine;
    if (subject.length > 200) subject = subject.substring(0, 200);
    final project = _projects.where((p) => p.name == _projectName).firstOrNull;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final r = await widget.session.api.helpdeskSend({
        'action': 'create',
        'subject': subject,
        'description': desc,
        // Ekranda seçili görünen kategori gerçekten gitsin (dokunulmadıysa ilki)
        'category': cat,
        if (_assignTo != null) 'assigned_to': '$_assignTo',
        'priority': _priority,
        if (project?.id != null && project!.id! > 0) 'project_id': '${project.id}',
        if (_projectName != null && _projectName!.isNotEmpty) 'project_name': _projectName!,
      }, filePath: _file?.path);
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop(_i(r['id']));
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final m = _meta;
    final cats = ((m?['categories'] as List?) ?? const []).map((e) => '$e').toList();
    final prios = ((m?['priorities'] as List?) ?? const []).whereType<Map>().toList();
    final projects = _projects;
    final assignable = ((m?['assignable'] as List?) ?? const []).whereType<Map>().toList();
    final pad = MediaQuery.paddingOf(context);
    Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 8), child: c.label(t));
    Widget choice(String text, bool sel, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.fast),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: sel ? c.ink : c.field,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: sel ? c.ink : c.line),
            ),
            child: Text(text, style: c.text(13, weight: FontWeight.w600, color: sel ? c.bg : c.ink)),
          ),
        );
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
              child: Row(
                children: [
                  IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.close_rounded, color: c.ink)),
                  Text(tx('Yeni talep'), style: c.text(19, weight: FontWeight.w800)),
                ],
              ),
            ),
            Expanded(
              child: m == null
                  ? const SkeletonList(count: 5, leading: false)
                  : ListView(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + pad.bottom),
                      children: [
                        Text(tx('Sorunu kısaca anlat; destek ekibi en kısa sürede dönüş yapar.'), style: c.text(14, color: c.muted, height: 1.45)),
                        if (cats.isNotEmpty) ...[
                          label(tx('Kategori')),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final cat in cats) choice(cat, (_category ?? cats.first) == cat, () => setState(() => _category = cat)),
                            ],
                          ),
                        ],
                        if (prios.isNotEmpty) ...[
                          label(tx('Öncelik')),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final p in prios) choice(_s(p['label']), _priority == _s(p['key']), () => setState(() => _priority = _s(p['key']))),
                            ],
                          ),
                        ],
                        if (projects.isNotEmpty) ...[
                          label(tx('Proje (isteğe bağlı)')),
                          Material(
                            color: c.field,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(color: c.line),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: _pickProject,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                                child: Row(
                                  children: [
                                    if (projects.where((p) => p.name == _projectName).firstOrNull case final sel?)
                                      _ProjectIcon(project: sel, size: 28)
                                    else
                                      Icon(Icons.folder_outlined, size: 20, color: c.muted),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        _projectName ?? tx('Proje seç'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: c.text(15, color: _projectName == null ? c.muted : c.ink),
                                      ),
                                    ),
                                    if (_projectName != null)
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: tx('Temizle'),
                                        onPressed: () => setState(() => _projectName = null),
                                        icon: Icon(Icons.close_rounded, size: 18, color: c.faint),
                                      )
                                    else
                                      Icon(Icons.keyboard_arrow_down_rounded, color: c.faint),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (m['is_admin'] == true && assignable.isNotEmpty) ...[
                          label(tx('Atanacak kullanıcı')),
                          DropdownButtonFormField<int?>(
                            initialValue: _assignTo,
                            isExpanded: true,
                            dropdownColor: c.bg,
                            style: c.text(15),
                            decoration: c.input(tx('Kendim'), Icons.person_outline_rounded),
                            items: [
                              DropdownMenuItem<int?>(
                                value: null,
                                child: Text(tx('Kendim (boş bırakırsan)'), style: c.text(15, color: c.muted)),
                              ),
                              for (final u in assignable)
                                DropdownMenuItem<int?>(
                                  value: _i(u['id']),
                                  child: Text(_s(u['username']), overflow: TextOverflow.ellipsis),
                                ),
                            ],
                            onChanged: (v) => setState(() => _assignTo = v),
                          ),
                        ],
                        label(tx('Açıklama')),
                        TextField(
                          controller: _desc,
                          minLines: 5,
                          maxLines: 12,
                          maxLength: 5000,
                          textCapitalization: TextCapitalization.sentences,
                          keyboardAppearance: c.dark ? Brightness.dark : Brightness.light,
                          style: c.text(15, height: 1.45),
                          cursorColor: c.ink,
                          decoration: c.input(tx('Ne oldu, ne bekliyordun? Adımları yazarsan daha hızlı çözeriz.'), null),
                        ),
                        const SizedBox(height: 6),
                        _AttachRow(file: _file, onPick: _pick, onClear: () => setState(() => _file = null)),
                        if (_error != null) ...[const SizedBox(height: 12), c.errorBox(_error!)],
                        const SizedBox(height: 18),
                        c.primaryButton(tx('Talebi gönder'), busy: _sending, onPressed: _send),
                        const SizedBox(height: 20),
                        // Web "Yardım & İpuçları"
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: c.field,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: c.line),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.tips_and_updates_outlined, size: 18, color: c.ink),
                                  const SizedBox(width: 8),
                                  Text(tx('Etkili talep için ipuçları'), style: c.text(14, weight: FontWeight.w800)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              for (final (h, b) in [
                                (tx('Detaylı açıklama'), tx('Ne yaptığını ve ne olduğunu adım adım yaz.')),
                                (tx('İlgili proje'), tx('Hangi ürün/modülle ilgiliyse seç; yönlendirme hızlanır.')),
                                (tx('Ekran görüntüsü'), tx('Mümkünse ekran görüntüsü ya da video ekle.')),
                                (tx('Doğru öncelik'), tx('Aciliyeti doğru belirle; gereksiz yüksek öncelikten kaçın.')),
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: '$h: ',
                                          style: c.text(13, weight: FontWeight.w700),
                                        ),
                                        TextSpan(
                                          text: b,
                                          style: c.text(13, color: c.muted),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttachRow extends StatelessWidget {
  const _AttachRow({required this.file, required this.onPick, required this.onClear});

  final _Pick? file;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final f = file;
    return Material(
      color: c.field,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: c.line)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: f == null ? onPick : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Row(
            children: [
              Icon(f == null ? Icons.attach_file_rounded : Icons.insert_drive_file_outlined, size: 20, color: c.ink),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  f == null ? tx('Dosya ekle (en fazla 10 MB)') : '${f.name} · ${_size(f.size)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: c.text(13.5, weight: FontWeight.w600, color: f == null ? c.muted : c.ink),
                ),
              ),
              if (f != null) IconButton(onPressed: onClear, icon: Icon(Icons.close_rounded, size: 18, color: c.muted)) else const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }
}

/* ============================== Talep detayı ============================== */

class HelpdeskTicketScreen extends StatefulWidget {
  const HelpdeskTicketScreen({super.key, required this.session, required this.config, required this.id});

  final SessionController session;
  final ArconAppConfig config;
  final int id;

  @override
  State<HelpdeskTicketScreen> createState() => _HelpdeskTicketScreenState();
}

class _HelpdeskTicketScreenState extends State<HelpdeskTicketScreen> {
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _statuses = const [];
  String? _error;
  final _reply = TextEditingController();
  final _scroll = ScrollController();
  _Pick? _file;
  String? _status;
  bool _sending = false;
  int? _opening;

  /// @etiketlenenler (web helpdesk_mentions: metinde hâlâ @ad geçenlere mail gider)
  final Map<int, String> _mentions = {};

  Map<String, String> get _params => {'id': '${widget.id}'};

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _reply.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final cached = await widget.session.api.cachedHelpdeskJson('ticket', params: _params);
    if (cached != null && mounted) _apply(cached);
    await _load();
  }

  void _apply(Map<String, dynamic> j) {
    setState(() {
      _data = j;
      _error = null;
      _status ??= '${(j['ticket'] as Map?)?['status'] ?? 'open'}';
    });
    if (j['is_admin'] == true && _statuses.isEmpty) _loadStatuses();
  }

  Future<void> _loadStatuses() async {
    try {
      final m = await widget.session.api.helpdeskJson('meta');
      if (mounted) setState(() => _statuses = [for (final s in ((m['statuses'] as List?) ?? const []).whereType<Map>()) s.cast<String, dynamic>()]);
    } on ArconApiException catch (_) {}
  }

  Future<void> _load({bool force = false}) async {
    try {
      final j = await widget.session.api.helpdeskJson('ticket', params: _params, force: force);
      if (mounted) _apply(j);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (!mounted) return;
      if (_data == null && serverLacksApi(e)) {
        openWebFallback(context, session: widget.session, config: widget.config, title: tx('Talep #{0}', [widget.id]), path: 'helpdesk_view.php?id=${widget.id}', replace: true);
        return;
      }
      setState(() => _error = e.message);
    }
  }

  Future<void> _pick() async {
    final f = await _pickFile();
    if (f == null || !mounted) return;
    if (f.size > 10 * 1024 * 1024) {
      _toast(tx('Dosya en fazla 10 MB olabilir.'));
      return;
    }
    setState(() => _file = f);
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _send() async {
    final msg = _reply.text.trim();
    if (msg.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.session.api.helpdeskSend({
        'action': 'reply',
        'id': '${widget.id}',
        'message': msg,
        if (_data?['is_admin'] == true) 'status': ?_status,
        if (_mentions.isNotEmpty)
          'mention_ids': [
            for (final e in _mentions.entries)
              if (msg.contains('@${e.value}')) e.key,
          ].join(','),
      }, filePath: _file?.path);
      _reply.clear();
      _mentions.clear();
      setState(() => _file = null);
      FocusManager.instance.primaryFocus?.unfocus();
      await _load(force: true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent, duration: Motion.of(context, Motion.normal), curve: Curves.easeOutCubic);
        }
      });
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) _toast(e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Yönetici: çoklu atama (web helpdesk_view "Atamayı güncelle").
  Future<void> _assign() async {
    final d = _data;
    final t = (d?['ticket'] as Map?)?.cast<String, dynamic>();
    if (d == null || t == null) return;
    final users = ((d['assignable'] as List?) ?? const []).whereType<Map>().toList();
    final sel = <int>{...((t['assignee_ids'] as List?) ?? const []).map(_i)};
    final res = await showModalBottomSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final c = ArconMono.of(ctx);
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * 0.6,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(tx('Atananlar · {0}', [sel.length]), style: c.text(15, weight: FontWeight.w800)),
                        ),
                        FilledButton(onPressed: () => Navigator.pop(ctx, sel), child: Text(tx('Kaydet'))),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final u in users)
                          CheckboxListTile(
                            value: sel.contains(_i(u['id'])),
                            title: Text(_s(u['username']), style: c.text(14.5, weight: FontWeight.w600)),
                            onChanged: (v) => set(() => v == true ? sel.add(_i(u['id'])) : sel.remove(_i(u['id']))),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (res == null) return;
    try {
      await widget.session.api.helpdeskAction({'action': 'assign', 'id': widget.id, 'user_ids': res.toList()});
      _toast(res.isEmpty ? tx('Atama kaldırıldı') : tx('Talep ataması güncellendi'));
      await _load(force: true);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) _toast(e.message);
    }
  }

  /// Yönetici kendi mesajını düzenler / siler (web ticket_message_update / _delete).
  Future<void> _messageMenu(Map<String, dynamic> m) async {
    final a = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.edit_outlined), title: Text(tx('Düzenle')), onTap: () => Navigator.pop(ctx, 'edit')),
            ListTile(leading: const Icon(Icons.delete_outline_rounded), title: Text(tx('Sil')), onTap: () => Navigator.pop(ctx, 'delete')),
          ],
        ),
      ),
    );
    if (a == null || !mounted) return;
    Map<String, Object?>? body;
    if (a == 'edit') {
      final ctrl = TextEditingController(text: _s(m['body']));
      final v = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tx('Mesajı düzenle')),
          content: TextField(controller: ctrl, autofocus: true, minLines: 2, maxLines: 8),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tx('Vazgeç'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: Text(tx('Kaydet'))),
          ],
        ),
      );
      ctrl.dispose();
      if (v == null || v.trim().isEmpty || v.trim() == _s(m['body']).trim()) return;
      body = {'action': 'message_update', 'id': _i(m['id']), 'message': v.trim()};
    } else {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tx('Mesaj silinsin mi?')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Vazgeç'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Sil'))),
          ],
        ),
      );
      if (ok != true) return;
      body = {'action': 'message_delete', 'id': _i(m['id'])};
    }
    try {
      await widget.session.api.helpdeskAction(body);
      await _load(force: true);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) _toast(e.message);
    }
  }

  Future<void> _openFile(Map<String, dynamic> f) async {
    final id = _i(f['id']);
    if (_opening != null) return;
    setState(() => _opening = id);
    try {
      final r = await widget.session.api.helpdeskFile(id);
      final dir = await getTemporaryDirectory();
      final name = '${r['name'] ?? f['name']}'.replaceAll(RegExp(r'[/\\]'), '_');
      final file = File('${dir.path}/hd_${id}_$name');
      await file.writeAsBytes(base64Decode(_s(r['data'])));
      await OpenFilex.open(file.path);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) _toast(e.message);
    } on Exception {
      if (mounted) _toast(tx('Dosya açılamadı'));
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final d = _data;
    final t = (d?['ticket'] as Map?)?.cast<String, dynamic>();
    final msgs = ((d?['messages'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final files = ((d?['files'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final isAdmin = d?['is_admin'] == true;
    final closed = t?['status'] == 'closed';
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
                child: Row(
                  children: [
                    IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_rounded, color: c.ink)),
                    Text(tx('Talep #{0}', [widget.id]), style: c.text(17, weight: FontWeight.w800)),
                    const Spacer(),
                    if (t != null) _tag(c, _s(t['status_label']), strong: !closed, icon: _statusIcon(_s(t['status']))),
                  ],
                ),
              ),
              Expanded(
                child: SkeletonSwitcher(
                  loading: t == null && _error == null,
                  skeleton: const SkeletonChat(),
                  child: t == null
                      ? Center(child: Text(_error ?? '', style: c.text(14, color: c.muted)))
                      : RefreshIndicator(
                          color: c.ink,
                          onRefresh: () => _load(force: true),
                          child: ListView(
                            controller: _scroll,
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                            physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                            padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                            children: [
                              Text(_s(t['subject']), style: c.text(22, weight: FontWeight.w800, height: 1.25, spacing: -0.5)),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                children: [
                                  if (_s(t['category']).isNotEmpty) _tag(c, _s(t['category'])),
                                  _tag(c, _s(t['priority_label'])),
                                  if (_s(t['project']).isNotEmpty) _tag(c, _s(t['project']), icon: Icons.folder_outlined),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                [
                                  if (_s(t['owner']).isNotEmpty) tx('Açan: {0}', [t['owner']]),
                                  tx('Açıldı {0}', [_ago(_s(t['created_at']))]),
                                  if (_s(t['updated_at']).isNotEmpty) tx('Güncellendi {0}', [_ago(_s(t['updated_at']))]),
                                ].join(' · '),
                                style: c.text(12.5, color: c.muted),
                              ),
                              const SizedBox(height: 10),
                              // Web detayındaki bilgiler: atananlar, sorumlu admin, modül, bitiş tarihi
                              Container(
                                padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                                decoration: BoxDecoration(
                                  color: c.field,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: c.line),
                                ),
                                child: Column(
                                  children: [
                                    _infoRow(
                                      c,
                                      Icons.group_outlined,
                                      tx('Atanan'),
                                      _s(t['assignees']).isEmpty ? tx('Atanmamış') : _s(t['assignees']),
                                      action: isAdmin
                                          ? TextButton(
                                              onPressed: _assign,
                                              child: Text(tx('Değiştir'), style: c.text(13, weight: FontWeight.w700)),
                                            )
                                          : null,
                                    ),
                                    if (_s(t['responsible_admin']).isNotEmpty) _infoRow(c, Icons.verified_user_outlined, tx('Sorumlu admin'), _s(t['responsible_admin'])),
                                    if (_s(t['module']).isNotEmpty) _infoRow(c, Icons.widgets_outlined, tx('Modül'), _s(t['module'])),
                                    if (_s(t['due_date']).isNotEmpty) _infoRow(c, Icons.event_outlined, tx('Bitiş'), _day(_s(t['due_date']))),
                                  ],
                                ),
                              ),
                              if (files.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                c.label(tx('Ekler')),
                                const SizedBox(height: 8),
                                for (final f in files) _fileRow(c, f),
                              ],
                              const SizedBox(height: 18),
                              Row(
                                children: [
                                  Text(trUpper(tx('Yazışma')), style: c.text(11, weight: FontWeight.w700, color: c.muted, spacing: 1.2)),
                                  const SizedBox(width: 10),
                                  Expanded(child: Container(height: 1, color: c.line)),
                                ],
                              ),
                              const SizedBox(height: 12),
                              for (final m in msgs) _bubble(c, m),
                            ],
                          ),
                        ),
                ),
              ),
              if (t != null) _composer(c, isAdmin, closed),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fileRow(ArconMono c, Map<String, dynamic> f) {
    final busy = _opening == _i(f['id']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: c.field,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: c.line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openFile(f),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                Icon(Icons.insert_drive_file_outlined, size: 20, color: c.ink),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_s(f['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(13.5, weight: FontWeight.w600)),
                      Text('${_size(_i(f['size']))} · ${f['by']}', style: c.text(11.5, color: c.muted)),
                    ],
                  ),
                ),
                busy
                    ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.ink))
                    : Icon(Icons.download_rounded, size: 20, color: c.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _infoRow(ArconMono c, IconData icon, String label, String value, {Widget? action}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Icon(icon, size: 18, color: c.muted),
        const SizedBox(width: 10),
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: c.text(12.5, weight: FontWeight.w600, color: c.muted),
          ),
        ),
        Expanded(
          child: Text(value, style: c.text(13.5, weight: FontWeight.w600)),
        ),
        ?action,
      ],
    ),
  );

  /// @ad etiketleri vurgulu (web helpdesk_view mention vurgusu).
  Widget _bodyText(ArconMono c, String body, Color color) {
    final names = ((_data?['mentionable'] as List?) ?? const []).whereType<Map>().map((u) => _s(u['username'])).where((n) => n.isNotEmpty).toList()..sort((a, b) => b.length.compareTo(a.length));
    if (names.isEmpty || !body.contains('@')) return SelectableText(body, style: c.text(14.5, height: 1.45, color: color));
    final re = RegExp('@(${names.map(RegExp.escape).join('|')})');
    final spans = <TextSpan>[];
    var last = 0;
    for (final mt in re.allMatches(body)) {
      if (mt.start > last) spans.add(TextSpan(text: body.substring(last, mt.start)));
      spans.add(
        TextSpan(
          text: mt.group(0),
          style: const TextStyle(fontWeight: FontWeight.w800, decoration: TextDecoration.underline),
        ),
      );
      last = mt.end;
    }
    if (last < body.length) spans.add(TextSpan(text: body.substring(last)));
    return SelectableText.rich(
      TextSpan(
        style: c.text(14.5, height: 1.45, color: color),
        children: spans,
      ),
    );
  }

  Widget _bubble(ArconMono c, Map<String, dynamic> m) {
    final mine = m['mine'] == true;
    final staff = m['staff'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(mine ? tx('Sen') : _s(m['user']), style: c.text(11.5, weight: FontWeight.w700, color: c.muted)),
                if (staff && !mine) ...[const SizedBox(width: 6), _tag(c, tx('Destek'), strong: true)],
                const SizedBox(width: 6),
                Text(_ago(_s(m['at'])), style: c.text(11, color: c.faint)),
                if (m['edited'] == true) ...[const SizedBox(width: 4), Text(tx('· düzenlendi'), style: c.text(11, color: c.faint))],
              ],
            ),
          ),
          const SizedBox(height: 4),
          GestureDetector(
            onLongPress: m['can_edit'] == true ? () => _messageMenu(m) : null,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(
                  color: mine ? c.ink : c.field,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(mine ? 16 : 4),
                    bottomRight: Radius.circular(mine ? 4 : 16),
                  ),
                  border: mine ? null : Border.all(color: c.line),
                ),
                child: _bodyText(c, _s(m['body']), mine ? c.bg : c.ink),
              ),
            ),
          ),
          if (m['can_edit'] == true)
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 4),
              child: GestureDetector(
                onTap: () => _messageMenu(m),
                child: Text(
                  tx('Düzenle / sil'),
                  style: c.text(11.5, weight: FontWeight.w600, color: c.muted),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _composer(ArconMono c, bool isAdmin, bool closed) {
    return Container(
      decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.line))),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (closed && !isAdmin)
            Padding(
              padding: const EdgeInsets.only(bottom: 6, left: 4),
              child: Text(tx('Talep kapalı; yazarsan yeniden açılır.'), style: c.text(12, color: c.muted)),
            ),
          if (isAdmin && _statuses.isNotEmpty)
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final s in _statuses) ...[
                    GestureDetector(
                      onTap: () => setState(() => _status = _s(s['key'])),
                      child: AnimatedContainer(
                        duration: Motion.of(context, Motion.fast),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _status == _s(s['key']) ? c.ink : c.field,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: _status == _s(s['key']) ? c.ink : c.line),
                        ),
                        child: Text(_s(s['label']), style: c.text(12, weight: FontWeight.w700, color: _status == _s(s['key']) ? c.bg : c.ink)),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          if (isAdmin && _statuses.isNotEmpty) const SizedBox(height: 8),
          _HelpdeskMentions(
            controller: _reply,
            users: [for (final u in ((_data?['mentionable'] as List?) ?? const []).whereType<Map>()) (id: _i(u['id']), name: _s(u['username']))],
            onPick: (id, name) => _mentions[id] = name,
          ),
          if (_file != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(Icons.insert_drive_file_outlined, size: 16, color: c.muted),
                  const SizedBox(width: 6),
                  Expanded(child: Text('${_file!.name} · ${_size(_file!.size)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(12.5, color: c.muted))),
                  GestureDetector(onTap: () => setState(() => _file = null), child: Icon(Icons.close_rounded, size: 18, color: c.muted)),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(tooltip: tx('Dosya ekle'), onPressed: _pick, icon: Icon(Icons.attach_file_rounded, color: c.ink)),
              Expanded(
                child: TextField(
                  controller: _reply,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  keyboardAppearance: c.dark ? Brightness.dark : Brightness.light,
                  style: c.text(15, height: 1.35),
                  cursorColor: c.ink,
                  decoration: c.input(tx('Yanıt yaz… (@ ile kişi etiketle)'), null).copyWith(contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), isDense: true),
                ),
              ),
              const SizedBox(width: 6),
              ListenableBuilder(
                listenable: _reply,
                builder: (_, _) {
                  final can = _reply.text.trim().isNotEmpty && !_sending;
                  return GestureDetector(
                    onTap: can ? _send : null,
                    child: AnimatedContainer(
                      duration: Motion.of(context, Motion.fast),
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: can ? c.ink : c.line, shape: BoxShape.circle),
                      child: _sending
                          ? Padding(padding: const EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2, color: c.bg))
                          : Icon(Icons.arrow_upward_rounded, color: c.bg),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// @etiket önerisi: imleçten önce "@ab" yazılınca eşleşen kişiler; seçilince "@Ad Soyad " eklenir (web helpdesk_mentions.js).
class _HelpdeskMentions extends StatefulWidget {
  const _HelpdeskMentions({required this.controller, required this.users, required this.onPick});
  final TextEditingController controller;
  final List<({int id, String name})> users;
  final void Function(int id, String name) onPick;

  @override
  State<_HelpdeskMentions> createState() => _HelpdeskMentionsState();
}

class _HelpdeskMentionsState extends State<_HelpdeskMentions> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  ({int start, String q})? _token() {
    final v = widget.controller.value;
    final cur = v.selection.baseOffset;
    if (cur < 0 || cur > v.text.length) return null;
    final m = RegExp(r'(^|\s)@([^\s@]{0,30})$').firstMatch(v.text.substring(0, cur));
    if (m == null) return null;
    return (start: cur - m.group(2)!.length - 1, q: m.group(2)!.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final tok = _token();
    if (tok == null || widget.users.isEmpty) return const SizedBox.shrink();
    final c = ArconMono.of(context);
    final list = widget.users.where((u) => tok.q.isEmpty || u.name.toLowerCase().contains(tok.q)).take(5).toList();
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: c.field,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line),
      ),
      child: list.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(12),
              child: Text(tx('Kişi bulunamadı'), style: c.text(13, color: c.muted)),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final u in list)
                  InkWell(
                    onTap: () {
                      final v = widget.controller.value;
                      final cur = v.selection.baseOffset;
                      final ins = '@${u.name} ';
                      widget.controller.value = TextEditingValue(
                        text: v.text.replaceRange(tok.start, cur, ins),
                        selection: TextSelection.collapsed(offset: tok.start + ins.length),
                      );
                      widget.onPick(u.id, u.name);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      child: Row(
                        children: [
                          Icon(Icons.alternate_email_rounded, size: 16, color: c.muted),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              u.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: c.text(14, weight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Talep formundaki proje seçeneği: ARCON ürünü ise Iconsax ikonu,
/// AI modülü ise webdeki modül ikonu, ikisi de yoksa baş harfler.
class _HdProject {
  const _HdProject({required this.id, required this.name, this.glyph, this.module});
  final int? id;
  final String name;
  final IconData? glyph;
  final ArconModule? module;
}

class _ProjectIcon extends StatelessWidget {
  const _ProjectIcon({required this.project, this.size = 40, this.selected = false});
  final _HdProject project;
  final double size;
  final bool selected;

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final first = parts.first.characters;
    final b = parts.length > 1 ? parts[1].characters.first : (first.length > 1 ? first.elementAt(1) : '');
    return trUpper('${first.first}$b');
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final radius = BorderRadius.circular(size * 0.28);
    final module = project.module;
    final fg = selected ? c.bg : c.ink;
    // Tüm ikonlar aynı kutuda: seçili değilken açık zemin, seçiliyken siyah.
    final svg = module?.iconSvg;
    final url = module?.iconUrl;
    final glyph = project.glyph ?? (module != null ? clubFeatureIcon(module.key) : null);
    return AnimatedContainer(
      duration: Motion.of(context, Motion.fast),
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: selected ? c.ink : c.field,
        borderRadius: radius,
        border: Border.all(color: selected ? c.ink : c.line),
      ),
      child: svg != null
          ? SvgPicture.string(svg, width: size * 0.48, height: size * 0.48, colorFilter: ColorFilter.mode(fg, BlendMode.srcIn))
          : url != null
          ? Padding(
              padding: EdgeInsets.all(size * 0.16),
              child: CachedNetworkImage(
                imageUrl: url,
                memCacheWidth: 120,
                fit: BoxFit.contain,
                color: fg,
                colorBlendMode: BlendMode.srcIn,
                errorWidget: (_, _, _) => Icon(glyph ?? Icons.widgets_outlined, size: size * 0.5, color: fg),
              ),
            )
          : glyph != null
          ? Icon(glyph, size: size * 0.5, color: selected ? c.bg : c.ink)
          : Text(
              _initials(project.name),
              style: c.text(size * 0.32, weight: FontWeight.w800, spacing: 0.3, color: selected ? c.bg : c.ink),
            ),
    );
  }
}

/// Yeni talepte proje seçimi: sabit yükseklik, debounce'lu arama, ikonlu satırlar.
/// `''` döndürmek "proje yok" demektir; kapatılırsa null.
class _ProjectPickerSheet extends StatefulWidget {
  const _ProjectPickerSheet({required this.projects, required this.selected});

  final List<_HdProject> projects;
  final String? selected;

  @override
  State<_ProjectPickerSheet> createState() => _ProjectPickerSheetState();
}

class _ProjectPickerSheetState extends State<_ProjectPickerSheet> {
  final _q = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _query = v);
    });
  }

  void _clear() {
    _debounce?.cancel();
    _q.clear();
    setState(() => _query = '');
  }

  static String _norm(String s) => s.toLowerCase().replaceAll('ı', 'i').replaceAll('i̇', 'i').replaceAll('ş', 's').replaceAll('ğ', 'g').replaceAll('ü', 'u').replaceAll('ö', 'o').replaceAll('ç', 'c');

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final mq = MediaQuery.of(context);
    final q = _norm(_query.trim());
    final items = q.isEmpty ? widget.projects : widget.projects.where((p) => _norm(p.name).contains(q)).toList();
    final showSearch = widget.projects.length > 6;
    // Sabit yükseklik: liste filtrelenince ya da boşalınca sheet zıplamaz.
    // Klavye açıksa kalan alana sığacak kadar kısalır.
    final fixed = mq.size.height * 0.72;
    final room = mq.size.height - mq.viewInsets.bottom - mq.padding.top - 16;
    final height = fixed < room ? fixed : room;

    Widget check(bool selected) => AnimatedSwitcher(
      duration: Motion.of(context, Motion.fast),
      child: selected
          ? Container(
              key: const ValueKey('on'),
              width: 22,
              height: 22,
              decoration: BoxDecoration(color: c.ink, shape: BoxShape.circle),
              child: Icon(Icons.check_rounded, size: 15, color: c.bg),
            )
          : Container(
              key: const ValueKey('off'),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: c.line, width: 1.5),
              ),
            ),
    );

    Widget row({required String title, required bool selected, required VoidCallback onTap, required Widget leading, String? subtitle}) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          color: selected ? c.field : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: selected ? c.ink : Colors.transparent, width: 1.2),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
              child: Row(
                children: [
                  leading,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: c.text(15, weight: selected ? FontWeight.w700 : FontWeight.w600),
                        ),
                        if (subtitle != null) ...[const SizedBox(height: 2), Text(subtitle, style: c.text(12.5, color: c.muted))],
                      ],
                    ),
                  ),
                  check(selected),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(color: c.line, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tx('Proje seç'), style: c.text(22, weight: FontWeight.w800, spacing: -0.5)),
                        const SizedBox(height: 4),
                        Text(tx('Talebin hangi ürünle ilgili olduğunu seç.'), style: c.text(13.5, color: c.muted)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tx('Kapat'),
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: c.muted),
                  ),
                ],
              ),
            ),
            if (showSearch)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _q,
                  builder: (context, v, _) => TextField(
                    controller: _q,
                    onChanged: _onChanged,
                    textInputAction: TextInputAction.search,
                    style: c.text(15),
                    decoration: c.input(
                      tx('Proje ara'),
                      Icons.search_rounded,
                      suffix: v.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: tx('Temizle'),
                              onPressed: _clear,
                              icon: Icon(Icons.close_rounded, size: 18, color: c.faint),
                            ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 40),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.search_off_rounded, size: 30, color: c.faint),
                          const SizedBox(height: 10),
                          Text(tx('“{0}” ile eşleşen proje yok', [_query.trim()]), style: c.text(14, color: c.muted)),
                        ],
                      ),
                    )
                  : ListView(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(12, 10, 12, 16 + mq.padding.bottom),
                      children: [
                        if (q.isEmpty) ...[
                          row(
                            title: tx('Proje yok'),
                            subtitle: tx('Genel bir talep'),
                            selected: widget.selected == null,
                            onTap: () => Navigator.pop(context, ''),
                            leading: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(color: c.line),
                              ),
                              child: Icon(Icons.block_rounded, size: 18, color: c.muted),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                            child: Text(
                              trUpper(tx('Projeler · {0}', [widget.projects.length])),
                              style: c.text(11, weight: FontWeight.w700, spacing: 1, color: c.muted),
                            ),
                          ),
                        ],
                        for (final p in items)
                          row(
                            title: p.name,
                            selected: widget.selected == p.name,
                            onTap: () => Navigator.pop(context, p.name),
                            leading: _ProjectIcon(project: p, selected: widget.selected == p.name),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
