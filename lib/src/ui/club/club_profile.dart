import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:share_plus/share_plus.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../auth/session_controller.dart';
import '../../config.dart';
import '../../i18n/i18n.dart';
import '../../push/push_prefs.dart';
import '../../push/push_service.dart';
import '../mono.dart';
import '../skeleton.dart';
import '../external_app.dart';
import '../future_progress.dart';
import '../linked_devices_screen.dart';
import '../locale_scope.dart';
import '../theme_scope.dart';
import 'club_common.dart';

/// Yerli profil — webdeki profile.php: fotoğraf, bilgiler, şifre, Academy rozetleri,
/// webdeki kullanıcı menüsü (yetkiye göre), tema ve çıkış.
class ClubProfile extends StatefulWidget {
  const ClubProfile({super.key, required this.session, required this.config});

  final SessionController session;
  final ArconAppConfig config;

  @override
  State<ClubProfile> createState() => ClubProfileState();

  /// Son profil verisi: dil değişince ekran baştan kurulur, kartlar yeniden yüklenmeden çizilsin.
  static ProfileData? _last;
  static bool? _lastPushOn;

  static void forget() {
    _last = null;
    _lastPushOn = null;
  }

  /// Dil değişiminde yeni dilde önceden çekilen profil.
  static void prime(ProfileData p) => _last = p;
}

class ClubProfileState extends State<ClubProfile> {
  AcademySummary? _academy = ClubProfile._last?.academy;
  bool _photoBusy = false;

  /// Profil verisi ilk kez gelene kadar Academy kartı yerine iskelet.
  bool _loaded = ClubProfile._last != null;

  SessionController get _s => widget.session;

  /// Bildirimler anahtarı (bu cihaz); null = okunuyor
  bool? _pushOn = ClubProfile._lastPushOn;
  bool _pushBusy = false;
  String _versionLabel = '';

  @override
  void initState() {
    super.initState();
    _start();
    PushPrefs.enabled().then((v) {
      ClubProfile._lastPushOn = v;
      if (mounted) setState(() => _pushOn = v);
    });
    PackageInfo.fromPlatform().then((info) {
      if (!mounted) return;
      setState(() => _versionLabel = '${info.version} (${info.buildNumber})');
    });
  }

  /// Açınca: telefonun izni istenir, cihaz bildirim için kaydedilir. Kapatınca: bu cihazın bildirim belirteci silinir.
  Future<void> _setPush(bool on) async {
    if (_pushBusy) return;
    setState(() {
      _pushBusy = true;
      _pushOn = on;
    });
    await PushPrefs.set(on);
    ClubProfile._lastPushOn = on;
    if (on) {
      await PushService.start(_s, enabled: true, apiBase: widget.config.apiBase);
      // Telefonun izni kapalıysa uygulama açamaz: telefon ayarlarına yönlendir
      if (PushService.lastError.contains('reddedildi') && mounted) {
        final go = await showCupertinoDialog<bool>(
          context: context,
          builder: (ctx) => CupertinoAlertDialog(
            title: Text(tx('Bildirim izni kapalı')),
            content: Text(tx('Bildirim alabilmek için telefonun ayarlarından ARCON CLUB için bildirimlere izin ver.')),
            actions: [
              CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Vazgeç'))),
              CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Ayarları aç'))),
            ],
          ),
        );
        if (go == true) await openAppSettings();
      }
    } else {
      await PushService.stop();
    }
    if (mounted) setState(() => _pushBusy = false);
  }

  Future<void> _start() async {
    if (ClubProfile._last != null) {
      await load(); // önbellek tazeyse ağa gitmez
      return;
    }
    final cached = await _s.api.cachedProfile();
    if (cached != null && mounted) {
      ClubProfile._last = cached;
      setState(() {
        _academy = cached.academy;
        _loaded = true;
      });
    }
    await load();
  }

