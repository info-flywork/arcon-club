import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../auth/session_controller.dart';
import '../config.dart';
import '../ui/mono.dart';
import '../ui/motion.dart';
import '../ui/native_fallback.dart';
import '../ui/skeleton.dart';
import 'skor_screens.dart';

int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
List<Map<String, dynamic>> _maps(Object? v) => ((v as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

/// "2026-11-27 10:11:00" → "27.11.2026"
String _day(Object? v) {
  final s = '${v ?? ''}';
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  return m == null ? s : '${m[3]}.${m[2]}.${m[1]}';
}

/// Ortak üst çubuk (geri + başlık + sağ düğmeler)
Widget _topBar(BuildContext context, ArconMono c, String title, {List<Widget> actions = const []}) => Padding(
  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
  child: Row(
    children: [
      IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_rounded, color: c.ink)),
      Expanded(
        child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(18, weight: FontWeight.w800, spacing: 0.2)),
      ),
      ...actions,
    ],
  ),
);

Widget _sectionHead(ArconMono c, String t) => Padding(
  padding: const EdgeInsets.only(top: 22, bottom: 10),
  child: Row(
    children: [
      Text(trUpper(t), style: c.text(11, weight: FontWeight.w700, color: c.muted, spacing: 1.2)),
      const SizedBox(width: 10),
      Expanded(child: Container(height: 1, color: c.line)),
    ],
  ),
);

/* ============================== Ana ekran ============================== */

/// ARCON SCORE — webdeki yeni hali: sana gönderilen anketler (Google Form gibi), cevapladıkların,
/// aylık AI-Durum Anketi kartı; yetkililere "Anketler" (sonuçlar, kapat / kopyala / sil).
class SkorHomeScreen extends StatefulWidget {
  const SkorHomeScreen({super.key, required this.session, required this.config});

  final SessionController session;
  final ArconAppConfig config;

  @override
  State<SkorHomeScreen> createState() => _SkorHomeScreenState();
}

