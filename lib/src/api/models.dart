import 'dart:ui' show Color;

/// Giriş yapan kullanıcı (`/api/v1/me`).
class ArconUser {
  const ArconUser({
    required this.id,
    required this.username,
    required this.email,
    required this.roleId,
    required this.roleName,
    required this.isAdmin,
    required this.isBeta,
    this.accountMenu = const [],
    this.avatarUrl,
    this.lang = '',
    this.extLinked = false,
  });

  factory ArconUser.fromJson(Map<String, dynamic> j) => ArconUser(
        id: (j['id'] as num).toInt(),
        username: j['username'] as String? ?? '',
        email: j['email'] as String? ?? '',
        roleId: (j['role_id'] as num?)?.toInt() ?? 0,
        roleName: j['role_name'] as String? ?? '',
        isAdmin: j['is_admin'] == true,
        isBeta: j['is_beta'] == true,
        avatarUrl: j['avatar_url'] as String?,
        lang: j['lang'] as String? ?? '',
        extLinked: j['ext_linked'] == true,
        accountMenu: ((j['account_menu'] as List?) ?? const [])
            .cast<Map>()
            .map((m) => AccountMenuSection.fromJson(m.cast<String, dynamic>()))
            .toList(),
      );

  final int id;
  final String username;
  final String email;
  final int roleId;
  final String roleName;
  final bool isAdmin;
  final bool isBeta;

  /// Webdeki kullanıcı menüsü (header.php #userMenu), sunucudan yetkiye göre.
  final List<AccountMenuSection> accountMenu;

  /// ARCON AI Chrome uzantısını bağlamış mı; bağlamamışlara profilde uzantı satırı gösterilir.
  final bool extLinked;

  /// Profil fotoğrafı (ARCONNECT ile ortak); yoksa null.
  final String? avatarUrl;

  /// Hesap dili (webdeki TR/EN seçimi): `tr`, `en` ya da hiç seçilmediyse boş.
  final String lang;

  String get initials {
    final s = username.trim();
    return s.isEmpty ? '?' : s.substring(0, s.length >= 2 ? 2 : 1).toUpperCase();
  }
}

class AccountMenuSection {
  const AccountMenuSection({required this.section, required this.items});
  factory AccountMenuSection.fromJson(Map<String, dynamic> j) => AccountMenuSection(
        section: j['section'] as String? ?? '',
        items: ((j['items'] as List?) ?? const [])
            .cast<Map>()
            .map((i) => AccountMenuItem.fromJson(i.cast<String, dynamic>()))
            .toList(),
      );
  final String section;
  final List<AccountMenuItem> items;
}

class AccountMenuItem {
  const AccountMenuItem({required this.title, required this.path, this.subtitle = '', this.kind = ''});
  factory AccountMenuItem.fromJson(Map<String, dynamic> j) => AccountMenuItem(
        title: j['title'] as String? ?? '',
        path: j['path'] as String? ?? '',
        subtitle: j['subtitle'] as String? ?? '',
        kind: j['kind'] as String? ?? '',
      );
  final String title;
  final String path;
  final String subtitle;
  final String kind;
}

/// Menüdeki bir modül (`/api/v1/modules`). Liste tamamen sunucudan gelir:
/// webde açılan modül burada kendiliğinden görünür.
class ArconModule {
  const ArconModule({
    required this.key,
    required this.title,
    required this.group,
    required this.icon,
    required this.render,
    required this.path,
    required this.url,
    this.description = '',
    this.iconUrl,
    this.iconSvg,
    this.iconStyle,
    this.tool,
    this.external,
  });

  factory ArconModule.fromJson(Map<String, dynamic> j) => ArconModule(
        key: j['key'] as String,
        title: j['title'] as String? ?? '',
        group: j['group'] as String? ?? 'main',
        icon: j['icon'] as String? ?? '',
        render: j['render'] as String? ?? 'webview',
        path: j['path'] as String? ?? '',
        url: j['url'] as String? ?? '',
        description: j['description'] as String? ?? '',
        iconUrl: j['icon_url'] as String?,
        iconSvg: j['icon_svg'] as String?,
        iconStyle: j['icon_style'] as String?,
        tool: j['tool'] as String?,
        external: j['external'] is Map ? ExternalApp.fromJson((j['external'] as Map).cast<String, dynamic>()) : null,
      );

  final String key;
  final String title;

