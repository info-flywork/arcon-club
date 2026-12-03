import 'dart:async';

import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../auth/session_controller.dart';
import '../../config.dart';
import '../../i18n/i18n.dart';
import '../home_screen.dart' show WebModuleIcon;
import '../mono.dart';
import '../skeleton.dart';
import 'club_common.dart';
import 'club_home_v2.dart';
import 'club_notifications.dart';

/// Yerli ana sayfa — webdeki Dashboard'un (dashboard.php) karşılığı:
/// selamlama, durum kartları, ürün kartları, yönetici özeti ve AI modülleri.
/// `/api/v1/dashboard` yoksa (eski sunucu) ürün kartları modül listesinden kurulur.
class ClubDashboard extends StatefulWidget {
  const ClubDashboard({
    super.key,
    required this.session,
    required this.config,
    required this.onOpenModules,
    required this.onOpenProfile,
  });

  final SessionController session;
  final ArconAppConfig config;
  final VoidCallback onOpenModules;
  final VoidCallback onOpenProfile;

  @override
  State<ClubDashboard> createState() => ClubDashboardState();

  /// Son yüklenen ana sayfa (bellekte). Dil değişince ekran baştan kurulur; diskteki önbellek gelene kadar
  /// boş veriyle eski düzen (ürün ızgarası) bir an görünüyordu. Bununla ilk karede doğru düzen gelir,
  /// yeni dildeki veri arkasından yüklenir. Çıkışta silinir (başka hesap görmesin).
  static DashboardData? _last;

  static void forget() => _last = null;

  /// Dil değişiminde yeni dilde önceden çekilen veri (ekran iskeletsiz açılsın).
  static void prime(DashboardData d) => _last = d;
}

class ClubDashboardState extends State<ClubDashboard> {
  DashboardData? _data = ClubDashboard._last;
  late bool _loading = ClubDashboard._last == null;

  /// Zildeki okunmamış bildirim sayısı (webdeki bildirim merkeziyle aynı)
  int _unreadNotifs = 0;

