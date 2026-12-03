import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../auth/session_controller.dart';
import '../i18n/i18n.dart';
import '../ui/mono.dart';
import '../ui/skeleton.dart';
import 'admin_screens.dart' show AdminLogsScreen, LogDetailScreen;
import 'panel_common.dart';

/// Log Uyarıları — webdeki `log-uyarilari.php` (api/v1/admin?view=logwatch).
class LogAlertsScreen extends StatefulWidget {
  const LogAlertsScreen({super.key, required this.session});
  final SessionController session;

  @override
  State<LogAlertsScreen> createState() => _LogAlertsScreenState();
}

class _LogAlertsScreenState extends State<LogAlertsScreen> {
  static const _api = 'api/v1/admin';

  Map<String, dynamic>? _d;
  String? _error;
  bool _scanning = false;
  bool _savingTimes = false;
  late List<({TimeOfDay t, bool on})> _times = [
    (t: const TimeOfDay(hour: 14, minute: 0), on: true),
    (t: const TimeOfDay(hour: 17, minute: 0), on: true),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _maps(Object? v) => [
        for (final e in ((v as List?) ?? const []).whereType<Map>()) e.cast<String, dynamic>(),
      ];

  TimeOfDay _parseTime(String raw) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
    if (m == null) return const TimeOfDay(hour: 14, minute: 0);
    return TimeOfDay(hour: int.parse(m.group(1)!).clamp(0, 23), minute: int.parse(m.group(2)!).clamp(0, 59));
  }

  String _fmtTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _kindLabel(Map<String, dynamic> a) {
    final kind = ps(a['kind']);
    return switch (kind) {
      'module_error' => tx('Modül hatası'),
      'weird_answer' => tx('Garip cevap'),
      _ => ps(a['kind_label']).isEmpty ? kind : tx(ps(a['kind_label'])),
    };
  }

  Future<void> _load() async {
    try {
      final j = await widget.session.api.webCall(_api, query: {'view': 'logwatch'});
      if (!mounted) return;
      final times = _maps(j['times']);
      setState(() {
        _d = j;
        _error = ps(j['error']).isEmpty ? null : ps(j['error']);
        _times = [
          for (var i = 0; i < 2; i++)
            i < times.length
                ? (t: _parseTime(ps(times[i]['t'])), on: times[i]['on'] == true)
                : (t: TimeOfDay(hour: i == 0 ? 14 : 17, minute: 0), on: true),
        ];
      });
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _scan() async {
    setState(() => _scanning = true);
    try {
      final r = await widget.session.api.webCall(
        _api,
        jsonBody: {'action': 'logwatch_scan'},
        timeout: const Duration(minutes: 3),
      );
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      final n = pi(r['new']);
      pToast(
        context,
        n > 0 ? tx('Tarama bitti. {0} yeni durum yazıldı.', [n]) : tx('Tarama bitti. Yeni bir garip durum yok.'),
      );
      await _load();
    } on ArconApiException catch (e) {
      if (mounted) pToast(context, e.message);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _saveTimes() async {
    setState(() => _savingTimes = true);
    try {
      final r = await widget.session.api.webCall(_api, jsonBody: {
        'action': 'logwatch_times',
        'times': [
          for (final x in _times) {'t': _fmtTime(x.t), 'on': x.on},
        ],
      });
      HapticFeedback.selectionClick();
      if (!mounted) return;
      pToast(context, ps(r['message']).isEmpty ? tx('Tarama saatleri kaydedildi.') : tx(ps(r['message'])));
      await _load();
    } on ArconApiException catch (e) {
      if (mounted) pToast(context, e.message);
    } finally {
      if (mounted) setState(() => _savingTimes = false);
    }
  }

  Future<void> _ack(int id) async {
    try {
      final r = await widget.session.api.webCall(_api, jsonBody: {'action': 'logwatch_ack', 'id': id});
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      pToast(context, ps(r['message']).isEmpty ? tx('Uyarı kapatıldı.') : tx(ps(r['message'])));
      await _load();
    } on ArconApiException catch (e) {
      if (mounted) pToast(context, e.message);
    }
  }

  Future<void> _pickTime(int i) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _times[i].t,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _times = [
        for (var j = 0; j < _times.length; j++) j == i ? (t: picked, on: _times[j].on) : _times[j],
      ];
    });
  }

  void _openChat(String path) {
    if (path.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => LogDetailScreen(session: widget.session, path: path)),
    );
  }

