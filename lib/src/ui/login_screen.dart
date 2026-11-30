import 'dart:io' show Platform;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

import '../i18n/i18n.dart';
import '../api/api_client.dart';
import '../auth/phone_verifier.dart';
import '../auth/session_controller.dart';
import '../config.dart';
import 'mono.dart';
import 'phone_tr.dart';

part 'register_screen.dart';

/// ARCON Club girişi — ARCONNECT uygulamasındaki (original-arconnect) giriş ekranının aynısı:
/// kullanıcı adı / e-posta + şifre, Microsoft hesabı ve telefon (SMS kodu). Web paneliyle aynı hesap.
/// Club'a özel: başlık ARCON CLUB, "Kayıt ol".
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.config,
    required this.session,
    this.phoneVerifier,
  });

  final ArconAppConfig config;
  final SessionController session;

  /// Telefonla girişte SMS adımı (varsayılan: Firebase; testte sahtesi verilir)
  final PhoneVerifier? phoneVerifier;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(vsync: this, duration: const Duration(milliseconds: 980));
  final _form = GlobalKey<FormState>();
  final _login = TextEditingController();
  final _password = TextEditingController();
  final _phone = TextEditingController();
  final _smsCode = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  bool _phoneOpen = false;
  bool _phoneCodeSent = false;
  String? _error;
  String? _phoneHint;

  /// Club şimdilik Türkçe (arcon_app.dart: locale tr); çeviriler ARCONNECT ile aynı kalsın diye tutuluyor.
  String l10n(String tr, {String? en, String? fr}) => _t(context, tr, en: en, fr: fr);

  String get _deviceName => '${Platform.operatingSystem} · ${widget.config.title}';

  /// Microsoft dönüş şeması — sunucudaki ARCON_AUTH_APP_RETURN ile aynı.
  String get _authScheme => widget.config.appKey == 'club' ? 'arconclub' : 'arconnect';

  @override
  void initState() {
    super.initState();
    _enter.forward();
  }

  @override
  void dispose() {
    _enter.dispose();
    _login.dispose();
    _password.dispose();
    _phone.dispose();
    _smsCode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.login(_login.text, _password.text, deviceName: _deviceName);
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loginMicrosoft() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final url = Uri.parse('${widget.config.apiBase}auth_microsoft.php').replace(
        queryParameters: {'app': widget.config.appKey},
      );
      final result = await FlutterWebAuth2.authenticate(
        url: url.toString(),
        callbackUrlScheme: _authScheme,
      );
      final returned = Uri.parse(result);
      final err = returned.queryParameters['error'];
      if (err != null && err.isNotEmpty) {
        if (mounted) setState(() => _error = err);
        return;
      }
      final code = returned.queryParameters['code']?.trim() ?? '';
      if (code.isEmpty) {
        if (mounted) setState(() => _error = l10n(tx('Microsoft girişinden kod alınamadı.'), en: tx('No authorization code received from Microsoft sign-in.'), fr: tx('Aucun code d\'autorisation reçu de la connexion Microsoft.')));
        return;
      }
      await widget.session.loginWithCode(code, deviceName: _deviceName);
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('CANCELED') || msg.contains('canceled') || msg.contains('cancelled')) {
        // Kullanıcı tarayıcıyı kapattı — hata gösterme.
      } else if (mounted) {
        setState(() => _error = l10n(tx('Microsoft girişi tamamlanamadı.'), en: tx('Microsoft sign-in could not be completed.'), fr: tx('La connexion Microsoft n\'a pas pu aboutir.')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Sunucuya giden numara: 0 + 10 hane (ör. 05305282918); eksikse boş
  String get _phoneDigits {
    final d = PhoneTR.digits(_phone.text);
    return d.length == 10 ? '0$d' : '';
  }

  /// SMS'i webdeki gibi Firebase gönderir: önce numara ARCON'da onaylı mı (api/v1/phone_check), sonra Firebase SMS'i.
  late final PhoneVerifier _verifier = widget.phoneVerifier ?? FirebasePhoneVerifier();

  Future<void> _sendPhoneCode() async {
    if (_busy) return;
    final phone = _phoneDigits;
    if (phone.isEmpty) {
      setState(() {
        _error = null;
        _phoneHint = l10n(tx('Cep telefonu numaranı 533 123 45 67 biçiminde gir.'), en: tx('Enter your mobile number as 533 123 45 67.'), fr: tx('Entrez votre numéro au format 533 123 45 67.'));
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _phoneHint = null;
    });
    try {
      final e164 = await widget.session.api.phoneCheck(phone);
      final autoToken = await _verifier.sendCode(e164);
      if (autoToken != null) {
        // Android SMS'i kendisi okudu: kod girmeden giriş
        await _finishPhone(autoToken);
        return;
      }
      if (mounted) {
        setState(() {
          _phoneCodeSent = true;
          _phoneHint = l10n(tx('{0} numarasına 6 haneli kod gönderildi.', [PhoneTR.format(phone)]),
              en: tx('A 6-digit code was sent to {0}.', [PhoneTR.format(phone)]), fr: tx('Un code à 6 chiffres a été envoyé au {0}.', [PhoneTR.format(phone)]));
        });
      }
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _phoneHint = e.message);
    } on PhoneVerifyException catch (e) {
      if (mounted) setState(() => _phoneHint = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyPhone() async {
    if (_busy) return;
    final code = _smsCode.text.trim();
    if (_phoneDigits.isEmpty || code.length != 6) {
      setState(() => _phoneHint = l10n(tx('Telefon ve 6 haneli SMS kodu gerekli.'), en: tx('Phone number and the 6-digit SMS code are required.'), fr: tx('Le numéro et le code SMS à 6 chiffres sont requis.')));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _phoneHint = null;
    });
    try {
      await _finishPhone(await _verifier.verify(code));
    } on PhoneVerifyException catch (e) {
      if (mounted) setState(() => _phoneHint = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Firebase'in verdiği kimlik belgesiyle ARCON oturumu; Firebase oturumu hemen kapatılır.
  Future<void> _finishPhone(String idToken) async {
    try {
      await widget.session.loginWithFirebase(idToken, deviceName: _deviceName);
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _phoneHint = e.message);
    } finally {
      await _verifier.reset();
    }
  }

  /// Kayıt ekranı; kayıt başarılıysa kullanıcı adını giriş alanına yazar.
  Future<void> _openRegister() async {
    final username = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => RegisterScreen(session: widget.session)),
    );
    if (!mounted || username == null) return;
    setState(() {
      _error = null;
      _login.text = username;
      _password.clear();
    });
  }

  @override
  Widget build(BuildContext context) => _buildConnect();

  Widget _buildConnect() {
    final theme = Theme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Theme(
        data: theme.copyWith(
          brightness: Brightness.dark,
          textSelectionTheme: const TextSelectionThemeData(cursorColor: Colors.white, selectionColor: Color(0x44FFFFFF)),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0x14FFFFFF),
            labelStyle: const TextStyle(color: Color(0xB3FFFFFF), fontWeight: FontWeight.w500),
            floatingLabelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            prefixIconColor: const Color(0xD9FFFFFF),
            suffixIconColor: const Color(0xD9FFFFFF),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Color(0x33FFFFFF))),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Color(0x2EFFFFFF))),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Colors.white, width: 1.4)),
            errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Color(0xFFFF8A80))),
            focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Color(0xFFFF8A80))),
          ),
        ),
        child: Scaffold(
          backgroundColor: const Color(0xFF050608),
          body: Stack(
            children: [
              const Positioned.fill(child: _ConnectGlow()),
              SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(22, 28, 22, 28 + MediaQuery.paddingOf(context).bottom),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: AnimatedBuilder(
                        animation: _enter,
                        builder: (context, _) {
                          return Form(
                            key: _form,
                            child: AutofillGroup(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _rise(
                                    0.0,
                                    Column(
                                      children: [
                                        Text(
                                          tx('ARCON CLUB'),
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 28,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.2,
                                            height: 1.1,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          l10n(tx('Arcon Kozmetik Dijital Kültür Platformu'),
                                              en: tx('Arcon Cosmetics digital culture platform'),
                                              fr: tx('Plateforme de culture numérique Arcon Kozmetik')),
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.55),
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                            letterSpacing: 0.2,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 28),
                                  _rise(0.12, _glassCard(theme)),
                                  const SizedBox(height: 18),
                                  _rise(0.2, _registerLink()),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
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

  Widget _registerLink() => Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            l10n(tx('Hesabın yok mu? '), en: tx("Don't have an account? "), fr: tx('Pas encore de compte ? ')),
            style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13.5, fontWeight: FontWeight.w500),
          ),
          GestureDetector(
            onTap: _busy ? null : _openRegister,
            child: Text(
              l10n(tx('Kayıt ol'), en: tx('Register'), fr: tx("S'inscrire")),
              style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700, decoration: TextDecoration.underline, decorationColor: Color(0x99FFFFFF)),
            ),
          ),
        ],
      );

  Widget _rise(double start, Widget child) {
    final t = Curves.easeOutCubic.transform(((_enter.value - start) / (1 - start)).clamp(0.0, 1.0));
    return Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, (1 - t) * 22), child: child),
    );
  }

  Widget _glassCard(ThemeData theme) {
    final requiredField = l10n(tx('Bu alan gerekli'), en: tx('This field is required'), fr: tx('Ce champ est obligatoire'));
    final passwordRequired = l10n(tx('Şifre gerekli'), en: tx('Password is required'), fr: tx('Le mot de passe est requis'));
    final showPw = l10n(tx('Şifreyi göster'), en: tx('Show password'), fr: tx('Afficher le mot de passe'));
    final hidePw = l10n(tx('Şifreyi gizle'), en: tx('Hide password'), fr: tx('Masquer le mot de passe'));
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
          decoration: BoxDecoration(
            color: const Color(0x1AFFFFFF),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: const Color(0x33FFFFFF)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _login,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                autofillHints: const [AutofillHints.username, AutofillHints.email],
                keyboardType: TextInputType.emailAddress,
                keyboardAppearance: Brightness.dark,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l10n(tx('Kullanıcı adı veya e-posta'), en: tx('Username or email'), fr: tx('Nom d\'utilisateur ou e-mail')),
                  prefixIcon: const Icon(Icons.person_outline),
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? requiredField : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                obscureText: _obscure,
                keyboardAppearance: Brightness.dark,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: l10n(tx('Şifre'), en: tx('Password'), fr: tx('Mot de passe')),
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: _obscure ? showPw : hidePw,
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                validator: (v) => (v == null || v.isEmpty) ? passwordRequired : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 16),
              _ConnectButton(busy: _busy, onPressed: _submit),
              const SizedBox(height: 18),
              _altDivider(dark: true),
              const SizedBox(height: 14),
              _msButton(dark: true),
              const SizedBox(height: 10),
              _phoneToggle(dark: true),
              if (_phoneOpen) ...[
                const SizedBox(height: 12),
                _phonePanel(dark: true),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _altDivider({required bool dark}) {
    final line = dark ? const Color(0x33FFFFFF) : _Web.line;
    final label = dark ? const Color(0x99FFFFFF) : _Web.muted;
    return Row(children: [
      Expanded(child: Divider(color: line, height: 1)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text(l10n('ya da', en: 'or', fr: 'ou'), style: TextStyle(color: label, fontSize: 13, fontWeight: FontWeight.w500)),
      ),
      Expanded(child: Divider(color: line, height: 1)),
    ]);
  }

  Widget _msButton({required bool dark}) {
    final border = dark ? const Color(0x47FFFFFF) : _Web.line;
    final bg = dark ? const Color(0x14FFFFFF) : const Color(0x0AFFFFFF);
    final fg = dark ? Colors.white : _Web.ink;
    return SizedBox(
      height: 48,
      child: OutlinedButton(
        onPressed: _busy ? null : _loginMicrosoft,
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          backgroundColor: bg,
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(dark ? 16 : 14)),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const _MicrosoftLogo(size: 18),
          const SizedBox(width: 10),
          Text(
            l10n(tx('Microsoft hesabı ile giriş yap'), en: tx('Sign in with Microsoft'), fr: tx('Se connecter avec Microsoft')),
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: fg),
          ),
        ]),
      ),
    );
  }

  Widget _phoneToggle({required bool dark}) {
    final border = dark ? const Color(0x47FFFFFF) : _Web.line;
    final bg = dark ? const Color(0x14FFFFFF) : const Color(0x0AFFFFFF);
    final fg = dark ? Colors.white : _Web.ink;
    return SizedBox(
      height: 48,
      child: OutlinedButton(
        onPressed: _busy
            ? null
            : () => setState(() {
                  _phoneOpen = !_phoneOpen;
                  _phoneHint = null;
                }),
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          backgroundColor: bg,
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(dark ? 16 : 14)),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.smartphone_outlined, size: 20, color: fg),
          const SizedBox(width: 10),
          Text(
            l10n(tx('Telefon numarası ile giriş yap'), en: tx('Sign in with phone number'), fr: tx('Se connecter avec le numéro de téléphone')),
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: fg),
          ),
        ]),
      ),
    );
  }

  Widget _phonePanel({required bool dark}) {
    final hintColor = dark ? const Color(0xB3FFFFFF) : _Web.muted;
    final fieldStyle = TextStyle(color: dark ? Colors.white : _Web.ink, fontWeight: FontWeight.w600, fontSize: 15);
    final mobileLabel = l10n(tx('Cep telefonu'), en: tx('Mobile phone'), fr: tx('Téléphone mobile'));
    final smsLabel = l10n(tx('SMS kodu'), en: tx('SMS code'), fr: tx('Code SMS'));
    InputDecoration deco(String label, {String? hint, bool phoneIcon = false}) {
      if (dark) {
        return InputDecoration(
          labelText: label,
          hintText: hint,
          prefixIcon: phoneIcon ? const Icon(Icons.phone_iphone_outlined) : const Icon(Icons.sms_outlined),
        );
      }
      return InputDecoration(
        hintText: hint ?? label,
        hintStyle: _Web.text(15, color: const Color(0xFF6B7785)),
        filled: true,
        fillColor: _Web.paper,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: _Web.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: _Web.line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: _Web.accent, width: 1.4)),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_phoneHint != null) ...[
        Text(_phoneHint!, style: TextStyle(color: hintColor, fontSize: 13, fontWeight: FontWeight.w500, height: 1.35)),
        const SizedBox(height: 10),
      ],
      TextField(
        controller: _phone,
        style: fieldStyle,
        keyboardType: TextInputType.number,
        keyboardAppearance: dark ? Brightness.dark : Brightness.light,
        autocorrect: false,
        enabled: !_busy,
        autofillHints: const [AutofillHints.telephoneNumberNational],
        // Webdeki gibi: 533 123 45 67 (10 rakam + 3 boşluk)
        inputFormatters: const [PhoneTRFormatter()],
        maxLength: 13,
        decoration: deco(mobileLabel, hint: '533 123 45 67', phoneIcon: true).copyWith(counterText: ''),
      ),
      if (_phoneCodeSent) ...[
        const SizedBox(height: 10),
        TextField(
          controller: _smsCode,
          style: fieldStyle,
          keyboardType: TextInputType.number,
          keyboardAppearance: dark ? Brightness.dark : Brightness.light,
          maxLength: 6,
          autocorrect: false,
          enabled: !_busy,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: deco(smsLabel, hint: '••••••').copyWith(counterText: ''),
          onSubmitted: (_) => _verifyPhone(),
        ),
      ],
      const SizedBox(height: 12),
      SizedBox(
        height: 46,
        child: FilledButton(
          onPressed: _busy ? null : (_phoneCodeSent ? _verifyPhone : _sendPhoneCode),
          style: FilledButton.styleFrom(
            backgroundColor: dark ? Colors.white : _Web.accent,
            foregroundColor: dark ? Colors.black : Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(dark ? 14 : 14)),
          ),
          child: _busy
              ? SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: dark ? Colors.black : Colors.white),
                )
              : Text(
                  _phoneCodeSent
                      ? l10n(tx('Giriş yap'), en: tx('Sign in'), fr: tx('Se connecter'))
                      : l10n(tx('Kod gönder'), en: tx('Send code'), fr: tx('Envoyer le code')),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                ),
        ),
      ),
      if (_phoneCodeSent) ...[
        const SizedBox(height: 6),
        TextButton(
          onPressed: _busy ? null : _sendPhoneCode,
          child: Text(
            l10n(tx('Kodu tekrar gönder'), en: tx('Resend code'), fr: tx('Renvoyer le code')),
            style: TextStyle(color: dark ? const Color(0xB3FFFFFF) : _Web.green, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ]);
  }
}


