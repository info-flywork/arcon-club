import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../auth/session_controller.dart';
import '../../config.dart';
import '../mono.dart';
import 'club_common.dart';
import '../../i18n/i18n.dart';

/// Bildirimler — webdeki bildirimler.php'nin aynısı (api/v1/notifications): asistan, anket, haber, Academy, yönetim.
/// Okundu durumu web ile ortak. Dokununca okundu sayılır ve ilgili sayfa açılır; sola kaydırınca kaldırılır,
/// basılı tutunca okundu/okunmadı ve kaldır seçenekleri.
class ClubNotificationsScreen extends StatefulWidget {
  const ClubNotificationsScreen({super.key, required this.session, required this.config});

  final SessionController session;
  final ArconAppConfig config;

  @override
  State<ClubNotificationsScreen> createState() => _ClubNotificationsScreenState();
}

class _ClubNotificationsScreenState extends State<ClubNotificationsScreen> {
  List<ArconNotification>? _items;
  String? _error;
  bool _onlyUnread = false;
  bool _busy = false;

  ArconApi get _api => widget.session.api;
  int get _unread => (_items ?? const []).where((n) => !n.read).length;

  // Sunucunun gönderdiği grup adları (Türkçe veri); ekranda tx ile çevrilir
  static const _groups = ['Bugün', 'Dün', 'Bu hafta', 'Daha eski'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await _api.notifications();
      if (mounted) {
        setState(() {
          _items = d.items;
          _error = null;
        });
      }
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _setRead(String key, bool read) => setState(() {
        _items = [for (final n in _items ?? const <ArconNotification>[]) n.key == key ? n.copyWith(read: read) : n];
      });

  Future<void> _act(String action, {String? key}) async {
    try {
      await _api.notificationAction(action, key: key);
    } on ArconApiException catch (e) {
      if (mounted) clubToast(context, e.message, error: true);
      await _load(); // sunucudaki doğru duruma dön
    }
  }

  Future<void> _open(ArconNotification n) async {
    if (!n.read) {
      _setRead(n.key, true);
      _act('read', key: n.key);
    }
    if (n.path.isEmpty) return;
    await clubOpen(context, session: widget.session, config: widget.config, path: n.path, title: n.title);
    if (mounted) _load(); // açılan sayfada başka bildirim de okunmuş olabilir
  }

  Future<void> _readAll() async {
    if (_busy || _unread == 0) return;
    setState(() {
      _busy = true;
      _items = [for (final n in _items ?? const <ArconNotification>[]) n.copyWith(read: true)];
    });
    await _act('readall');
    if (mounted) setState(() => _busy = false);
  }

  void _dismiss(ArconNotification n) {
    setState(() => _items = [for (final x in _items ?? const <ArconNotification>[]) if (x.key != n.key) x]);
    _act('dismiss', key: n.key);
  }

  Future<void> _menu(ArconNotification n) async {
    HapticFeedback.selectionClick();
    final c = ArconMono.of(context);
    final choice = await showClubSheet<String>(
      context,
      title: n.title,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Icon(n.read ? Iconsax.sms_notification_copy : Iconsax.tick_circle_copy, color: c.ink),
            title: Text(n.read ? tx('Okunmadı işaretle') : tx('Okundu işaretle'), style: c.text(15, weight: FontWeight.w600)),
            onTap: () => Navigator.pop(ctx, n.read ? 'unread' : 'read'),
          ),
          ListTile(
            leading: Icon(Iconsax.trash_copy, color: c.danger),
            title: Text(tx('Bildirimi kaldır'), style: c.text(15, weight: FontWeight.w600, color: c.danger)),
            onTap: () => Navigator.pop(ctx, 'dismiss'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'dismiss') {
      _dismiss(n);
    } else {
      _setRead(n.key, choice == 'read');
      _act(choice, key: n.key);
    }
  }

  static IconData _catIcon(String cat) => switch (cat) {
        'asistan' => Iconsax.magic_star_copy,
        'anket' => Iconsax.status_up_copy,
        'haber' => Iconsax.document_text_copy,
        'academy' => Iconsax.teacher_copy,
        'yonetim' => Iconsax.message_edit_copy,
        _ => Iconsax.notification_copy,
      };

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    final items = (_items ?? const <ArconNotification>[]).where((n) => !_onlyUnread || !n.read).toList();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: tx('Geri'),
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.arrow_back_rounded, color: c.ink),
                    ),
                    Expanded(child: Text(tx('Bildirimler'), style: c.text(19, weight: FontWeight.w800, spacing: 0.4))),
                    if (_unread > 0)
                      TextButton(
                        onPressed: _busy ? null : _readAll,
                        child: Text(tx('Tümünü okundu işaretle'), style: c.text(13, weight: FontWeight.w600, color: c.ink)),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Row(
                  children: [
                    _tab(c, tx('Tümü'), !_onlyUnread, () => setState(() => _onlyUnread = false)),
                    const SizedBox(width: 8),
                    _tab(c, _unread > 0 ? tx('Okunmamış ({0})', [_unread]) : tx('Okunmamış'), _onlyUnread, () => setState(() => _onlyUnread = true)),
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  color: c.ink,
                  backgroundColor: c.bg,
                  onRefresh: _load,
                  child: _items == null && _error == null
                      ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                      : ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(20, 6, 20, pad.bottom + 28),
                          children: [
                            if (_error != null && _items == null)
                              _empty(c, Iconsax.wifi_square_copy, tx('Bildirimler alınamadı'), _error!)
                            else if (items.isEmpty)
                              _onlyUnread
                                  ? _empty(c, Iconsax.tick_circle_copy, tx('Hepsini okudun'), tx('Okunmamış bildirimin yok.'))
                                  : _empty(c, Iconsax.notification_copy, tx('Bildirim yok'), tx('Yeni anket, haber ve asistan işleri burada görünür.'))
                            else
                              for (final g in _groups)
                                if (items.any((n) => n.group == g || (g == 'Daha eski' && !_groups.contains(n.group)))) ...[
                                  Padding(
                                    padding: const EdgeInsets.only(top: 14, bottom: 10),
                                    child: ClubSectionTitle(tx(g)),
                                  ),
                                  for (final n in items.where((n) => n.group == g || (g == 'Daha eski' && !_groups.contains(n.group))))
                                    Padding(padding: const EdgeInsets.only(bottom: 10), child: _tile(c, n)),
                                ],
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(ArconMono c, String label, bool on, VoidCallback onTap) => Material(
        color: on ? c.ink : c.field,
        shape: StadiumBorder(side: BorderSide(color: on ? c.ink : c.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(label, style: c.text(13, weight: FontWeight.w600, color: on ? c.bg : c.ink)),
          ),
        ),
      );

  Widget _tile(ArconMono c, ArconNotification n) {
    final meta = [if (n.kicker.isNotEmpty) n.kicker else n.catLabel, if (n.when.isNotEmpty) n.when].join(' · ');
    return Dismissible(
      key: ValueKey(n.key),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 22),
        decoration: BoxDecoration(color: c.danger, borderRadius: BorderRadius.circular(18)),
        child: const Icon(Iconsax.trash_copy, color: Colors.white),
      ),
      onDismissed: (_) => _dismiss(n),
      child: Material(
        color: n.read ? c.bg : c.field,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _open(n),
          onLongPress: () => _menu(n),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClubIconBox(_catIcon(n.cat), size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(11.5, weight: FontWeight.w600, color: c.muted, spacing: 0.3)),
                      const SizedBox(height: 3),
                      Text(n.title, style: c.text(15, weight: n.read ? FontWeight.w600 : FontWeight.w800, color: c.ink, height: 1.25)),
                      if (n.text.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(n.text, maxLines: 3, overflow: TextOverflow.ellipsis, style: c.text(13, color: c.muted, height: 1.35)),
                      ],
                      if (n.cta.isNotEmpty && n.path.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text('${n.cta} →', style: c.text(13, weight: FontWeight.w700, color: c.ink)),
                      ],
                    ],
                  ),
                ),
                if (!n.read)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 4),
                    child: Semantics(
                      label: tx('Okunmadı'),
                      child: Container(width: 9, height: 9, decoration: BoxDecoration(color: c.ink, shape: BoxShape.circle)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _empty(ArconMono c, IconData icon, String title, String text) => Padding(
        padding: const EdgeInsets.only(top: 80),
        child: Column(
          children: [
            Icon(icon, size: 44, color: c.faint),
            const SizedBox(height: 14),
            Text(title, style: c.text(17, weight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(text, textAlign: TextAlign.center, style: c.text(13.5, color: c.muted, height: 1.4)),
          ],
        ),
      );
}