  /// `main`, `ai_modules` veya `account`.
  final String group;
  final String icon;

  /// `webview` ya da `native`.
  final String render;

  /// Web uygulamasındaki göreli yol, örn. `arcon-todo`.
  final String path;
  final String url;
  final String description;

  /// Webdeki modül kartı ikonu (PNG). Yoksa [iconSvg], o da yoksa webin varsayılan kartı.
  final String? iconUrl;
  final String? iconSvg;

  /// `lucide`: webdeki Modüllerim kartı (siyah kutu, beyaz çizgi ikon).
  final String? iconStyle;

  /// AI modülünün gömülü araç klasörü (`hr-ai`, `lawpath`, `givenchy` …); yerli araç ekranını seçmek için.
  final String? tool;

  /// Doluysa modül ayrı bir mağaza uygulamasıdır (Club'da ARCONNECT): yüklüyse o açılır, değilse mağaza.
  final ExternalApp? external;
}

/// Ayrı mağaza uygulaması bağlantıları — backend'den (`mobile_external_apps`) gelir.
class ExternalApp {
  const ExternalApp({
    this.name = '',
    this.iosScheme = '',
    this.iosStoreUrl = '',
    this.androidScheme = '',
    this.androidPackage = '',
    this.androidStoreUrl = '',
  });

  factory ExternalApp.fromJson(Map<String, dynamic> j) {
    String s(String k) => (j[k] as String? ?? '').trim();
    return ExternalApp(
      name: s('name'),
      iosScheme: s('ios_scheme'),
      iosStoreUrl: s('ios_store_url'),
      androidScheme: s('android_scheme'),
      androidPackage: s('android_package'),
      androidStoreUrl: s('android_store_url'),
    );
  }

  /// Backend henüz göndermezse Club'daki ARCONNECT düğmesi bunu kullanır.
  static const arconnect = ExternalApp(
    name: 'ARCONNECT',
    iosScheme: 'arconnect://',
    iosStoreUrl: 'https://apps.apple.com/app/id6829730899',
    androidScheme: 'arconnect://',
    androidPackage: 'com.arcon.arconnect',
    androidStoreUrl: 'https://play.google.com/store/apps/details?id=com.arcon.arconnect',
  );

  final String name;
  final String iosScheme;
  final String iosStoreUrl;
  final String androidScheme;
  final String androidPackage;
  final String androidStoreUrl;
}

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// Ana sayfa verisi (`/api/v1/dashboard`), webdeki Dashboard ile aynı kaynak.
class DashboardData {
  const DashboardData({this.notices = const [], this.features = const [], this.admin, this.home});

  factory DashboardData.fromJson(Map<String, dynamic> j) => DashboardData(
        notices: ((j['notices'] as List?) ?? const [])
            .cast<Map>()
            .map((m) => DashboardNotice.fromJson(m.cast<String, dynamic>()))
            .toList(),
        features: ((j['features'] as List?) ?? const [])
            .cast<Map>()
            .map((m) => DashboardFeature.fromJson(m.cast<String, dynamic>()))
            .toList(),
        admin: j['admin'] is Map ? DashboardAdmin.fromJson((j['admin'] as Map).cast<String, dynamic>()) : null,
        home: j['home'] is Map ? DashboardHome.fromJson((j['home'] as Map).cast<String, dynamic>()) : null,
      );

  /// Üstteki durum kartları (Mag, Score, Academy, Idea, Feedback).
  final List<DashboardNotice> notices;

  /// Ürün kartları; anahtar `/api/v1/modules` ile aynı.
  final List<DashboardFeature> features;

  /// Yalnızca yöneticide dolu.
  final DashboardAdmin? admin;

  /// Yeni ana sayfa (ürün slider'ı + "Tüm modüller"); yalnızca önizleme kullanıcılarında dolu.
  final DashboardHome? home;
}

/// Yeni ana sayfa verisi — webdeki dashboard ile aynı kaynak (dashboard_products_lib.php).
class DashboardHome {
  const DashboardHome({required this.products, this.order = const []});

  factory DashboardHome.fromJson(Map<String, dynamic> j) => DashboardHome(
        products: ((j['products'] as List?) ?? const [])
            .cast<Map>()
            .map((m) => HomeProduct.fromJson(m.cast<String, dynamic>()))
            .toList(),
        order: ((j['order'] as List?) ?? const []).map((e) => '$e').toList(),
      );