/// Basit çeviri: uygulama diline göre (İngilizcesi yerinde verilmediyse sözlükten).
String _t(BuildContext context, String tr, {String? en, String? fr}) => AppLang.isEn ? (en ?? tx(tr)) : tr;

class _MicrosoftLogo extends StatelessWidget {
  const _MicrosoftLogo({this.size = 18});
  final double size;

  @override
  Widget build(BuildContext context) {
    final gap = size * 0.1;
    final cell = (size - gap) / 2;
    return SizedBox(
      width: size,
      height: size,
      child: Column(
        children: [
          Row(children: [
            _sq(cell, const Color(0xFFF25022)),
            SizedBox(width: gap),
            _sq(cell, const Color(0xFF7FBA00)),
          ]),
          SizedBox(height: gap),
          Row(children: [
            _sq(cell, const Color(0xFF00A4EF)),
            SizedBox(width: gap),
            _sq(cell, const Color(0xFFFFB900)),
          ]),
        ],
      ),
    );
  }

  Widget _sq(double s, Color c) => Container(width: s, height: s, color: c);
}

/// Webin giriş sayfasının renkleri ve yazısı (index.php :root)
abstract final class _Web {
  static const ink = Color(0xFFE8EEF5);
  static const muted = Color(0xFF8B98A8);
  static const line = Color(0x1AFFFFFF);
  static const paper = Color(0xFF0F141B);
  static const accent = Color(0xFF0F6E56);
  static const green = Color(0xFF6EE7B7);