class _SkorHomeScreenState extends State<SkorHomeScreen> {
  Map<String, dynamic>? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final c = await widget.session.api.cachedSkorForms();
    if (c != null && c['pending'] != null && mounted) setState(() => _data = c);
    await _load();
  }

  Future<void> _load({bool force = false}) async {
    try {
      final j = await widget.session.api.skorForms(force: force);
      if (!mounted) return;
      // Sunucu henüz anketleri bilmiyorsa (eski api/v1/skor) eski AI-Durum ekranı açılır
      if (j['pending'] == null) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => SkorAiDurumScreen(session: widget.session, config: widget.config)),
        );
        return;
      }
      setState(() {
        _data = j;
        _error = null;
      });
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (!mounted) return;
      if (_data == null && serverLacksApi(e)) {
        openWebFallback(context, session: widget.session, config: widget.config, title: 'ARCON SCORE', path: 'arcon-skor', replace: true);
        return;
      }
      setState(() => _error = e.message);
    }
  }

  Future<void> _openForm(int id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SkorFormScreen(session: widget.session, formId: id)));
    if (mounted) _load(force: true);
  }

  void _openAdmin() => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => SkorFormsAdminScreen(session: widget.session, config: widget.config)),
  );

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final d = _data;
    final pad = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _topBar(
                context,
                c,
                'ARCON SCORE',
                actions: [
                  if (d?['can_manage'] == true)
                    TextButton.icon(
                      onPressed: _openAdmin,
                      style: TextButton.styleFrom(foregroundColor: c.ink),
                      icon: const Icon(Icons.insights_outlined, size: 18),
                      label: Text('Anketler', style: c.text(13.5, weight: FontWeight.w700)),
                    ),
                ],
              ),
              Expanded(
                child: SkeletonSwitcher(
                  loading: d == null && _error == null,
                  skeleton: const SkeletonList(count: 4, leading: false, thumbnail: true),
                  child: d == null
                      ? Center(child: Text(_error ?? '', style: c.text(14, color: c.muted)))
                      : RefreshIndicator(
                          color: c.ink,
                          onRefresh: () => _load(force: true),
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                            padding: EdgeInsets.fromLTRB(20, 6, 20, 24 + pad.bottom),
                            children: _body(c, d),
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

  List<Widget> _body(ArconMono c, Map<String, dynamic> d) {
    final pending = _maps(d['pending']);
    final answered = _maps(d['answered']);
    final fg = c.dark ? c.ink : c.bg;
    return [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: c.dark ? c.field : c.ink,
          borderRadius: BorderRadius.circular(20),
          border: c.dark ? Border.all(color: c.line) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trUpper('Anketler'), style: c.text(10.5, weight: FontWeight.w700, color: fg.withValues(alpha: 0.6), spacing: 1.2)),
            const SizedBox(height: 4),
            Text(
              pending.isEmpty ? 'Bekleyen anketin yok' : '${pending.length} anket seni bekliyor',
              style: c.text(23, weight: FontWeight.w800, color: fg, spacing: -0.5),
            ),
            const SizedBox(height: 6),
            Text(
              'Sana gönderilen anketler burada ve Arconnect’te görünür. Cevapların birkaç dakikanı alır.',
              style: c.text(13, color: fg.withValues(alpha: 0.75), height: 1.45),
            ),
          ],
        ),
      ),
      if (pending.isNotEmpty) ...[
        _sectionHead(c, 'Sana gönderilenler'),
        for (final f in pending) ...[_pendingTile(c, f), const SizedBox(height: 10)],
      ],
      _sectionHead(c, 'Aylık anket'),
      _aiDurumTile(c),
      if (answered.isNotEmpty) ...[
        _sectionHead(c, 'Cevapladıkların'),
        for (final f in answered)
          InkWell(
            onTap: () => _openForm(_i(f['id'])),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded, size: 20, color: c.ink),
                  const SizedBox(width: 12),
                  Expanded(child: Text('${f['title']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text(14.5, weight: FontWeight.w600))),
                  Text(_day(f['answered_at']), style: c.text(12, color: c.muted)),
                  Icon(Icons.chevron_right_rounded, color: c.faint),
                ],
              ),
            ),
          ),
      ],
    ];
  }

  Widget _pendingTile(ArconMono c, Map<String, dynamic> f) {
    final desc = '${f['description'] ?? ''}'.trim();
    final closes = f['closes_at'];
    return PressScale(
      child: Material(
        color: c.field,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openForm(_i(f['id'])),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(14)),
                  child: Icon(Icons.assignment_outlined, color: c.bg),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${f['title']}', style: c.text(15.5, weight: FontWeight.w800)),
                      if (desc.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text(12.5, color: c.muted)),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        [
                          '${_i(f['count'])} soru',
                          if (f['anonymous'] == true) 'Anonim',
                          if (closes != null && '$closes'.isNotEmpty) 'Son gün ${_day(closes)}',
                        ].join(' · '),
                        style: c.text(12, weight: FontWeight.w600, color: c.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.chevron_right_rounded, color: c.faint),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _aiDurumTile(ArconMono c) => PressScale(
    child: Material(
      color: c.field,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => SkorAiDurumScreen(session: widget.session, config: widget.config)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line)),
                child: Icon(Icons.star_outline_rounded, color: c.ink),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('AI-Durum Anketi', style: c.text(15.5, weight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text('Arcon AI kullanımını ve etkisini 1–5 arası puanla.', style: c.text(12.5, color: c.muted)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.faint),
            ],
          ),
        ),
      ),
    ),
  );
}

/* ============================== Anketi cevapla ============================== */

/// Tek anket (web arcon-skor_cevapla?id=): soru türleri single / multi / short / long / scale / date.
class SkorFormScreen extends StatefulWidget {
  const SkorFormScreen({super.key, required this.session, required this.formId});

  final SessionController session;
  final int formId;

  @override
  State<SkorFormScreen> createState() => _SkorFormScreenState();
}

