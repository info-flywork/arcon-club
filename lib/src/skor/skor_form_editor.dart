import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../auth/session_controller.dart';
import '../i18n/i18n.dart';
import '../ui/mono.dart';
import '../ui/skeleton.dart';

int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// Anket editörü (web arcon-skor_anketler ?yeni / ?duzenle, Google Form gibi):
/// başlık, açıklama, sorular (6 tür, zorunlu, açıklama, seçenekler, ölçek), hedef kitle, anonim, bitiş tarihi;
/// "Taslağı kaydet" ya da "Yayınla" (yayınlanınca Arconnect mesajı + mail gider, sorular kilitlenir).
class SkorFormEditScreen extends StatefulWidget {
  const SkorFormEditScreen({
    super.key,
    required this.session,
    this.formId = 0,
    this.template = '',
  });

  final SessionController session;

  /// Taslak düzenleme; 0 ise yeni anket.
  final int formId;

  /// Yeni ankette hazır şablon anahtarı (boş = boş anket).
  final String template;

  @override
  State<SkorFormEditScreen> createState() => _SkorFormEditScreenState();
}

class _SkorFormEditScreenState extends State<SkorFormEditScreen> {
  String? _error;
  bool _loaded = false;
  bool _busy = false;
  bool _dirty = false;
  int _keySeq = 0;

  int _id = 0;
  String _title = '';
  String _desc = '';
  String _templateKey = '';
  bool _anonymous = false;
  DateTime? _closes;
  String _audType = 'all';
  List<String> _audDepts = [];
  List<int> _audUsers = [];

  /// Sorular: sunucu alanları + yerel '_k' (anahtar) ve '_ok' (seçenek anahtarları).
  List<Map<String, dynamic>> _qs = [];
  List<({String key, String label})> _types = const [];
  List<String> _depts = const [];
  List<({int id, String name, String dept})> _people = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  int _k() => ++_keySeq;