  /// Slider sırasıyla, kişinin görebildiği ürünler.
  final List<HomeProduct> products;

  /// "Benim sıram": ızgaradaki ürün anahtarları sırası.
  final List<String> order;
}

class HomeProduct {
  const HomeProduct({
    required this.key,
    required this.moduleKey,
    required this.name,
    required this.short,
    this.kicker = '',
    this.cta = '',
    this.description = '',
    this.points = const [],
    this.summary = '',
    this.badge = 0,
    this.bg = const Color(0xFFEEEEF2),
    this.accent = const Color(0xFF3F3F46),
    this.photoUrl,
  });

  factory HomeProduct.fromJson(Map<String, dynamic> j) => HomeProduct(
        key: j['key'] as String? ?? '',
        moduleKey: j['module_key'] as String? ?? '',
        name: j['name'] as String? ?? '',
        short: j['short'] as String? ?? '',
        kicker: j['kicker'] as String? ?? '',
        cta: j['cta'] as String? ?? '',
        description: j['description'] as String? ?? '',
        points: ((j['points'] as List?) ?? const []).map((e) => '$e').toList(),
        summary: j['summary'] as String? ?? '',
        badge: (j['badge'] as num?)?.toInt() ?? 0,
        bg: _hexColor(j['bg'], const Color(0xFFEEEEF2)),
        accent: _hexColor(j['accent'], const Color(0xFF3F3F46)),
        photoUrl: (j['photo_url'] as String?)?.isNotEmpty == true ? j['photo_url'] as String : null,
      );

  /// Webdeki ürün anahtarı: ai, talk, people, todo, mag, akademi, idea, feedback, skor, search.
  final String key;

  /// Uygulamada açılacak modül anahtarı (ai_hub, arconnect, people…).
  final String moduleKey;
  final String name;

  /// "ARCON" sonrası kısım (ARCONNECT için "NECT").
  final String short;
  final String kicker;
  final String cta;
  final String description;
  final List<String> points;

  /// `<b>…</b>` vurgulu kısa metin ("Tüm modüller" kartı).
  final String summary;
  final int badge;
  final Color bg;
  final Color accent;
  final String? photoUrl;
}

Color _hexColor(Object? v, Color fallback) {
  final s = '$v'.replaceFirst('#', '');
  if (s.length != 6) return fallback;
  final n = int.tryParse(s, radix: 16);
  return n == null ? fallback : Color(0xFF000000 | n);
}

class DashboardNotice {
  const DashboardNotice({
    required this.key,
    required this.kicker,
    required this.title,
    required this.body,
    required this.cta,
    required this.path,
    required this.moduleKey,
    this.count = 0,
  });

  factory DashboardNotice.fromJson(Map<String, dynamic> j) => DashboardNotice(
        key: j['key'] as String? ?? '',
        kicker: j['kicker'] as String? ?? '',
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        cta: j['cta'] as String? ?? '',
        path: j['path'] as String? ?? '',
        moduleKey: j['module_key'] as String? ?? '',
        count: _int(j['count']),
      );

  final String key;
  final String kicker;
  final String title;
  final String body;
  final String cta;

  /// Webde açılacak yol (ör. okunmamış haberin detayı).
  final String path;
  final String moduleKey;
  final int count;
}

class DashboardFeature {
  const DashboardFeature({required this.key, required this.name, required this.description, this.badge = 0});

  factory DashboardFeature.fromJson(Map<String, dynamic> j) => DashboardFeature(
        key: j['key'] as String? ?? '',
        name: j['name'] as String? ?? '',
        description: j['description'] as String? ?? '',
        badge: _int(j['badge']),
      );

  final String key;

  /// "ARCON" + bu ad (AI, NECT, MAG …).
  final String name;
  final String description;
  final int badge;
}

class DashboardAdmin {
  const DashboardAdmin({
    required this.users,
    required this.activeUsers7d,
    required this.modules,
    required this.roles,
    required this.openTickets,
    this.logs,
    this.logsToday,
    this.activities = const [],
  });