  Future<void> load({bool force = false}) async {
    try {
      final p = await _s.api.profile(force: force);
      ClubProfile._last = p;
      _s.setUser(p.user);
      if (mounted) setState(() => _academy = p.academy);
    } on ArconApiException catch (e) {
      // Sunucuda profil ucu yoksa (eski sürüm) oturumdaki kullanıcıyla devam
      await _s.handleError(e);
    } finally {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _photo() async {
    final user = _s.user;
    if (user == null || _photoBusy) return;
    final choice = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'camera'), child: Text(tx('Fotoğraf çek'))),
          CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'gallery'), child: Text(tx('Galeriden seç'))),
          if (user.avatarUrl != null)
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.pop(ctx, 'remove'),
              child: Text(tx('Fotoğrafı kaldır')),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: Text(tx('Vazgeç'))),
      ),
    );
    if (choice == null || !mounted) return;
    XFile? file;
    if (choice != 'remove') {
      file = await ImagePicker().pickImage(
        source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 90,
        maxWidth: 1200,
      );
      if (file == null || !mounted) return;
    }
    setState(() => _photoBusy = true);
    try {
      if (file == null) {
        await _s.api.removeAvatar();
      } else {
        await _s.api.uploadAvatar(file.path);
      }
      await _s.refreshMe();
      if (mounted) clubToast(context, file == null ? tx('Fotoğraf kaldırıldı') : tx('Fotoğraf güncellendi'));
    } on ArconApiException catch (e) {
      if (mounted) clubToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _editInfo() async {
    final user = _s.user;
    if (user == null) return;
    final ok = await showClubSheet<bool>(
      context,
      title: tx('Bilgilerini düzenle'),
      builder: (ctx) => _InfoForm(session: _s, user: user),
    );
    if (ok == true && mounted) clubToast(context, tx('Profilin güncellendi'));
  }

  Future<void> _changePassword() async {
    final ok = await showClubSheet<bool>(
      context,
      title: tx('Şifre değiştir'),
      builder: (ctx) => _PasswordForm(session: _s),
    );
    if (ok == true && mounted) clubToast(context, tx('Şifren değiştirildi'));
  }

  Future<void> _logout() async {
    final yes = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(tx('Çıkış yapılsın mı?')),
        content: Text(tx('Bu cihazdaki oturumun kapanır.')),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Vazgeç'))),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Çıkış yap'))),
        ],
      ),
    );
    if (yes == true) await _s.logout();
  }

  Future<void> _deleteAccount() async {
    final yes = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(tx('Hesap silinsin mi?')),
        content: Text(tx('Hesabın ve ilişkili verilerin kalıcı olarak silinir. Bu işlem geri alınamaz.')),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Vazgeç'))),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Sil'))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await _s.deleteAccount();
    } on ArconApiException catch (e) {
      if (mounted) clubToast(context, e.message, error: true);
    }
  }

  void _openPath(AccountMenuItem item) => clubOpen(context, session: _s, config: widget.config, path: item.path, title: item.title);

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    final user = _s.user;
    final theme = ArconThemeScope.of(context);
    // Zaten Profil sekmesindeyiz; menüdeki "Profil" satırını gösterme.
    final menu = (user?.accountMenu ?? const <AccountMenuSection>[])
        .map((sec) => AccountMenuSection(
              section: sec.section,
              items: sec.items.where((it) {
                final p = it.path.split('?').first.toLowerCase();
                return p != 'profile' && p != 'profile.php';
              }).toList(),
            ))
        .where((sec) => sec.items.isNotEmpty)
        .toList();

    return RefreshIndicator(
      color: c.ink,
      backgroundColor: c.bg,
      onRefresh: () => load(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
        padding: EdgeInsets.fromLTRB(20, pad.top + 14, 20, 28 + pad.bottom),
        children: [
          Text(tx('Profil'), style: c.text(30, weight: FontWeight.w800, height: 1.15, spacing: -1)),
          const SizedBox(height: 18),
          _header(c, user),
          if (!_loaded && (_s.user?.isBeta ?? false)) ...[
            const SizedBox(height: 24),
            const Shimmer(child: SkeletonBox(width: double.infinity, height: 150, radius: 18)),
          ] else if (_academy != null) ...[
            const SizedBox(height: 24),
            ClubSectionTitle(tx('ARCON Academy')),
            const SizedBox(height: 12),
            _academyCard(c, _academy!),
          ],
          const SizedBox(height: 24),
          ClubSectionTitle(tx('Ayarlar')),
          const SizedBox(height: 12),
          _group(c, [
            _row(c, Icons.badge_outlined, tx('Bilgilerini düzenle'), sub: tx('Kullanıcı adı'), onTap: _editInfo),
            _row(c, Icons.lock_outline_rounded, tx('Şifre değiştir'), sub: tx('En az 8 karakter'), onTap: _changePassword),
            _row(
              c,
              Icons.qr_code_scanner_rounded,
              tx('Bağlı cihazlar'),
              sub: tx('Web panele QR ile giriş'),
              onTap: () => LinkedDevicesScreen.open(context, _s),
            ),
            // Chrome uzantısı telefona kurulmaz: bağlantı bilgisayara gönderilsin diye paylaşılır.
            // Uzantıyı bağlamış olanlarda görünmez.
            if (!(_s.user?.extLinked ?? false))
              _row(
                c,
                Iconsax.monitor_copy,
                tx('Chrome uzantısı'),
                sub: tx('Bilgisayarındaki tarayıcıya ekle — bağlantıyı gönder'),
                onTap: _shareExtension,
              ),
            _row(
              c,
              c.dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
              tx('Koyu tema'),
              trailing: CupertinoSwitch(value: theme.isDark(context), activeTrackColor: c.ink, onChanged: (v) => theme.setDark(v)),
            ),
            _row(
              c,
              Iconsax.language_square_copy,
              tx('Dil'),
              sub: tx('Web ile aynı dil kullanılır'),
              trailing: _langSwitch(c),
            ),
            _row(
              c,
              (_pushOn ?? true) ? Iconsax.notification_copy : Iconsax.notification_bing_copy,
              tx('Bildirimler'),
              sub: tx('Anket, haber, mesaj ve asistan bildirimleri'),
              trailing: CupertinoSwitch(
                value: _pushOn ?? true,
                activeTrackColor: c.ink,
                onChanged: _pushOn == null || _pushBusy ? null : _setPush,
              ),
            ),
          ]),
          for (final sec in menu) ...[
            const SizedBox(height: 24),
            ClubSectionTitle(sec.section.isEmpty ? tx('Diğer') : tx(sec.section)),
            const SizedBox(height: 12),
            _group(c, [
              for (final it in sec.items)
                // Menü sunucudan Türkçe gelir (ikon seçimi Türkçe başlığa bakar); ekranda çevrilir
                _row(
                  c,
                  _menuIcon(it),
                  it.kind == 'issue' ? txDateLabel(it.title) : tx(it.title == 'Destek' ? 'Helpdesk' : it.title),
                  sub: it.subtitle.isEmpty ? null : tx(it.subtitle),
                  onTap: () => _openPath(it),
                ),
            ]),
          ],
          const SizedBox(height: 24),
          _otherProducts(c),
          const SizedBox(height: 24),
          _group(c, [
            _row(c, Icons.logout_rounded, tx('Çıkış yap'), danger: true, onTap: _logout),
            _row(c, Icons.delete_outline_rounded, tx('Hesabı sil'), danger: true, onTap: _deleteAccount),
          ]),
          const SizedBox(height: 28),
          _appFooter(c),
        ],
      ),
    );
  }

  IconData _menuIcon(AccountMenuItem it) {
    final path = it.path.toLowerCase();
    final title = it.title.toLowerCase();
    final kind = it.kind.toLowerCase();
    final p = '$path $title $kind';

    // ARCON MAG
    if (path.contains('view=saved') || title.contains('kaydet')) return Icons.bookmark_outline_rounded;
    if (path.contains('view=liked') || title.contains('beğen')) return Icons.favorite_outline_rounded;
    if (path.contains('mag_admin') || title.contains('mag yönetim')) return Icons.tune_rounded;
    if (kind == 'issue' || path.contains('mag_sayi') || path.contains('arcon-mag')) return Icons.auto_stories_outlined;

    // ARCON ACADEMY
    if (path.contains('view=yol') || title.contains('yol harita')) return Icons.route_outlined;
    if (path.contains('view=ilerleme') || title.contains('ilerleme')) return Icons.trending_up_rounded;
    if (path.contains('view=liderlik') || title.contains('liderlik')) return Icons.emoji_events_outlined;
    if (path.contains('akademi_admin') || title.contains('academy admin')) return Icons.admin_panel_settings_outlined;
    if (p.contains('akademi') || p.contains('academy')) return Icons.school_outlined;

    if (p.contains('helpdesk') || p.contains('destek')) return Icons.support_agent_outlined;
    if (p.contains('user') || p.contains('kullanıcı')) return Icons.group_outlined;
    if (p.contains('role') || p.contains('rol')) return Icons.admin_panel_settings_outlined;
    if (p.contains('log-uyari') || p.contains('log uyarı')) return Icons.notification_important_outlined;
    if (p.contains('log')) return Icons.receipt_long_outlined;
    if (p.contains('guvenlik') || p.contains('güvenlik')) return Icons.security_outlined;
    if (p.contains('modul') || p.contains('module')) return Icons.widgets_outlined;
    if (p.contains('profile') || p.contains('profil')) return Icons.person_outline_rounded;
    return Icons.open_in_new_rounded;
  }

  Widget _header(ArconMono c, ArconUser? user) {
    // Açıkta ters renkli (siyah kart); koyuda diğer kartlar gibi koyu zemin + ince çerçeve
    final bg = c.dark ? c.field : c.ink;
    final fg = c.dark ? c.ink : c.bg;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(22),
        border: c.dark ? Border.all(color: c.line) : null,
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: _photo,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                ClubAvatar(user: user, size: 72, inverted: !c.dark),
                if (_photoBusy)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(color: c.ink.withValues(alpha: 0.5), shape: BoxShape.circle),
                      child: Center(
                        child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: c.bg)),
                      ),
                    ),
                  ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: c.bg,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.ink, width: 2),
                    ),
                    child: Icon(Icons.photo_camera_outlined, size: 13, color: c.ink),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user?.username ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: c.text(20, weight: FontWeight.w800, color: fg, spacing: -0.4),
                ),
                const SizedBox(height: 2),
                Text(
                  user?.email ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: c.text(12.5, color: fg.withValues(alpha: 0.65)),
                ),
                if ((user?.roleName ?? '').isNotEmpty || (user?.isAdmin ?? false)) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if ((user?.roleName ?? '').isNotEmpty) _chip(c, fg, trUpper(clubRoleLabel(user!.roleName))),
                      if ((user?.isAdmin ?? false) && !clubRoleLabel(user!.roleName).contains('Yönetici')) _chip(c, fg, tx('YÖNETİCİ')),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(ArconMono c, Color fg, String t) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: fg.withValues(alpha: 0.3)),
    ),
    child: Text(
      t,
      style: c.text(9.5, weight: FontWeight.w700, color: fg, spacing: 0.8),
    ),
  );

  Widget _academyCard(ArconMono c, AcademySummary a) {
    final pct = a.total > 0 ? a.done / a.total : 0.0;
    return ClubCard(
      onTap: () => clubOpen(context, session: _s, config: widget.config, key: 'akademi'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClubIconBox(a.master ? Icons.workspace_premium_outlined : Icons.school_outlined, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tx('{0} / {1} modül', [a.done, a.total]), style: c.text(16, weight: FontWeight.w800)),
                    Text(a.master ? tx('Tüm modülleri tamamladın') : tx('Tamamlanan eğitimler'), style: c.text(12, color: c.muted)),
                  ],
                ),
              ),
              if (a.streak != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('${a.streak}', style: c.text(20, weight: FontWeight.w800, height: 1)),
                    Text(tx('hafta seri'), style: c.text(10.5, color: c.muted)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(value: pct, minHeight: 8, color: c.ink, backgroundColor: c.line),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ Arcon'un diğer ürünleri
  // WhatsApp'taki "Meta'nın diğer ürünleri" gibi. Ürünler sunucunun bu kişiye açtığı modüllerden gelir
  // (yetkisi olmayan görmez); ARCONNECT ayrı uygulama olarak açılır, diğerleri Club içinde.

  static const _productKeys = ['arconnect'];

  static IconData _productIcon(String key) => clubFeatureIcon(key); // club_common: Iconsax

  /// "ARCON PEOPLE" → "People", "ARCONNECT" ve "ARCON AI" olduğu gibi
  static String _productName(ArconModule m) {
    if (m.key == 'arconnect') return tx('ARCONNECT');
    if (m.key == 'ai_hub') return tx('ARCON AI');
    final t = m.title.replaceFirst(RegExp(r'^ARCON\s+', caseSensitive: false), '').trim();
    if (t.isEmpty) return m.title;
    if (t.toUpperCase() == 'TO-DO') return tx('To-Do');
    return t[0].toUpperCase() + t.substring(1).toLowerCase();
  }

  Widget _otherProducts(ArconMono c) {
    final byKey = {for (final m in _s.modules) m.key: m};
    final items = <ArconModule>[
      for (final k in _productKeys)
        if (byKey[k] != null)
          byKey[k]!
        else if (k == 'arconnect')
          // Sunucu göndermese de ARCONNECT her zaman (ayrı uygulama)
          ArconModule(key: 'arconnect', title: tx('ARCONNECT'), group: 'main', icon: 'chat', render: 'external', path: 'arconnect', url: ''),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 14),
      decoration: BoxDecoration(
        color: c.field,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(tx("Arcon'un diğer ürünleri"), style: c.text(14.5, weight: FontWeight.w600, color: c.ink)),
          ),
          const SizedBox(height: 14),
          // Yana kaymaz: satır satır, telefonda 4 sütun (geniş ekranda daha fazla)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: LayoutBuilder(builder: (context, box) {
              final cols = (box.maxWidth / 86).floor().clamp(3, 6);
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                itemCount: items.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 4,
                  mainAxisExtent: 92,
                ),
                itemBuilder: (context, i) => _productTile(c, items[i]),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _productTile(ArconMono c, ArconModule m) {
    final name = _productName(m);
    return Semantics(
      button: true,
      label: tx('{0} uygulamasını aç', [name]),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => openExternalApp(m.external ?? ExternalApp.arconnect),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            children: [
              const SizedBox(height: 2),
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.bg, shape: BoxShape.circle, border: Border.all(color: c.line)),
                child: Icon(_productIcon(m.key), size: 26, color: c.ink),
              ),
              const SizedBox(height: 8),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: c.text(12.5, weight: FontWeight.w500, color: c.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _group(ArconMono c, List<Widget> rows) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: c.field,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: c.line),
    ),
    child: Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[if (i > 0) Divider(height: 1, thickness: 1, indent: 58, color: c.line), rows[i]],
      ],
    ),
  );

  /// TR | EN seçici: seçim hesaba yazılır (web de aynı dile geçer), uygulama yeni dille açılır.
  static const _extensionUrl = 'https://chromewebstore.google.com/detail/arcon-ai/begaokbigbpfeahodicdmapebocdpemh';

  void _shareExtension() {
    SharePlus.instance.share(ShareParams(
      text: tx('ARCON AI Chrome uzantısı: {0}', [_extensionUrl]),
      subject: 'ARCON AI',
    ));
  }

  Widget _langSwitch(ArconMono c) {
    final locale = ArconLocaleScope.maybeOf(context);
    Widget opt(String code, String label) {
      final sel = AppLang.code == code;
      return Semantics(
        button: true,
        selected: sel,
        label: code == 'en' ? 'English' : 'Türkçe',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: sel
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  locale?.setLocale(Locale(code)).withProgress(context);
                },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(color: sel ? c.ink : Colors.transparent, borderRadius: BorderRadius.circular(9)),
            child: Text(label, style: c.text(12.5, weight: FontWeight.w800, spacing: 0.4, color: sel ? c.bg : c.muted)),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [opt('tr', 'TR'), opt('en', 'EN')]),
    );
  }

  Widget _appFooter(ArconMono c) {
    final mark = c.ink.withValues(alpha: c.dark ? 0.88 : 0.82);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 4, 28, 6),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Container(height: 1, color: c.line)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Transform.rotate(
                  angle: 0.785398, // 45°
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: c.faint.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ),
              ),
              Expanded(child: Container(height: 1, color: c.line)),
            ],
          ),
          const SizedBox(height: 26),
          ArconClubMark(c: c, color: mark, size: 17),
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              style: c.text(12.5, weight: FontWeight.w500, color: c.muted, height: 1.35),
              children: [
                TextSpan(text: AppLang.isEn ? 'An ' : 'Bir '),
                TextSpan(
                  text: 'ARCON',
                  style: c.text(12.5, weight: FontWeight.w800, spacing: 1.4, color: c.ink.withValues(alpha: 0.72)),
                ),
                TextSpan(text: AppLang.isEn ? ' subsidiary' : ' iştirakidir'),
              ],
            ),
            textAlign: TextAlign.center,
          ),
          if (_versionLabel.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'v$_versionLabel',
              textAlign: TextAlign.center,
              style: c.text(11.5, weight: FontWeight.w500, color: c.faint, spacing: 0.6),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(ArconMono c, IconData icon, String title, {String? sub, VoidCallback? onTap, Widget? trailing, bool danger = false}) {
    final color = danger ? c.danger : c.ink;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
        child: Row(
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: c.text(14.5, weight: FontWeight.w600, color: color),
                  ),
                  if (sub != null) Text(sub, style: c.text(12, color: c.muted)),
                ],
              ),
            ),
            trailing ?? (onTap != null && !danger ? Icon(Icons.chevron_right_rounded, color: c.faint) : const SizedBox.shrink()),
          ],
        ),
      ),
    );
  }
}