  Future<void> _loadUnread() async {
    try {
      final n = await widget.session.api.unreadNotifications();
      if (mounted) setState(() => _unreadNotifs = n);
    } catch (_) {
      // zil sayısı alınamazsa ana sayfa yine açılır
    }
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ClubNotificationsScreen(
          session: widget.session,
          config: widget.config,
        ),
      ),
    );
    if (mounted) _loadUnread();
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// Önce önbellekteki son ana sayfa (anında), sonra tazelik süresi dolduysa sunucu.
  Future<void> _start() async {
    final cached = await widget.session.api.cachedDashboard();
    if (cached != null && mounted) {
      setState(() {
        _data = ClubDashboard._last = cached;
        _loading = false;
      });
    }
    await Future.wait([load(), _loadUnread()]);
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> load({bool force = false}) async {
    try {
      final d = await widget.session.api.dashboard(force: force);
      ClubDashboard._last = d;
      if (mounted) setState(() => _data = d);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    await Future.wait([
      load(force: true),
      _loadUnread(),
      widget.session.refreshModules(force: true).catchError((_) {}),
    ]);
  }

  void _open({String? key, String? path, String? title}) {
    if (key == 'ai_hub') {
      widget.onOpenModules();
      return;
    }
    clubOpen(
      context,
      session: widget.session,
      config: widget.config,
      key: key,
      path: path,
      title: title,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final user = widget.session.user;
    final ai = widget.session.modules
        .where((m) => m.group == 'ai_modules')
        .toList();
    final admin = _data?.admin;
    final pad = MediaQuery.paddingOf(context);
    // Yeni ana sayfa (önizleme kullanıcıları): duyuru kartları ve ürün ızgarası yerine slider + "Tüm modüller"
    final home = _data?.home;
    final v2 = home != null && home.products.isNotEmpty;

    return RefreshIndicator(
      color: c.ink,
      backgroundColor: c.bg,
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, pad.top + 10, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ArconClubMark(c: c, color: c.ink),
                      const Spacer(),
                      // ARCON SEARCH yetkisi varsa üstte arama
                      if (widget.session.modules.any(
                        (m) => m.key == 'search',
                      )) ...[
                        Material(
                          color: c.field,
                          shape: CircleBorder(side: BorderSide(color: c.line)),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => _open(key: 'search'),
                            child: SizedBox(
                              width: 38,
                              height: 38,
                              child: Icon(
                                Icons.search_rounded,
                                size: 20,
                                color: c.ink,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      // Bildirimler (okunmamış sayısıyla) — arama ile profil arasında
                      Semantics(
                        button: true,
                        label: _unreadNotifs > 0
                            ? tx('Bildirimler, {0} okunmamış', [_unreadNotifs])
                            : tx('Bildirimler'),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Material(
                              color: c.field,
                              shape: CircleBorder(
                                side: BorderSide(color: c.line),
                              ),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: _openNotifications,
                                child: SizedBox(
                                  width: 38,
                                  height: 38,
                                  child: Icon(
                                    Iconsax.notification_copy,
                                    size: 20,
                                    color: c.ink,
                                  ),
                                ),
                              ),
                            ),
                            if (_unreadNotifs > 0)
                              Positioned(
                                right: -3,
                                top: -3,
                                child: IgnorePointer(
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minWidth: 18,
                                    ),
                                    height: 18,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE5332A),
                                      borderRadius: BorderRadius.circular(9),
                                      border: Border.all(color: c.bg, width: 2),
                                    ),
                                    child: Text(
                                      _unreadNotifs > 9
                                          ? '9+'
                                          : '$_unreadNotifs',
                                      style: c.text(
                                        10,
                                        weight: FontWeight.w800,
                                        color: Colors.white,
                                        height: 1,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: widget.onOpenProfile,
                        child: ClubAvatar(user: user, size: 38),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_greeting()} ${user?.username ?? ''}'.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: c.text(16, weight: FontWeight.w600, color: c.ink),
                  ),
                ],
              ),
            ),
          ),
          if (v2) ...[
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            SliverToBoxAdapter(
              child: ClubHomeSlider(
                products: home.products,
                onOpen: (k) => _open(key: k),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 30, 20, 0),
              sliver: SliverToBoxAdapter(
                child: ClubHomeBento(
                  products: home.products,
                  order: home.order,
                  onOpen: (k) => _open(key: k),
                ),
              ),
            ),
          ] else if (_loading || _data == null || home == null) ...[
            // Yeni ana sayfa verisi gelene kadar onun iskeleti (eski düzen — duyuru kutusu + ürün ızgarası —
            // mobilde hiç gösterilmez; sunucu yeni ana sayfayı herkese gönderir)
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            SliverToBoxAdapter(
              child: Shimmer(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SkeletonBox(
                        width: double.infinity,
                        height: 360,
                        radius: 22,
                      ),
                      const SizedBox(height: 30),
                      const SkeletonBox(width: 220, height: 22, radius: 6),
                      const SizedBox(height: 16),
                      Row(
                        children: const [
                          Expanded(
                            child: SkeletonBox(
                              width: double.infinity,
                              height: 150,
                              radius: 18,
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: SkeletonBox(
                              width: double.infinity,
                              height: 150,
                              radius: 18,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ] else
            // Yeni ana sayfa geldi ama kişiye açık ürün yok
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 40, 20, 0),
              sliver: SliverToBoxAdapter(
                child: Text(
                  tx(
                    'Sana açık bir ürün henüz yok. Modüllerine “Modüller” sekmesinden ulaşabilirsin.',
                  ),
                  textAlign: TextAlign.center,
                  style: c.text(14, color: c.muted),
                ),
              ),
            ),
          if (ai.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
              sliver: SliverToBoxAdapter(
                child: ClubSectionTitle(
                  tx('AI Modüllerim'),
                  action: tx('Tümü'),
                  onAction: widget.onOpenModules,
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 112,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: ai.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, i) => _aiTile(c, ai[i]),
                ),
              ),
            ),
          ],
          if (admin != null) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
              sliver: SliverToBoxAdapter(
                child: ClubSectionTitle(tx('Yönetim')),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(child: _adminPanel(c, admin)),
            ),
          ],
          SliverToBoxAdapter(child: SizedBox(height: 28 + pad.bottom)),
        ],
      ),
    );
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 6) return tx('İyi geceler,');
    if (h < 12) return tx('Günaydın,');
    if (h < 18) return tx('İyi günler,');
    return tx('İyi akşamlar,');
  }

  Widget _aiTile(ArconMono c, ArconModule m) {
    return SizedBox(
      width: 96,
      child: ClubCard(
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
        onTap: () => _open(key: m.key),
        child: Column(
          children: [
            WebModuleIcon(module: m),
            const SizedBox(height: 8),
            Text(
              m.title,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: c.text(11, weight: FontWeight.w600, height: 1.2),
            ),
          ],
        ),
      ),
    );
  }

  Widget _adminPanel(ArconMono c, DashboardAdmin a) {
    final activePct = a.users > 0
        ? (a.activeUsers7d / a.users).clamp(0.0, 1.0)
        : 0.0;
    Widget stat(String label, String value, String hint, String path) =>
        Expanded(
          child: ClubCard(
            padding: const EdgeInsets.all(14),
            onTap: () => _open(path: path, title: label),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trUpper(label),
                  style: c.text(
                    10,
                    weight: FontWeight.w700,
                    color: c.muted,
                    spacing: 1,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  value,
                  style: c.text(
                    24,
                    weight: FontWeight.w800,
                    height: 1.1,
                    spacing: -0.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: c.text(11, color: c.faint),
                ),
              ],
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            stat(
              tx('Kullanıcılar'),
              _n(a.users),
              tx('7 günde aktif: {0}', [_n(a.activeUsers7d)]),
              'users.php',
            ),
            const SizedBox(width: 10),
            stat(
              tx('Modüller'),
              _n(a.modules),
              tx('Roller: {0}', [_n(a.roles)]),
              'admin-modules',
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            stat(tx('Helpdesk'), _n(a.openTickets), tx('Açık talep'), 'helpdesk'),
            const SizedBox(width: 10),
            if (a.logs != null)
              stat(
                tx('Loglar'),
                _n(a.logs!),
                tx('Bugün: {0}', [_n(a.logsToday ?? 0)]),
                'logs.php',
              )
            else
              stat(
                tx('Roller'),
                _n(a.roles),
                tx('Yetki tanımları'),
                'roles.php',
              ),
          ],
        ),
        const SizedBox(height: 10),
        ClubCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => _open(path: 'panels', title: tx('Modül yönetimi')),
          child: Row(
            children: [
              Icon(Icons.tune_rounded, size: 20, color: c.ink),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tx('Modül panelleri'),
                  style: c.text(14, weight: FontWeight.w700),
                ),
              ),
              Text(
                tx('MAG · Akademi · SCORE · Store · ARCONNECT'),
                style: c.text(10.5, color: c.faint),
              ),
              Icon(Icons.chevron_right_rounded, color: c.faint),
            ],
          ),
        ),
        const SizedBox(height: 10),
        ClubCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    tx('Aktif kullanıcılar (7 gün)'),
                    style: c.text(12.5, weight: FontWeight.w600),
                  ),
                  const Spacer(),
                  Text(
                    '${_n(a.activeUsers7d)} / ${_n(a.users)}',
                    style: c.text(12.5, weight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: activePct,
                  minHeight: 8,
                  color: c.ink,
                  backgroundColor: c.line,
                ),
              ),
              if (a.activities.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  tx('SON AKTİVİTELER'),
                  style: c.text(
                    10,
                    weight: FontWeight.w700,
                    color: c.muted,
                    spacing: 1,
                  ),
                ),
                for (final act in a.activities) ...[
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 5),
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: c.ink,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              act.action,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: c.text(
                                12.5,
                                weight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                            Text(
                              [
                                if (act.module.isNotEmpty && act.module != '—')
                                  act.module,
                                if (act.user.isNotEmpty && act.user != '-')
                                  act.user,
                              ].join(' · '),
                              style: c.text(11, color: c.muted),
                            ),
                          ],
                        ),
                      ),
                      Text(_ago(act.at), style: c.text(11, color: c.faint)),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  static String _n(int v) {
    final s = v.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
      b.write(s[i]);
    }
    return b.toString();
  }

  static String _ago(DateTime? t) {
    if (t == null) return '';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return tx('az önce');
    if (d.inHours < 1) return '${d.inMinutes} dk';
    if (d.inDays < 1) return '${d.inHours} sa';
    if (d.inDays < 7) return tx('{0} gün', [d.inDays]);
    return '${t.day}.${t.month}.${t.year}';
  }
}