  static TextStyle text(double size, {double weight = 400, Color color = ink, double? height, double spacing = 0}) => TextStyle(
        fontFamily: 'DMSans',
        fontSize: size,
        fontWeight: FontWeight.values[((weight / 100).round() - 1).clamp(0, 8)],
        fontVariations: [FontVariation('wght', weight)],
        color: color,
        height: height,
        letterSpacing: spacing,
      );
}

class _ConnectGlow extends StatelessWidget {
  const _ConnectGlow();

  @override
  Widget build(BuildContext context) {
    return const Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: Color(0xFF050608)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.6, -0.95),
              radius: 1.05,
              colors: [Color(0xCC3A4352), Color(0x00050608)],
            ),
          ),
        ),
      ],
    );
  }
}

class _ConnectButton extends StatefulWidget {
  const _ConnectButton({required this.busy, required this.onPressed});

  final bool busy;
  final VoidCallback onPressed;

  @override
  State<_ConnectButton> createState() => _ConnectButtonState();
}

class _ConnectButtonState extends State<_ConnectButton> with SingleTickerProviderStateMixin {
  late final AnimationController _sheen = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void initState() {
    super.initState();
    _sheen.repeat();
  }

  @override
  void dispose() {
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _sheen,
      builder: (context, child) {
        final dx = -1.5 + _sheen.value * 3;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment(dx, -0.4),
              end: Alignment(dx + 0.9, 0.5),
              colors: const [Color(0xFFE8EEF3), Color(0xFFFFFFFF), Color(0xFFC9D3DC), Color(0xFFFFFFFF)],
            ),
            boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 22, offset: Offset(0, 10))],
          ),
          child: child,
        );
      },
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.busy ? null : widget.onPressed,
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: 54,
            child: Center(
              child: widget.busy
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0B0D10)),
                    )
                  : Text(
                      _t(context, 'Giriş yap', en: tx('Sign in'), fr: tx('Se connecter')),
                      style: const TextStyle(color: Color(0xFF0B0D10), fontWeight: FontWeight.w800, fontSize: 16),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
