import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../auth/session_controller.dart';
import '../auth/token_store.dart';
import '../config.dart';
import '../push/incoming_callkit.dart';
import '../push/local_notifier.dart';
import '../push/push_prefs.dart';
import '../push/push_service.dart';
import 'external_app.dart';
import '../i18n/i18n.dart';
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

class _ArconAppState extends State<ArconApp> {
  final _theme = ArconThemeController();
  final _locale = ArconLocaleController();
  final _nav = GlobalKey<NavigatorState>();
  SessionStatus? _lastStatus;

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
    ArconCallkit.enabled = widget.config.calls;
    // Dil: telefonda kayıtlı seçim splash sırasında yüklenir; seçim hesaba yazılır
    _locale.load();
    _locale.onSave = (code) async {
      if (_session.status == SessionStatus.signedIn) await _session.api.saveLang(code);
    };
    AppLang.notifier.addListener(_onLang);
    Future.delayed(_minSplash, () {
      if (mounted) setState(() => _splashMinDone = true);
    });
    if (widget.session == null) {
      _session.restore();
    }
    _session.addListener(_onSession);
    PushService.onOpenTalk = _openTalkFromPush;
  }

  /// Dil değişti: açık ekranlar kapanır, uygulama yeni dille baştan kurulur
  /// (ekranlarda önceden hesaplanmış metinler eski dilde kalmasın), dile bağlı önbellek silinir.
  void _onLang() {
    _nav.currentState?.popUntil((r) => r.isFirst);
    _session.api.cache.clear();
    if (mounted) setState(() {});
  }

  /// Çıkış (uygulamadan, webdeki "Çıkış Yap"tan veya oturum süresi dolunca):
  /// üstte açık modül ekranlarını kapat, giriş ekranı görünsün.
  void _onSession() {
    final s = _session.status;
    if (s == SessionStatus.signedOut && _lastStatus == SessionStatus.signedIn) {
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
          PushService.start(_session, enabled: true, apiBase: widget.config.apiBase);
        }
      });
      LocalNotifier.start(_session, baseUrl: widget.config.apiBase);
      // Debug: bildirim dokunmasını taklit et (--dart-define=ARCON_TEST_OPEN_TALK=<kanal id>)
      const testCh = int.fromEnvironment('ARCON_TEST_OPEN_TALK');
      if (kDebugMode && testCh > 0) {
        Future.delayed(const Duration(seconds: 2), () => PushService.requestOpenTalk(testCh));
      }
    }
    _lastStatus = s;
  }

  /// Bildirime dokunuldu, ARCONNECT ekranı açık değil (Club) → ARCONNECT'i aç; sohbeti o açar.
  void _openTalkFromPush(int channelId) {
    // Club: sohbet ve arama ayrı ARCONNECT uygulamasında
    openExternalApp(ExternalApp.arconnect);
  }


  @override
  void dispose() {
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
                builder: (context, _) => switch (_session.status) {
                  _ when !_splashMinDone => const _Splash(),
                  SessionStatus.loading => const _Splash(),
                  SessionStatus.signedOut => LoginScreen(
                    config: widget.config,
                    session: _session,
                  ),
                  SessionStatus.signedIn => HomeScreen(
                    config: widget.config,
                    session: _session,
                  ),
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
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat(reverse: true);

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
                  opacity: reduce ? 1 : 0.82 + 0.18 * Curves.easeInOut.transform(_a.value),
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