class _InfoForm extends StatefulWidget {
  const _InfoForm({required this.session, required this.user});
  final SessionController session;
  final ArconUser user;

  @override
  State<_InfoForm> createState() => _InfoFormState();
}

class _InfoFormState extends State<_InfoForm> {
  final _form = GlobalKey<FormState>();
  late final _username = TextEditingController(text: widget.user.username);
  late final _email = TextEditingController(text: widget.user.email);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // E-posta değiştirilemez; mevcut adres aynen gönderilir
      final u = await widget.session.api.updateProfile(username: _username.text.trim(), email: widget.user.email);
      widget.session.setUser(u);
      if (mounted) Navigator.pop(context, true);
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[c.errorBox(_error!), const SizedBox(height: 14)],
          c.label(tx('Kullanıcı adı')),
          TextFormField(
            controller: _username,
            autocorrect: false,
            style: c.text(15, weight: FontWeight.w500),
            cursorColor: c.ink,
            decoration: c.input(tx('Kullanıcı adı'), Icons.person_outline_rounded),
            validator: (v) {
              final t = v?.trim() ?? '';
              if (t.length < 3 || t.length > 30) return tx('Kullanıcı adı 3–30 karakter olmalı');
              return null;
            },
          ),
          const SizedBox(height: 14),
          c.label(tx('E-posta')),
          TextFormField(
            controller: _email,
            readOnly: true,
            enableInteractiveSelection: true,
            style: c.text(15, weight: FontWeight.w500, color: c.muted),
            decoration: c.input(tx('E-posta'), Icons.mail_outline_rounded).copyWith(
              filled: true,
              fillColor: c.field,
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: c.line),
              ),
            ),
          ),
          const SizedBox(height: 20),
          c.primaryButton(tx('Kaydet'), busy: _busy, onPressed: _save),
        ],
      ),
    );
  }
}