  factory DashboardAdmin.fromJson(Map<String, dynamic> j) => DashboardAdmin(
        users: _int(j['users']),
        activeUsers7d: _int(j['active_users_7d']),
        modules: _int(j['modules']),
        roles: _int(j['roles']),
        openTickets: _int(j['open_tickets']),
        logs: j['logs'] == null ? null : _int(j['logs']),
        logsToday: j['logs_today'] == null ? null : _int(j['logs_today']),
        activities: ((j['activities'] as List?) ?? const [])
            .cast<Map>()
            .map((m) => DashboardActivity.fromJson(m.cast<String, dynamic>()))
            .toList(),
      );

  final int users;
  final int activeUsers7d;
  final int modules;
  final int roles;
  final int openTickets;
  final int? logs;
  final int? logsToday;
  final List<DashboardActivity> activities;
}

class DashboardActivity {
  const DashboardActivity({required this.module, required this.action, required this.user, this.at});

  factory DashboardActivity.fromJson(Map<String, dynamic> j) => DashboardActivity(
        module: j['module'] as String? ?? '',
        action: j['action'] as String? ?? '',
        user: j['user'] as String? ?? '',
        at: DateTime.tryParse(j['at'] as String? ?? ''),
      );

  final String module;
  final String action;
  final String user;
  final DateTime? at;
}

/// Profil ekranı (`/api/v1/profile`): kullanıcı + Academy rozet özeti.
class ProfileData {
  const ProfileData({required this.user, this.academy});

  factory ProfileData.fromJson(Map<String, dynamic> j) => ProfileData(
        user: ArconUser.fromJson((j['user'] as Map).cast<String, dynamic>()),
        academy: j['academy'] is Map ? AcademySummary.fromJson((j['academy'] as Map).cast<String, dynamic>()) : null,
      );

  final ArconUser user;
  final AcademySummary? academy;
}

class AcademySummary {
  const AcademySummary({required this.done, required this.total, this.master = false, this.streak, this.badges = const []});

  factory AcademySummary.fromJson(Map<String, dynamic> j) => AcademySummary(
        done: _int(j['done']),
        total: _int(j['total']),
        master: j['master'] == true,
        streak: j['streak'] == null ? null : _int(j['streak']),
        badges: ((j['badges'] as List?) ?? const [])
            .cast<Map>()
            .map((m) => AcademyBadge.fromJson(m.cast<String, dynamic>()))
            .toList(),
      );

  final int done;
  final int total;
  final bool master;
  final int? streak;
  final List<AcademyBadge> badges;
}

class AcademyBadge {
  const AcademyBadge({required this.label, required this.done, required this.total, this.earned = false});

  factory AcademyBadge.fromJson(Map<String, dynamic> j) => AcademyBadge(
        label: j['label'] as String? ?? '',
        done: _int(j['done']),
        total: _int(j['total']),
        earned: j['earned'] == true,
      );

  final String label;
  final int done;
  final int total;
  final bool earned;
}

/// Bildirim (webdeki bildirimler.php ile aynı kaynak ve okundu durumu — api/v1/notifications)
class ArconNotification {
  const ArconNotification({
    required this.key,
    required this.cat,
    required this.catLabel,
    required this.kicker,
    required this.title,
    required this.text,
    required this.path,
    required this.cta,
    required this.when,
    required this.group,
    required this.read,
  });

  factory ArconNotification.fromJson(Map<String, dynamic> j) {
    String s(String k) => (j[k] as String? ?? '').trim();
    return ArconNotification(
      key: s('key'),
      cat: s('cat'),
      catLabel: s('cat_label'),
      kicker: s('kicker'),
      title: s('title'),
      text: s('text'),
      path: s('path'),
      cta: s('cta'),
      when: s('when'),
      group: s('group'),
      read: j['read'] == true,
    );
  }

  ArconNotification copyWith({bool? read}) => ArconNotification(
        key: key, cat: cat, catLabel: catLabel, kicker: kicker, title: title, text: text,
        path: path, cta: cta, when: when, group: group, read: read ?? this.read,
      );

  final String key;
  /// asistan | anket | haber | academy | yonetim
  final String cat;
  final String catLabel;
  final String kicker;
  final String title;
  final String text;
  /// Uygulamanın açacağı panel yolu (ör. "arcon-skor_cevapla?id=12")
  final String path;
  final String cta;
  /// "3 saat önce", "27 Kas 10:11"
  final String when;
  /// "Bugün" | "Dün" | "Bu hafta" | "Daha eski"
  final String group;
  final bool read;
}

class NotificationsData {
  const NotificationsData({required this.unread, required this.items});
  final int unread;
  final List<ArconNotification> items;
}