  Future<void> _load() async {
    try {
      final j = await widget.session.api.skorFormEdit(
        id: widget.formId,
        template: widget.template,
      );
      // Sunucu editörü bilmiyorsa (api/v1/skor.php eski) boş form açılmasın
      if (j['form'] is! Map ||
          j['types'] is! List ||
          (j['types'] as List).isEmpty) {
        if (mounted) {
          setState(
            () => _error = tx(
              'Anket editörü sunucuda henüz güncel değil. Biraz sonra tekrar dene.',
            ),
          );
        }
        return;
      }
      final f = (j['form'] as Map).cast<String, dynamic>();
      final aud = ((f['audience'] as Map?) ?? const {}).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _id = _i(f['id']);
        _title = '${f['title'] ?? ''}';
        _desc = '${f['description'] ?? ''}';
        _templateKey = '${f['template_key'] ?? ''}';
        _anonymous = f['anonymous'] == true;
        _closes = f['closes_at'] == null
            ? null
            : DateTime.tryParse('${f['closes_at']}'.replaceFirst(' ', 'T'));
        _audType = '${aud['type'] ?? 'all'}';
        _audDepts = ((aud['depts'] as List?) ?? const [])
            .map((e) => '$e')
            .toList();
        _audUsers = ((aud['users'] as List?) ?? const [])
            .map(_i)
            .where((e) => e > 0)
            .toList();
        _qs = [
          for (final q
              in ((f['questions'] as List?) ?? const []).whereType<Map>())
            _prep(q.cast<String, dynamic>()),
        ];
        _types = [
          for (final t in ((j['types'] as List?) ?? const []).whereType<Map>())
            (key: '${t['key']}', label: '${t['label']}'),
        ];
        _depts = ((j['depts'] as List?) ?? const []).map((e) => '$e').toList();
        _people = [
          for (final p in ((j['people'] as List?) ?? const []).whereType<Map>())
            (
              id: _i(p['id']),
              name: '${p['name'] ?? ''}',
              dept: '${p['dept'] ?? ''}',
            ),
        ];
        _loaded = true;
      });
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) setState(() => _error = e.message);
    }
  }

  Map<String, dynamic> _prep(Map<String, dynamic> q) {
    final opts = ((q['options'] as List?) ?? const [])
        .map((e) => '$e')
        .toList();
    return {
      ...q,
      'type': '${q['type'] ?? 'single'}',
      'title': '${q['title'] ?? ''}',
      'help': '${q['help'] ?? ''}',
      'required': q['required'] != false,
      'options': opts,
      'min': _i(q['min'] ?? 1),
      'max': _i(q['max'] ?? 5),
      'min_label': '${q['min_label'] ?? ''}',
      'max_label': '${q['max_label'] ?? ''}',
      '_k': _k(),
      '_ok': [for (final _ in opts) _k()],
    };
  }

  void _touch(VoidCallback f) => setState(() {
    f();
    _dirty = true;
  });

  Map<String, dynamic> _newQuestion(String type) => _prep({
    'type': type,
    'title': '',
    'required': true,
    if (type == 'single' || type == 'multi')
      'options': [tx('Seçenek 1'), tx('Seçenek 2')],
    if (type == 'scale') ...{'min': 1, 'max': 5},
  });

  int get _targetCount => switch (_audType) {
    'dept' =>
      _people
          .where(
            (p) => _audDepts
                .map((d) => d.toLowerCase())
                .contains(p.dept.toLowerCase()),
          )
          .length,
    'users' => _audUsers.length,
    _ => _people.length,
  };

  Map<String, Object?> _payload() => {
    'title': _title.trim(),
    'description': _desc.trim(),
    'anonymous': _anonymous,
    'template_key': _templateKey,
    'closes_at': _closes == null
        ? null
        : '${_closes!.toIso8601String().substring(0, 16).replaceFirst('T', ' ')}:00',
    'audience': {'type': _audType, 'depts': _audDepts, 'users': _audUsers},
    'questions': [
      for (final q in _qs)
        {
          for (final e in q.entries)
            if (!e.key.startsWith('_')) e.key: e.value,
        },
    ],
  };

  Future<void> _save({required bool publish}) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    if (publish) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tx('Anket yayınlansın mı?')),
          content: Text(
            tx(
              '“{0}” {1} kişiye Arconnect mesajı ve mail olarak gidecek. Yayınlanan anketin soruları değiştirilemez.',
              [
                _title.trim().isEmpty ? tx('Adsız anket') : _title.trim(),
                _targetCount,
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tx('Vazgeç')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tx('Yayınla')),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    try {
      final r = await widget.session.api.skorFormSave(
        _id,
        _payload(),
        publish: publish,
      );
      HapticFeedback.mediumImpact();
      _id = _i(r['id']);
      _dirty = false;
      if (!mounted) return;
      if (publish) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              tx(
                'Anket yayınlandı; kişilere Arconnect mesajı ve mail gidiyor.',
              ),
            ),
          ),
        );
        Navigator.of(context).pop(true);
      } else {
        messenger.showSnackBar(
          SnackBar(content: Text(tx('Taslak kaydedildi'))),
        );
      }
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmLeave() async {
    if (!_dirty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tx('Değişiklikler kaydedilmedi')),
        content: Text(tx('Çıkarsan son değişikliklerin kaybolur.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tx('Kal')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tx('Çık')),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _pickCloses() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _closes ?? now.add(const Duration(days: 7)),
      firstDate: now,
      lastDate: DateTime(now.year + 2),
      helpText: tx('Bitiş tarihi'),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        _closes ?? DateTime(d.year, d.month, d.day, 18),
      ),
    );
    if (t == null) return;
    _touch(() => _closes = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Future<void> _pickUsers() async {
    final sel = await showModalBottomSheet<List<int>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _UserPicker(people: _people, selected: _audUsers),
    );
    if (sel != null) _touch(() => _audUsers = sel);
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _confirmLeave()) {
          _dirty = false;
          nav.pop();
        }
      },
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.arrow_back_rounded, color: c.ink),
                    ),
                    Expanded(
                      child: Text(
                        _id > 0 ? tx('Taslak') : tx('Yeni anket'),
                        style: c.text(18, weight: FontWeight.w800),
                      ),
                    ),
                    if (_loaded)
                      TextButton(
                        onPressed: _busy ? null : () => _save(publish: false),
                        style: TextButton.styleFrom(foregroundColor: c.ink),
                        child: Text(
                          tx('Taslağı kaydet'),
                          style: c.text(13.5, weight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: !_loaded
                    ? (_error != null
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: c.text(14, color: c.muted),
                                ),
                              ),
                            )
                          : const SkeletonList(count: 4, leading: false))
                    : ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        children: [
                          _headCard(c),
                          for (var i = 0; i < _qs.length; i++)
                            _questionCard(c, i),
                          _addQuestion(c),
                          const SizedBox(height: 18),
                          _settingsCard(c),
                        ],
                      ),
              ),
              if (_loaded)
                Container(
                  padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + pad.bottom),
                  decoration: BoxDecoration(
                    color: c.bg,
                    border: Border(top: BorderSide(color: c.line)),
                  ),
                  child: c.primaryButton(
                    tx('Yayınla · {0} kişi', [_targetCount]),
                    busy: _busy,
                    onPressed: () => _save(publish: true),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(ArconMono c, List<Widget> children, {Key? key}) => Container(
    key: key,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(
      color: c.field,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: c.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  InputDecoration _dec(ArconMono c, String hint) => InputDecoration(
    hintText: hint,
    hintStyle: c.text(14.5, color: c.faint),
    isDense: true,
    border: UnderlineInputBorder(borderSide: BorderSide(color: c.line)),
    enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: c.line)),
    focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: c.ink)),
  );

  Widget _headCard(ArconMono c) => _card(c, [
    TextFormField(
      initialValue: _title,
      maxLength: 200,
      style: c.text(20, weight: FontWeight.w800),
      cursorColor: c.ink,
      decoration: _dec(c, tx('Anket başlığı')).copyWith(counterText: ''),
      onChanged: (v) => _touch(() => _title = v),
    ),
    const SizedBox(height: 6),
    TextFormField(
      initialValue: _desc,
      maxLength: 2000,
      minLines: 1,
      maxLines: 5,
      style: c.text(14.5, color: c.muted),
      cursorColor: c.ink,
      decoration: _dec(
        c,
        tx('Açıklama (isteğe bağlı)'),
      ).copyWith(counterText: ''),
      onChanged: (v) => _touch(() => _desc = v),
    ),
  ]);

  Widget _questionCard(ArconMono c, int i) {
    final q = _qs[i];
    final type = '${q['type']}';
    final opts = (q['options'] as List).cast<String>();
    final okeys = (q['_ok'] as List).cast<int>();
    return _card(c, key: ValueKey('q${q['_k']}'), [
      Row(
        children: [
          Text(
            '${i + 1}.',
            style: c.text(13, weight: FontWeight.w800, color: c.faint),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _types.any((t) => t.key == type) ? type : null,
                isDense: true,
                isExpanded: true,
                style: c.text(13.5, weight: FontWeight.w700),
                dropdownColor: c.bg,
                items: [
                  for (final t in _types)
                    DropdownMenuItem(value: t.key, child: Text(t.label)),
                ],
                onChanged: (v) {
                  if (v == null || v == type) return;
                  _touch(() {
                    q['type'] = v;
                    if ((v == 'single' || v == 'multi') && opts.length < 2) {
                      q['options'] = [tx('Seçenek 1'), tx('Seçenek 2')];
                      q['_ok'] = [_k(), _k()];
                    }
                  });
                },
              ),
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert_rounded, color: c.muted, size: 20),
            onSelected: (a) => _touch(() {
              switch (a) {
                case 'up':
                  _qs.insert(i - 1, _qs.removeAt(i));
                case 'down':
                  _qs.insert(i + 1, _qs.removeAt(i));
                case 'copy':
                  final copy = _prep({...q, 'id': ''});
                  _qs.insert(i + 1, copy);
                case 'delete':
                  _qs.removeAt(i);
              }
            }),
            itemBuilder: (_) => [
              if (i > 0)
                PopupMenuItem(value: 'up', child: Text(tx('Yukarı taşı'))),
              if (i < _qs.length - 1)
                PopupMenuItem(value: 'down', child: Text(tx('Aşağı taşı'))),
              PopupMenuItem(value: 'copy', child: Text(tx('Kopyala'))),
              if (_qs.length > 1)
                PopupMenuItem(value: 'delete', child: Text(tx('Sil'))),
            ],
          ),
        ],
      ),
      TextFormField(
        initialValue: '${q['title']}',
        maxLength: 500,
        minLines: 1,
        maxLines: 4,
        style: c.text(15.5, weight: FontWeight.w700),
        cursorColor: c.ink,
        decoration: _dec(c, tx('Soru')).copyWith(counterText: ''),
        onChanged: (v) => _touch(() => q['title'] = v),
      ),
      TextFormField(
        initialValue: '${q['help']}',
        maxLength: 300,
        style: c.text(13, color: c.muted),
        cursorColor: c.ink,
        decoration: _dec(
          c,
          tx('Açıklama (isteğe bağlı)'),
        ).copyWith(counterText: ''),
        onChanged: (v) => _touch(() => q['help'] = v),
      ),
      const SizedBox(height: 8),
      if (type == 'single' || type == 'multi') ...[
        for (var o = 0; o < opts.length; o++)
          Row(
            key: ValueKey('o${okeys[o]}'),
            children: [
              Icon(
                type == 'multi'
                    ? Icons.check_box_outline_blank_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: c.faint,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  initialValue: opts[o],
                  maxLength: 200,
                  style: c.text(14.5),
                  cursorColor: c.ink,
                  decoration: _dec(
                    c,
                    tx('Seçenek {0}', [o + 1]),
                  ).copyWith(counterText: ''),
                  onChanged: (v) => _touch(() => opts[o] = v),
                ),
              ),
              if (opts.length > 2)
                IconButton(
                  tooltip: tx('Seçeneği sil'),
                  icon: Icon(Icons.close_rounded, size: 18, color: c.muted),
                  onPressed: () => _touch(() {
                    opts.removeAt(o);
                    okeys.removeAt(o);
                  }),
                ),
            ],
          ),
        if (opts.length < 30)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _touch(() {
                opts.add(tx('Seçenek {0}', [opts.length + 1]));
                okeys.add(_k());
              }),
              style: TextButton.styleFrom(foregroundColor: c.ink),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(
                tx('Seçenek ekle'),
                style: c.text(13.5, weight: FontWeight.w700),
              ),
            ),
          ),
      ],
      if (type == 'scale') ...[
        Row(
          children: [
            _numDrop(c, _i(q['min']), const [
              0,
              1,
            ], (v) => _touch(() => q['min'] = v)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text('–', style: c.text(15)),
            ),
            _numDrop(c, _i(q['max']), [
              for (var n = 2; n <= 10; n++) n,
            ], (v) => _touch(() => q['max'] = v)),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: '${q['min_label']}',
                maxLength: 60,
                style: c.text(13.5),
                decoration: _dec(
                  c,
                  tx('{0} etiketi (isteğe bağlı)', [q['min']]),
                ).copyWith(counterText: ''),
                onChanged: (v) => _touch(() => q['min_label'] = v),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                initialValue: '${q['max_label']}',
                maxLength: 60,
                style: c.text(13.5),
                decoration: _dec(
                  c,
                  tx('{0} etiketi (isteğe bağlı)', [q['max']]),
                ).copyWith(counterText: ''),
                onChanged: (v) => _touch(() => q['max_label'] = v),
              ),
            ),
          ],
        ),
      ],
      if (type == 'short' || type == 'long' || type == 'date')
        Text(switch (type) {
          'long' => tx('Uzun metin cevabı'),
          'date' => tx('Tarih seçilecek'),
          _ => tx('Kısa metin cevabı'),
        }, style: c.text(13, color: c.faint)),
      const SizedBox(height: 4),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            tx('Zorunlu'),
            style: c.text(13, weight: FontWeight.w600, color: c.muted),
          ),
          Switch.adaptive(
            value: q['required'] == true,
            onChanged: (v) => _touch(() => q['required'] = v),
          ),
        ],
      ),
    ]);
  }

  Widget _numDrop(
    ArconMono c,
    int value,
    List<int> values,
    ValueChanged<int> onChanged,
  ) => DropdownButton<int>(
    value: values.contains(value) ? value : values.first,
    isDense: true,
    style: c.text(15, weight: FontWeight.w700),
    dropdownColor: c.bg,
    items: [
      for (final v in values) DropdownMenuItem(value: v, child: Text('$v')),
    ],
    onChanged: (v) {
      if (v != null) onChanged(v);
    },
  );

  Widget _addQuestion(ArconMono c) => OutlinedButton.icon(
    onPressed: () async {
      final type = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: SizedBox(
            width: double.infinity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tx('Soru türü'),
                  style: c.text(15, weight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                for (final t in _types)
                  ListTile(
                    leading: Icon(switch (t.key) {
                      'single' => Icons.radio_button_checked_rounded,
                      'multi' => Icons.check_box_outlined,
                      'short' => Icons.short_text_rounded,
                      'long' => Icons.notes_rounded,
                      'scale' => Icons.linear_scale_rounded,
                      'date' => Icons.event_outlined,
                      _ => Icons.help_outline_rounded,
                    }, color: c.ink),
                    title: Text(
                      t.label,
                      style: c.text(15, weight: FontWeight.w600),
                    ),
                    onTap: () => Navigator.pop(ctx, t.key),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
      if (type != null && _qs.length < 60) {
        _touch(() => _qs.add(_newQuestion(type)));
      }
    },
    style: OutlinedButton.styleFrom(
      foregroundColor: c.ink,
      side: BorderSide(color: c.line),
      minimumSize: const Size.fromHeight(48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    icon: const Icon(Icons.add_rounded),
    label: Text(tx('Soru ekle'), style: c.text(14.5, weight: FontWeight.w700)),
  );

  Widget _settingsCard(ArconMono c) {
    Widget seg(String key, String label) => Expanded(
      child: GestureDetector(
        onTap: () => _touch(() => _audType = key),
        child: Container(
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _audType == key ? c.ink : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            style: c.text(
              13,
              weight: FontWeight.w700,
              color: _audType == key ? c.bg : c.ink,
            ),
          ),
        ),
      ),
    );
    return _card(c, [
      Text(tx('Kime gidecek?'), style: c.text(15, weight: FontWeight.w800)),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: c.line),
        ),
        child: Row(
          children: [
            seg('all', tx('Herkes')),
            seg('dept', tx('Departman')),
            seg('users', tx('Kişiler')),
          ],
        ),
      ),
      const SizedBox(height: 10),
      if (_audType == 'dept')
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final d in _depts)
              FilterChip(
                label: Text(d),
                selected: _audDepts.contains(d),
                onSelected: (on) =>
                    _touch(() => on ? _audDepts.add(d) : _audDepts.remove(d)),
              ),
          ],
        ),
      if (_audType == 'users')
        OutlinedButton.icon(
          onPressed: _pickUsers,
          style: OutlinedButton.styleFrom(
            foregroundColor: c.ink,
            side: BorderSide(color: c.line),
          ),
          icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
          label: Text(
            _audUsers.isEmpty
                ? tx('Kişi seç')
                : tx('{0} kişi seçili', [_audUsers.length]),
          ),
        ),
      Text(
        tx('{0} kişiye gidecek', [_targetCount]),
        style: c.text(12.5, color: c.muted),
      ),
      const Divider(height: 24),
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tx('Anonim'),
                  style: c.text(14.5, weight: FontWeight.w700),
                ),
                Text(
                  tx('Sonuçlarda isimler görünmez'),
                  style: c.text(12.5, color: c.muted),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: _anonymous,
            onChanged: (v) => _touch(() => _anonymous = v),
          ),
        ],
      ),
      const Divider(height: 24),
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tx('Bitiş tarihi'),
                  style: c.text(14.5, weight: FontWeight.w700),
                ),
                Text(
                  _closes == null
                      ? tx('Yok (elle kapatana kadar açık)')
                      : '${_closes!.day.toString().padLeft(2, '0')}.${_closes!.month.toString().padLeft(2, '0')}.${_closes!.year} '
                            '${_closes!.hour.toString().padLeft(2, '0')}:${_closes!.minute.toString().padLeft(2, '0')}',
                  style: c.text(12.5, color: c.muted),
                ),
              ],
            ),
          ),
          if (_closes != null)
            IconButton(
              tooltip: tx('Bitişi kaldır'),
              icon: Icon(Icons.close_rounded, color: c.muted),
              onPressed: () => _touch(() => _closes = null),
            ),
          TextButton(
            onPressed: _pickCloses,
            style: TextButton.styleFrom(foregroundColor: c.ink),
            child: Text(
              _closes == null ? tx('Ekle') : tx('Değiştir'),
              style: c.text(13.5, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ]);
  }
}

