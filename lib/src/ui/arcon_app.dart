import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../auth/session_controller.dart';
import '../auth/token_store.dart';
import '../config.dart';
import '../i18n/i18n.dart';
import '../push/incoming_callkit.dart';
import '../push/local_notifier.dart';
import '../push/push_prefs.dart';
import '../push/push_service.dart';
import 'club/club_common.dart';
import 'club/club_dashboard.dart';
import 'club/club_profile.dart';
import 'club/club_shell.dart';
import 'club_deep_link.dart';
import 'external_app.dart';
import 'force_update_screen.dart';
import 'home_screen.dart';
import 'locale_scope.dart';
import 'login_screen.dart';
import 'theme.dart';
import 'theme_scope.dart';

/// Uygulamanın kökü. Oturum durumuna göre giriş ekranı ya da ana ekran gösterir.
class ArconApp extends StatefulWidget {
  const ArconApp({super.key, required this.config, this.session});

  final ArconAppConfig config;

  /// Testlerde sahte oturum vermek için; normalde null.
  final SessionController? session;

  @override
  State<ArconApp> createState() => _ArconAppState();
}

class _ArconAppState extends State<ArconApp> with WidgetsBindingObserver {
  final _theme = ArconThemeController();
  final _locale = ArconLocaleController();
  final _nav = GlobalKey<NavigatorState>();
  final _pendingDeepLink = ClubPendingDeepLink();
  final _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSub;
  SessionStatus? _lastStatus;
  AppVersionPolicy? _forceUpdate;
  var _versionChecked = false;

  late final SessionController _session =
      widget.session ??
      SessionController(
        api: ArconApi(
          baseUrl: widget.config.apiBase,
          appKey: widget.config.appKey,
        ),
        store: SecureTokenStore('arcon_token_${widget.config.appKey}'),
      );