class _SkorFormScreenState extends State<SkorFormScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  final Map<String, Object?> _answers = {};
  final Map<String, TextEditingController> _texts = {};
  bool _sending = false;
  bool _thanks = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final t in _texts.values) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final j = await widget.session.api.skorForm(widget.formId);
      if (mounted) setState(() => _data = j);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) setState(() => _error = e.message);
    }
  }

  List<Map<String, dynamic>> get _questions => _maps((_data?['form'] as Map?)?['questions']);

  bool _filled(Map<String, dynamic> q) {
    final v = _answers['${q['id']}'];
    if (v == null) return false;
    if (v is String) return v.trim().isNotEmpty;
    if (v is List) return v.isNotEmpty;
    return true;
  }

  Future<void> _submit() async {
    final missing = _questions.where((q) => q['required'] == true && !_filled(q)).toList();
    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('“${missing.first['title']}” sorusunu cevapla.')));
      return;
    }
    setState(() => _sending = true);
    try {
      final out = <String, Object?>{
        for (final e in _answers.entries)
          if (e.value != null && !(e.value is String && (e.value as String).trim().isEmpty)) e.key: e.value is String ? (e.value as String).trim() : e.value,
      };
      await widget.session.api.skorFormSubmit(widget.formId, out);
      HapticFeedback.mediumImpact();
      if (mounted) setState(() => _thanks = true);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    final d = _data;
    final form = (d?['form'] as Map?)?.cast<String, dynamic>();
    final state = _thanks ? 'thanks' : '${d?['state'] ?? ''}';
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _topBar(context, c, form != null ? '${form['title']}' : 'ARCON SCORE'),
            Expanded(
              child: SkeletonSwitcher(
                loading: d == null && _error == null,
                skeleton: const SkeletonList(count: 4, leading: false),
                child: d == null
                    ? Center(child: Text(_error ?? '', style: c.text(14, color: c.muted)))
                    : state == 'open'
                    ? _formView(c, form!)
                    : _stateView(c, state, form),
              ),
            ),
            if (d != null && state == 'open')
              Container(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 10 + pad.bottom),
                decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.line))),
                child: c.primaryButton('Gönder', busy: _sending, onPressed: _submit),
              ),
          ],
        ),
      ),
    );
  }

  Widget _stateView(ArconMono c, String state, Map<String, dynamic>? form) {
    final (icon, title, sub) = switch (state) {
      'thanks' => (Icons.check_circle_rounded, 'Teşekkürler!', 'Cevapların kaydedildi.'),
      'done' => (Icons.check_circle_rounded, 'Bu anketi cevapladın', 'Cevapların aşağıda.'),
      'closed' => (Icons.lock_outline_rounded, 'Bu anket kapandı', 'Artık cevap kabul edilmiyor.'),
      'not_target' => (Icons.block_rounded, 'Bu anket sana gönderilmemiş', ''),
      _ => (Icons.help_outline_rounded, 'Anket bulunamadı', 'Silinmiş ya da henüz yayınlanmamış olabilir.'),
    };
    final mine = (_data?['my_answers'] as Map?)?.cast<String, dynamic>();
    final pad = MediaQuery.paddingOf(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(20, 30, 20, 24 + pad.bottom),
      children: [
        Icon(icon, size: 46, color: c.ink),
        const SizedBox(height: 12),
        Center(child: Text(title, textAlign: TextAlign.center, style: c.text(18, weight: FontWeight.w800))),
        if (sub.isNotEmpty) ...[
          const SizedBox(height: 4),
          Center(child: Text(sub, textAlign: TextAlign.center, style: c.text(13.5, color: c.muted))),
        ],
        if (state == 'thanks') ...[
          const SizedBox(height: 24),
          c.primaryButton('Tamam', busy: false, onPressed: () => Navigator.of(context).maybePop()),
        ],
        if (state == 'done' && form != null && mine != null) ...[
          const SizedBox(height: 18),
          for (final q in _maps(form['questions']))
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${q['title']}', style: c.text(13.5, weight: FontWeight.w700, color: c.muted)),
                  const SizedBox(height: 6),
                  Text(_show(mine['${q['id']}']), style: c.text(15, weight: FontWeight.w600)),
                ],
              ),
            ),
        ],
      ],
    );
  }

  static String _show(Object? v) {
    if (v == null) return '—';
    if (v is List) return v.join(', ');
    final s = '$v';
    return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s) ? _day(s) : s;
  }

  Widget _formView(ArconMono c, Map<String, dynamic> form) {
    final desc = '${form['description'] ?? ''}'.trim();
    final qs = _questions;
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        if (desc.isNotEmpty) ...[Text(desc, style: c.text(14, color: c.muted, height: 1.45)), const SizedBox(height: 8)],
        Text(
          [if (form['anonymous'] == true) 'Cevapların anonim', '* zorunlu soru'].join(' · '),
          style: c.text(12, weight: FontWeight.w600, color: c.faint),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < qs.length; i++) ...[_question(c, i + 1, qs[i]), const SizedBox(height: 12)],
      ],
    );
  }

  Widget _question(ArconMono c, int n, Map<String, dynamic> q) {
    final id = '${q['id']}';
    final help = '${q['help'] ?? ''}'.trim();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: c.field,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _filled(q) ? c.ink.withValues(alpha: 0.35) : c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${q['title']}'),
                if (q['required'] == true) TextSpan(text: ' *', style: c.text(15, weight: FontWeight.w800, color: c.muted)),
              ],
            ),
            style: c.text(15, weight: FontWeight.w700, height: 1.4),
          ),
          if (help.isNotEmpty) ...[const SizedBox(height: 4), Text(help, style: c.text(12.5, color: c.muted))],
          const SizedBox(height: 10),
          switch ('${q['type']}') {
            'single' => _choices(c, id, q, multi: false),
            'multi' => _choices(c, id, q, multi: true),
            'scale' => _scale(c, id, q),
            'date' => _date(c, id),
            'long' => _text(c, id, long: true),
            _ => _text(c, id, long: false),
          },
        ],
      ),
    );
  }

  Widget _choices(ArconMono c, String id, Map<String, dynamic> q, {required bool multi}) {
    final opts = ((q['options'] as List?) ?? const []).map((e) => '$e').toList();
    final cur = _answers[id];
    return Column(
      children: [
        for (final o in opts)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                if (multi) {
                  final l = [...((cur as List?) ?? const [])];
                  l.contains(o) ? l.remove(o) : l.add(o);
                  // Sıra web gibi seçenek sırasında kalsın
                  _answers[id] = l.isEmpty ? null : [for (final x in opts) if (l.contains(x)) x];
                } else {
                  _answers[id] = cur == o && q['required'] != true ? null : o;
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Icon(
                    multi
                        ? ((cur as List?)?.contains(o) ?? false ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded)
                        : (cur == o ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
                    size: 22,
                    color: c.ink,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(o, style: c.text(14.5))),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _scale(ArconMono c, String id, Map<String, dynamic> q) {
    final min = _i(q['min'] ?? 1);
    final max = _i(q['max'] ?? 5);
    final cur = _answers[id];
    final minL = '${q['min_label'] ?? ''}';
    final maxL = '${q['max_label'] ?? ''}';
    return Column(
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            for (var v = min; v <= max; v++)
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _answers[id] = v);
                },
                child: AnimatedContainer(
                  duration: Motion.of(context, Motion.fast),
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: cur == v ? c.ink : c.bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: cur == v ? c.ink : c.line),
                  ),
                  child: Text('$v', style: c.text(15, weight: FontWeight.w800, color: cur == v ? c.bg : c.ink)),
                ),
              ),
          ],
        ),
        if (minL.isNotEmpty || maxL.isNotEmpty) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: Text(minL, style: c.text(11.5, color: c.faint))),
              Expanded(child: Text(maxL, textAlign: TextAlign.right, style: c.text(11.5, color: c.faint))),
            ],
          ),
        ],
      ],
    );
  }

  Widget _date(ArconMono c, String id) {
    final cur = _answers[id] as String?;
    return OutlinedButton.icon(
      onPressed: () async {
        final now = DateTime.now();
        final init = DateTime.tryParse(cur ?? '') ?? now;
        final d = await showDatePicker(context: context, initialDate: init, firstDate: DateTime(now.year - 5), lastDate: DateTime(now.year + 5));
        if (d == null) return;
        String two(int x) => x.toString().padLeft(2, '0');
        setState(() => _answers[id] = '${d.year}-${two(d.month)}-${two(d.day)}');
      },
      style: OutlinedButton.styleFrom(
        foregroundColor: c.ink,
        side: BorderSide(color: c.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: const Icon(Icons.event_outlined, size: 18),
      label: Text(cur == null ? 'Tarih seç' : _day(cur), style: c.text(14, weight: FontWeight.w700)),
    );
  }

  Widget _text(ArconMono c, String id, {required bool long}) {
    final ctl = _texts.putIfAbsent(id, TextEditingController.new);
    return TextField(
      controller: ctl,
      minLines: long ? 3 : 1,
      maxLines: long ? 8 : 1,
      maxLength: long ? 4000 : 300,
      style: c.text(14.5),
      cursorColor: c.ink,
      keyboardAppearance: c.dark ? Brightness.dark : Brightness.light,
      decoration: c.input(long ? 'Cevabın' : 'Kısa cevap', null).copyWith(counterText: ''),
      onChanged: (v) => setState(() => _answers[id] = v),
    );
  }
}

/* ============================== Yönetim: anketler ============================== */

/// Yetkililer (web arcon-skor_anketler): anket listesi, sonuçlar, kapat / kopyala / sil.
/// Yeni anket oluşturma ve soru düzenleme webde (sürükle-bırak editör).
class SkorFormsAdminScreen extends StatefulWidget {
  const SkorFormsAdminScreen({super.key, required this.session, required this.config});

  final SessionController session;
  final ArconAppConfig config;

  @override
  State<SkorFormsAdminScreen> createState() => _SkorFormsAdminScreenState();
}

class _SkorFormsAdminScreenState extends State<SkorFormsAdminScreen> {
  List<Map<String, dynamic>>? _forms;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final j = await widget.session.api.skorFormsAdmin();
      if (mounted) {
        setState(() {
          _forms = _maps(j['forms']);
          _error = null;
        });
      }
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _openWeb() => openWebFallback(
    context,
    session: widget.session,
    config: widget.config,
    title: 'ARCON SCORE · Anketler',
    path: 'arcon-skor_anketler',
    replace: false,
  );

  Future<void> _act(String action, Map<String, dynamic> f) async {
    final messenger = ScaffoldMessenger.of(context);
    if (action == 'delete' || action == 'close') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(action == 'delete' ? 'Anket silinsin mi?' : 'Anket kapatılsın mı?'),
          content: Text(
            action == 'delete' ? '“${f['title']}” ve tüm cevapları silinir. Geri alınamaz.' : '“${f['title']}” artık cevap kabul etmez.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action == 'delete' ? 'Sil' : 'Kapat')),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await widget.session.api.skorFormAction(action, _i(f['id']));
      messenger.showSnackBar(
        SnackBar(content: Text(switch (action) { 'delete' => 'Anket silindi', 'close' => 'Anket kapatıldı', _ => 'Taslak kopya oluşturuldu' })),
      );
      _load();
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  static String _status(String s) => switch (s) {
    'active' => 'Açık',
    'closed' => 'Kapalı',
    'draft' => 'Taslak',
    _ => s,
  };

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    final forms = _forms;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _topBar(
              context,
              c,
              'Anketler',
              actions: [
                TextButton.icon(
                  onPressed: _openWeb,
                  style: TextButton.styleFrom(foregroundColor: c.ink),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text('Yeni anket', style: c.text(13.5, weight: FontWeight.w700)),
                ),
              ],
            ),
            Expanded(
              child: SkeletonSwitcher(
                loading: forms == null && _error == null,
                skeleton: const SkeletonList(count: 6, leading: false),
                child: forms == null
                    ? Center(child: Text(_error ?? '', style: c.text(14, color: c.muted)))
                    : RefreshIndicator(
                        color: c.ink,
                        onRefresh: _load,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                          padding: EdgeInsets.fromLTRB(20, 6, 20, 24 + pad.bottom),
                          children: [
                            Text(
                              'Sonuçları buradan izle. Anket oluşturma ve soruları düzenleme webdeki editörde.',
                              style: c.text(13, color: c.muted, height: 1.45),
                            ),
                            const SizedBox(height: 10),
                            if (forms.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 40),
                                child: Center(child: Text('Henüz anket yok', style: c.text(14, color: c.muted))),
                              ),
                            for (final f in forms) _row(c, f),
                          ],
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(ArconMono c, Map<String, dynamic> f) {
    final status = '${f['status']}';
    final target = _i(f['target']);
    final resp = _i(f['responses']);
    return InkWell(
      onTap: () => status == 'draft'
          ? _openWeb()
          : Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => SkorFormResultsScreen(session: widget.session, formId: _i(f['id']))),
            ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: status == 'active' ? c.ink : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: status == 'active' ? c.ink : c.line),
                        ),
                        child: Text(
                          trUpper(_status(status)),
                          style: c.text(9.5, weight: FontWeight.w800, color: status == 'active' ? c.bg : c.muted, spacing: 0.6),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(_day(f['published_at'] ?? f['created_at']), style: c.text(11.5, color: c.muted)),
                      if (f['anonymous'] == true) Text(' · Anonim', style: c.text(11.5, color: c.muted)),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text('${f['title']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text(15, weight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  if (status != 'draft')
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: target > 0 ? (resp / target).clamp(0, 1).toDouble() : 0,
                              minHeight: 4,
                              color: c.ink,
                              backgroundColor: c.line,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text('$resp/$target yanıt', style: c.text(12, weight: FontWeight.w600, color: c.muted)),
                      ],
                    ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded, color: c.muted),
              onSelected: (a) => a == 'edit' ? _openWeb() : _act(a, f),
              itemBuilder: (_) => [
                if (status == 'draft') const PopupMenuItem(value: 'edit', child: Text('Webde düzenle')),
                if (status == 'active') const PopupMenuItem(value: 'close', child: Text('Kapat')),
                const PopupMenuItem(value: 'duplicate', child: Text('Kopyala')),
                const PopupMenuItem(value: 'delete', child: Text('Sil')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/* ============================== Yönetim: sonuçlar ============================== */

/// Soru soru özet (Google Form "Yanıtlar" sekmesi gibi): seçenek çubukları, ölçek ortalaması, metin cevaplar.
class SkorFormResultsScreen extends StatefulWidget {
  const SkorFormResultsScreen({super.key, required this.session, required this.formId});

  final SessionController session;
  final int formId;

  @override
  State<SkorFormResultsScreen> createState() => _SkorFormResultsScreenState();
}

class _SkorFormResultsScreenState extends State<SkorFormResultsScreen> {
  Map<String, dynamic>? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final j = await widget.session.api.skorFormResults(widget.formId);
      if (mounted) setState(() => _data = j);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    final d = _data;
    final form = (d?['form'] as Map?)?.cast<String, dynamic>();
    final res = (d?['results'] as Map?)?.cast<String, dynamic>();
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _topBar(context, c, form != null ? '${form['title']}' : 'Sonuçlar'),
            Expanded(
              child: SkeletonSwitcher(
                loading: d == null && _error == null,
                skeleton: const SkeletonList(count: 4, leading: false),
                child: res == null
                    ? Center(child: Text(_error ?? '', style: c.text(14, color: c.muted)))
                    : RefreshIndicator(
                        color: c.ink,
                        onRefresh: _load,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                          padding: EdgeInsets.fromLTRB(20, 6, 20, 24 + pad.bottom),
                          children: [
                            Text(
                              '${_i(res['total'])}',
                              style: c.text(34, weight: FontWeight.w800, spacing: -1),
                            ),
                            Text(
                              '${_i(res['target'])} kişiden yanıt${form?['anonymous'] == true ? ' · anonim' : ''}',
                              style: c.text(13, color: c.muted),
                            ),
                            const SizedBox(height: 14),
                            for (final q in _maps(res['questions'])) ...[_q(c, q), const SizedBox(height: 12)],
                            Text(
                              'Kişi kişi cevaplar ve Excel (CSV) çıktısı webdeki Anketler panelinde.',
                              textAlign: TextAlign.center,
                              style: c.text(12, color: c.faint),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _q(ArconMono c, Map<String, dynamic> q) {
    final type = '${q['type']}';
    final answered = _i(q['answered']);
    final rows = _maps(q['counts'] ?? q['dist']);
    final maxN = rows.fold<int>(0, (m, r) => _i(r['n']) > m ? _i(r['n']) : m);
    final texts = _maps(q['texts']);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${q['title']}', style: c.text(14.5, weight: FontWeight.w700, height: 1.35)),
          const SizedBox(height: 2),
          Text(
            [
              '$answered yanıt',
              if (type == 'scale' && q['avg'] != null) 'ortalama ${(q['avg'] as num).toStringAsFixed(2)} / ${q['max']}',
            ].join(' · '),
            style: c.text(12, color: c.muted),
          ),
          const SizedBox(height: 10),
          if (rows.isNotEmpty)
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: type == 'scale' ? 28 : 110,
                      child: Text('${r['label']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text(12.5, weight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: maxN > 0 ? _i(r['n']) / maxN : 0,
                          minHeight: 10,
                          color: c.ink,
                          backgroundColor: c.line,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 28,
                      child: Text('${_i(r['n'])}', textAlign: TextAlign.right, style: c.text(12.5, weight: FontWeight.w700)),
                    ),
                  ],
                ),
              )
          else if (texts.isEmpty)
            Text('Henüz yanıt yok', style: c.text(13, color: c.faint))
          else
            for (final t in texts.take(30))
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.line)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(type == 'date' ? _day(t['text']) : '${t['text']}', style: c.text(13.5, height: 1.4)),
                    if ('${t['who'] ?? ''}'.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text('${t['who']}', style: c.text(11.5, weight: FontWeight.w600, color: c.muted)),
                    ],
                  ],
                ),
              ),
          if (texts.length > 30) Text('+${texts.length - 30} yanıt daha (webde)', style: c.text(12, color: c.muted)),
        ],
      ),
    );
  }
}