class _UserPicker extends StatefulWidget {
  const _UserPicker({required this.people, required this.selected});
  final List<({int id, String name, String dept})> people;
  final List<int> selected;

  @override
  State<_UserPicker> createState() => _UserPickerState();
}

class _UserPickerState extends State<_UserPicker> {
  String _q = '';
  late final List<int> _sel = [...widget.selected];

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final q = _q.toLowerCase();
    final list = widget.people
        .where(
          (p) =>
              q.isEmpty ||
              p.name.toLowerCase().contains(q) ||
              p.dept.toLowerCase().contains(q),
        )
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tx('Kişiler · {0} seçili', [_sel.length]),
                      style: c.text(15, weight: FontWeight.w800),
                    ),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _sel),
                    child: Text(tx('Tamam')),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: TextField(
                onChanged: (v) => setState(() => _q = v),
                style: c.text(14.5),
                decoration: c.input(
                  tx('İsim ya da departman ara'),
                  Icons.search_rounded,
                ),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Center(
                      child: Text(
                        tx('Kişi bulunamadı'),
                        style: c.text(14, color: c.muted),
                      ),
                    )
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final p = list[i];
                        final on = _sel.contains(p.id);
                        return CheckboxListTile(
                          value: on,
                          title: Text(
                            p.name,
                            style: c.text(14.5, weight: FontWeight.w600),
                          ),
                          subtitle: p.dept.isEmpty
                              ? null
                              : Text(
                                  p.dept,
                                  style: c.text(12.5, color: c.muted),
                                ),
                          onChanged: (_) => setState(
                            () => on ? _sel.remove(p.id) : _sel.add(p.id),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