  void _openLogs() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => AdminLogsScreen(session: widget.session)),
    );
  }

  Widget _pill(ArconMono c, String text, String state) {
    final dot = switch (state) {
      'ok' => const Color(0xFF16A34A),
      'bad' => const Color(0xFFDC2626),
      _ => const Color(0xFFF59E0B),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: c.field,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: c.text(12, weight: FontWeight.w600, color: c.muted))),
        ],
      ),
    );
  }

  Widget _kpi(ArconMono c, String label, int n, {bool alert = false}) => Expanded(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: c.field,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trUpper(label), style: c.text(11, weight: FontWeight.w700, color: c.muted, spacing: 0.6)),
              const SizedBox(height: 4),
              Text(
                '$n',
                style: c.text(26, weight: FontWeight.w800, color: alert ? const Color(0xFFDC2626) : c.ink),
              ),
            ],
          ),
        ),
      );

  Widget _tag(ArconMono c, String label, {bool warn = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: warn
              ? (c.dark ? const Color(0xFF7F1D1D) : const Color(0xFFFEE2E2))
              : (c.dark ? const Color(0xFF78350F) : const Color(0xFFFEF3C7)),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: c.text(
            11,
            weight: FontWeight.w700,
            color: warn
                ? (c.dark ? const Color(0xFFFECACA) : const Color(0xFF991B1B))
                : (c.dark ? const Color(0xFFFDE68A) : const Color(0xFF92400E)),
          ),
        ),
      );

  Widget _alertCard(ArconMono c, Map<String, dynamic> a, {required bool open}) {
    final user = ps(a['user']).isEmpty ? ps(a['ip']) : ps(a['user']);
    final chat = ps(a['chat_path']);
    final severity = ps(a['severity']);
    return panelCard(
      c,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _tag(c, _kindLabel(a), warn: severity == 'uyari' || severity == 'error'),
              const Spacer(),
              Text(pDate(ps(a['at'])), style: c.text(11.5, color: c.muted)),
            ],
          ),
          if (user.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(user, style: c.text(13.5, weight: FontWeight.w700)),
          ],
          if (ps(a['title']).isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(ps(a['title']), style: c.text(14, weight: FontWeight.w700, height: 1.3)),
          ],
          if (ps(a['detail']).isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(ps(a['detail']), style: c.text(13, color: c.muted, height: 1.4)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (chat.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => _openChat(chat),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.ink,
                    side: BorderSide(color: c.line),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.forum_outlined, size: 16),
                  label: Text(tx('Sohbeti aç'), style: c.text(12.5, weight: FontWeight.w700)),
                ),
              if (open)
                FilledButton(
                  onPressed: () => _ack(pi(a['id'])),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.ink,
                    foregroundColor: c.bg,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  child: Text(tx('Gördüm'), style: c.text(12.5, weight: FontWeight.w700, color: c.bg)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _body(ArconMono c) {
    final open = _maps(_d!['open']);
    final closed = _maps(_d!['closed']);
    final email = ps(_d!['email']);
    final last = pDate(ps(_d!['last_scan']));
    final timesOn = [for (final x in _times) if (x.on) _fmtTime(x.t)];
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
      padding: EdgeInsets.fromLTRB(20, 4, 20, 28 + MediaQuery.paddingOf(context).bottom),
      children: [
        Text(
          tx('Modül hata verince veya yapay zekâ garip cevap yazınca burada durur ve mail gider'),
          style: c.text(13.5, color: c.muted, height: 1.45),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _pill(
              c,
              open.isEmpty ? tx('Açık uyarı yok') : tx('{0} açık uyarı', [open.length]),
              open.isEmpty ? 'ok' : 'bad',
            ),
            if (email.isNotEmpty) _pill(c, tx('E-posta: {0}', [email]), 'ok'),
            _pill(
              c,
              timesOn.isEmpty ? tx('Tarama saatleri kapalı') : timesOn.join(', '),
              timesOn.isEmpty ? 'warn' : 'ok',
            ),
            _pill(c, last.isEmpty ? tx('Son tarama: henüz yok') : tx('Son tarama: {0}', [last]), last.isEmpty ? 'warn' : 'ok'),
          ],
        ),
        panelSection(c, tx('Tarama saatleri')),
        for (var i = 0; i < _times.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: () => _pickTime(i),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.ink,
                    side: BorderSide(color: c.line),
                    minimumSize: const Size(88, 40),
                  ),
                  child: Text(_fmtTime(_times[i].t), style: c.text(14, weight: FontWeight.w700)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: panelSwitch(
                    c,
                    tx('Açık'),
                    _times[i].on,
                    (v) => setState(() {
                      _times = [
                        for (var j = 0; j < _times.length; j++)
                          j == i ? (t: _times[j].t, on: v) : _times[j],
                      ];
                    }),
                  ),
                ),
              ],
            ),
          ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _savingTimes ? null : _saveTimes,
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.ink,
                  side: BorderSide(color: c.line),
                  minimumSize: const Size.fromHeight(44),
                ),
                child: _savingTimes
                    ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.ink))
                    : Text(tx('Kaydet'), style: c.text(13.5, weight: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: _scanning ? null : _scan,
                style: FilledButton.styleFrom(
                  backgroundColor: c.ink,
                  foregroundColor: c.bg,
                  minimumSize: const Size.fromHeight(44),
                ),
                child: _scanning
                    ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.bg))
                    : Text(tx('Şimdi tara'), style: c.text(13.5, weight: FontWeight.w700, color: c.bg)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: _openLogs,
          icon: Icon(Icons.receipt_long_outlined, size: 18, color: c.ink),
          label: Text(tx('Loglar'), style: c.text(13.5, weight: FontWeight.w700)),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _kpi(c, tx('Açık'), open.length, alert: open.isNotEmpty),
            const SizedBox(width: 10),
            _kpi(c, tx('Kapatılan'), closed.length),
          ],
        ),
        panelSection(c, tx('Açık uyarılar')),
        if (open.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(tx('Şu an garip bir durum yok.'), textAlign: TextAlign.center, style: c.text(14, color: c.muted)),
          )
        else
          for (final a in open) _alertCard(c, a, open: true),
        if (closed.isNotEmpty) ...[
          panelSection(c, tx('Kapatılanlar')),
          for (final a in closed) _alertCard(c, a, open: false),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    return PanelPage(
      title: tx('Log Uyarıları'),
      actions: [
        IconButton(
          tooltip: tx('Şimdi tara'),
          onPressed: _scanning ? null : _scan,
          icon: _scanning
              ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.ink))
              : Icon(Icons.radar_rounded, color: c.ink),
        ),
      ],
      body: _d == null
          ? (_error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!, textAlign: TextAlign.center, style: c.text(14, color: c.muted)),
                  ),
                )
              : const SkeletonList(count: 8, leading: false))
          : RefreshIndicator(
              color: c.ink,
              onRefresh: _load,
              child: _error != null && _maps(_d!['open']).isEmpty && _maps(_d!['closed']).isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        const SizedBox(height: 80),
                        Center(child: Text(_error!, style: c.text(14, color: c.muted))),
                      ],
                    )
                  : _body(c),
            ),
    );
  }
}