  /// Splash en az bu kadar görünür (oturum daha önce hazır olsa bile).
  static const _minSplash = Duration(milliseconds: 1500);
  bool _splashMinDone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ArconCallkit.enabled = widget.config.calls;
    // Dil: telefonda kayıtlı seçim splash sırasında yüklenir; seçim hesaba yazılır
    _locale.load();
    _locale.onSave = _prepareLang;
    AppLang.notifier.addListener(_onLang);
    Future.delayed(_minSplash, () {
      if (mounted) {
        setState(() => _splashMinDone = true);
        _flushDeepLink();
      }
    });
    if (widget.session == null) {
      _session.restore();
    }
    _session.addListener(_onSession);
    PushService.onOpenTalk = _openTalkFromPush;
    PushService.onOpenModule = _openModuleFromPush;
    _listenDeepLinks();
    unawaited(_checkForceUpdate());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_checkForceUpdate());
  }

  Future<void> _checkForceUpdate() async {
    final policy = await fetchForceUpdateIfNeeded(_session.api);
    if (!mounted) return;
    setState(() {
      _forceUpdate = policy;
      _versionChecked = true;
    });
  }

  Future<void> _listenDeepLinks() async {
    try {
      final initial = await _appLinks.getInitialLink();
      if (initial != null) _onDeepLink(initial);
    } catch (_) {}
    try {
      // Bazı cihazlarda cold start getInitialLink kaçırır; son linki de dene.
      final latest = await _appLinks.getLatestLink();
      if (latest != null) _onDeepLink(latest);
    } catch (_) {}
    _linkSub = _appLinks.uriLinkStream.listen(_onDeepLink, onError: (_) {});
  }

  void _onDeepLink(Uri uri) {
    if (uri.scheme != 'arconclub') return;
    final key = ClubDeepLink.moduleKeyFromUri(uri);
    if (key == null) return;
    _pendingDeepLink.setModule(key);
    _flushDeepLink();
  }

  void _flushDeepLink() {
    if (_session.status != SessionStatus.signedIn) return;
    if (!_splashMinDone) return;
    final key = _pendingDeepLink.take();
    if (key == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final ctx = _nav.currentContext;
      if (ctx == null) {
        _pendingDeepLink.setModule(key);
        return;
      }
      _nav.currentState?.popUntil((r) => r.isFirst);
      // Modül listede yoksa bile bilinen anahtarlarla yerli ekranı aç.
      final existing = _session.modules.where((m) => m.key == key).firstOrNull;
      if (existing != null) {
        await clubOpen(ctx, session: _session, config: widget.config, key: key);
        return;
      }
      await clubOpen(
        ctx,
        session: _session,
        config: widget.config,
        key: key,
        path: switch (key) {
          'people' => 'arcon-people',
          'todo' => 'arcon-todo',
          'mag' => 'arcon-mag',
          'akademi' => 'ai-akademi',
          'idea' => 'arcon-idea',
          'feedback' => 'arcon-feedback',
          'skor' => 'arcon-skor',
          'search' => 'arcon-search-demo',
          'ai_hub' => 'arcon-ai',
          'asistan' => 'new_chatbot/desk_remote.php',
          _ => key,
        },
        title: key == 'asistan' ? 'Arcon Asistan' : key.toUpperCase(),
      );
    });
  }

  /// Dil değişti: açık ekranlar kapanır, uygulama yeni dille baştan kurulur
  /// (ekranlarda önceden hesaplanmış metinler eski dilde kalmasın), dile bağlı önbellek silinir.
  void _onLang() {
    _nav.currentState?.popUntil((r) => r.isFirst);
    if (!_langPrepared) {
      _session.api.cache.clear();
      ClubDashboard.forget();
      ClubProfile.forget();
    }
    _langPrepared = false;
    if (mounted) setState(() {});
  }

  /// Yeni dil hesaba yazılıp ana veriler o dilde önceden çekildi mi (bkz. [_prepareLang]).
  bool _langPrepared = false;

  Future<void> _prepareLang(String code) async {
    if (_session.status != SessionStatus.signedIn) return;
    final api = _session.api;
    await api.saveLang(code);
    api.langOverride = code;
    try {
      final r = await Future.wait([
        api.me(force: true),
        api.modules(force: true),
        api.dashboard(force: true),
        api.profile(force: true),
      ]);
      ClubDashboard.prime(r[2] as DashboardData);
      ClubProfile.prime(r[3] as ProfileData);
      _session.setUser(r[0] as ArconUser);
      // Modüller sayfası session.modules kullanır; çekilip atılmasın — yoksa dil değişince TR kalıyordu
      _session.setModules(r[1] as List<ArconModule>);
      _langPrepared = true;
    } on ArconApiException {
      // Ağ yoksa ekranlar her zamanki gibi kendileri yükler
    } finally {
      api.langOverride = null;
    }
  }

  /// Çıkış (uygulamadan, webdeki "Çıkış Yap"tan veya oturum süresi dolunca):
  /// üstte açık modül ekranlarını kapat, giriş ekranı görünsün.
  void _onSession() {
    final s = _session.status;
    if (s == SessionStatus.signedOut && _lastStatus == SessionStatus.signedIn) {
      // Dil değişiminde korunan sekme ve ana sayfa verisi bir sonraki hesaba geçmesin
      ClubShell.resetTab();
      ClubDashboard.forget();
      ClubProfile.forget();
      _nav.currentState?.popUntil((r) => r.isFirst);
      PushService.stop();
      LocalNotifier.stop();
    }
    if (s == SessionStatus.signedIn && _lastStatus != SessionStatus.signedIn) {
      // Hesapta kayıtlı dil (web ile aynı) bu telefondakinden farklıysa onu kullan
      _locale.applyAccount(_session.user?.lang);
      // Bildirimler: profildeki anahtar (varsayılan açık); kapatıldıysa bu cihaz bildirim almaz
      PushPrefs.enabled().then((on) {
        if (on && _session.status == SessionStatus.signedIn) {
          PushService.start(
            _session,
            enabled: true,
            apiBase: widget.config.apiBase,
          );
        }
      });
      LocalNotifier.start(_session, baseUrl: widget.config.apiBase);
      // Debug: bildirim dokunmasını taklit et (--dart-define=ARCON_TEST_OPEN_TALK=<kanal id>)
      const testCh = int.fromEnvironment('ARCON_TEST_OPEN_TALK');
      if (kDebugMode && testCh > 0) {
        Future.delayed(
          const Duration(seconds: 2),
          () => PushService.requestOpenTalk(testCh),
        );
      }
      _flushDeepLink();
    }
    _lastStatus = s;
  }

  /// Bildirime dokunuldu, ARCONNECT ekranı açık değil (Club) → ARCONNECT'i aç; sohbeti o açar.
  void _openTalkFromPush(int channelId) {
    // Club: sohbet ve arama ayrı ARCONNECT uygulamasında
    openExternalApp(ExternalApp.arconnect);
  }

  /// Modül bildirimine dokunuldu (ör. Arcon Asistan onay bekliyor): derin bağlantıyla aynı yoldan açılır.
  /// Oturum ya da açılış ekranı hazır değilse bekler.
  void _openModuleFromPush(String key) {
    _pendingDeepLink.setModule(key);
    _flushDeepLink();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSub?.cancel();
    AppLang.notifier.removeListener(_onLang);
    _session.removeListener(_onSession);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = AppLang.code;
    return ArconLocaleScope(
      controller: _locale,
      child: ArconThemeScope(
        controller: _theme,
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: _theme,
          builder: (context, mode, _) => MaterialApp(
            navigatorKey: _nav,
            title: widget.config.title,
            debugShowCheckedModeBanner: false,
            theme: _lightTheme,
            darkTheme: _darkTheme,
            themeMode: mode,
            // Tema geçişi anında olsun: varsayılan 200 ms'lik ara renk animasyonu her karede
            // tüm uygulamayı yeniden kurar, koyu temaya geçerken takılmaya yol açıyordu.
            themeAnimationDuration: Duration.zero,
            // Tarih seçici vb. sistem metinleri de uygulama dilinde
            locale: Locale(lang),
            supportedLocales: const [Locale('tr'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            // Dil değişince ekranlar baştan kurulur (önceden hesaplanmış metinler eski dilde kalmasın)
            home: KeyedSubtree(
              key: ValueKey(lang),
              child: ListenableBuilder(
                listenable: _session,
                builder: (context, _) {
                  if (!_splashMinDone ||
                      _session.status == SessionStatus.loading ||
                      !_versionChecked) {
                    return const _Splash();
                  }
                  if (_forceUpdate != null) {
                    return ForceUpdateScreen(
                      config: widget.config,
                      policy: _forceUpdate!,
                    );
                  }
                  return switch (_session.status) {
                    SessionStatus.signedOut => LoginScreen(
                      config: widget.config,
                      session: _session,
                    ),
                    SessionStatus.signedIn => HomeScreen(
                      config: widget.config,
                      session: _session,
                    ),
                    _ => const _Splash(),
                  };
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Açılış: sistem açılış ekranıyla birebir aynı yerde başlar (zıplama yok), sonra
/// yazı hafifçe nefes alır ve altında ince bir yükleme çizgisi belirir.
// Temalar bir kez kurulur (her tema değişiminde yeniden oluşturulmaz)
final ThemeData _lightTheme = arconTheme(Brightness.light, mono: true);
final ThemeData _darkTheme = arconTheme(Brightness.dark, mono: true);

class _Splash extends StatefulWidget {
  const _Splash();

  static const bg = Color(0xFF050608);

  @override
  State<_Splash> createState() => _SplashState();
}

class _SplashState extends State<_Splash> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: _Splash.bg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Üstten hafif ışık (giriş ekranındaki gibi)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -0.9),
                  radius: 1.1,
                  colors: [Color(0x593A4352), Color(0x00050608)],
                ),
              ),
            ),
            Center(
              child: AnimatedBuilder(
                animation: _a,
                builder: (_, child) => Opacity(
                  opacity: reduce
                      ? 1
                      : 0.82 + 0.18 * Curves.easeInOut.transform(_a.value),
                  child: child,
                ),
                child: Semantics(
                  label: tx('ARCON CLUB'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        'ARCON',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: arconFontFamily,
                          fontWeight: FontWeight.w800,
                          fontSize: 28,
                          color: Colors.white,
                          letterSpacing: 2.4,
                          height: 1.0,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'CLUB',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: arconFontFamily,
                          fontWeight: FontWeight.w800,
                          fontSize: 28,
                          color: Colors.white,
                          letterSpacing: 2.4,
                          height: 1.0,
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Şirket bildirimi (web sitesinin altbilgisindeki “… iştirakidir” notunun karşılığı)
                      Text(
                        tx('Arcon Kozmetik iştirakidir'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: arconFontFamily,
                          fontWeight: FontWeight.w500,
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.6),
                          letterSpacing: 0.4,
                          height: 1.2,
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
    );
  }
}