class _PasswordForm extends StatefulWidget {
  const _PasswordForm({required this.session});
  final SessionController session;

  @override
  State<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends State<_PasswordForm> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.api.changePassword(current: _current.text, next: _next.text, confirm: _confirm.text);
      if (mounted) Navigator.pop(context, true);
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    Widget field(TextEditingController ctl, String label, String hint, String? Function(String?) validator, {List<String>? hints}) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            c.label(label),
            TextFormField(
              controller: ctl,
              obscureText: _obscure,
              autofillHints: hints,
              style: c.text(15, weight: FontWeight.w500),
              cursorColor: c.ink,
              decoration: c.input(hint, Icons.lock_outline_rounded),
              validator: validator,
            ),
            const SizedBox(height: 14),
          ],
        );
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[c.errorBox(_error!), const SizedBox(height: 14)],
          field(
            _current,
            tx('Mevcut şifre'),
            '••••••••',
            (v) => (v ?? '').isEmpty ? tx('Mevcut şifreni gir') : null,
            hints: const [AutofillHints.password],
          ),
          field(
            _next,
            tx('Yeni şifre'),
            tx('En az 8 karakter'),
            (v) => (v ?? '').length < 8 ? tx('Yeni şifre en az 8 karakter olmalı') : null,
            hints: const [AutofillHints.newPassword],
          ),
          field(_confirm, tx('Yeni şifre tekrar'), tx('Yeni şifreni tekrar yaz'), (v) => v != _next.text ? tx('Şifreler aynı değil') : null),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _obscure = !_obscure),
              style: TextButton.styleFrom(foregroundColor: c.muted),
              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
              label: Text(_obscure ? tx('Şifreleri göster') : tx('Şifreleri gizle'), style: c.text(13, color: c.muted)),
            ),
          ),
          const SizedBox(height: 8),
          c.primaryButton(tx('Şifreyi değiştir'), busy: _busy, onPressed: _save),
        ],
      ),
    );
  }
}
