import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import '../i18n/i18n.dart';

/// Telefonla girişte SMS adımı — webdeki gibi Firebase gönderir ve doğrular.
/// Sonuç Firebase kimlik belgesi (ID token); sunucu bunu api/v1/phone_firebase'te imzasıyla kontrol eder.
/// Testte sahtesi verilebilsin diye arayüz.
abstract class PhoneVerifier {
  /// SMS gönderir. Android numarayı otomatik doğrularsa (SMS'i kendisi okur) doğrudan ID token döner;
  /// aksi halde null (kullanıcı kodu girer → [verify]).
  Future<String?> sendCode(String e164);

  /// Girilen SMS koduyla doğrular, ID token döner.
  Future<String> verify(String smsCode);

  /// Firebase oturumunu kapatır (ARCON oturumu ayrıdır; Firebase'de kullanıcı tutulmaz).
  Future<void> reset();
}

/// Hata mesajı kullanıcıya gösterilecek şekilde (Türkçe)
class PhoneVerifyException implements Exception {
  PhoneVerifyException(this.message);
  final String message;
  @override
  String toString() => message;
}

class FirebasePhoneVerifier implements PhoneVerifier {
  String? _verificationId;
  int? _resendToken;
  String? _lastNumber;

  Future<FirebaseAuth> _auth() async {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    final a = FirebaseAuth.instance;
    await a.setLanguageCode('tr');
    return a;
  }

  @override
  Future<String?> sendCode(String e164) async {
    final auth = await _auth();
    final done = Completer<String?>();
    await auth.verifyPhoneNumber(
      phoneNumber: e164,
      timeout: const Duration(seconds: 60),
      // Aynı numaraya tekrar gönderimde Firebase'in yeniden gönderme belirteci
      forceResendingToken: _lastNumber == e164 ? _resendToken : null,
      verificationCompleted: (cred) async {
        // Android: SMS otomatik okundu
        if (done.isCompleted) return;
        try {
          done.complete(await _signIn(auth, cred));
        } catch (e) {
          if (!done.isCompleted) done.completeError(_map(e));
        }
      },
      verificationFailed: (e) {
        if (!done.isCompleted) done.completeError(_map(e));
      },
      codeSent: (id, token) {
        _verificationId = id;
        _resendToken = token;
        _lastNumber = e164;
        if (!done.isCompleted) done.complete(null);
      },
      codeAutoRetrievalTimeout: (id) => _verificationId = id,
    );
    return done.future;
  }

  @override
  Future<String> verify(String smsCode) async {
    final id = _verificationId;
    if (id == null) throw PhoneVerifyException(tx('Önce SMS kodu iste.'));
    final auth = await _auth();
    try {
      return await _signIn(auth, PhoneAuthProvider.credential(verificationId: id, smsCode: smsCode));
    } catch (e) {
      throw _map(e);
    }
  }

  Future<String> _signIn(FirebaseAuth auth, PhoneAuthCredential cred) async {
    final u = await auth.signInWithCredential(cred);
    final token = await u.user?.getIdToken(true);
    if (token == null || token.isEmpty) throw PhoneVerifyException(tx('Telefon doğrulanamadı. Tekrar dene.'));
    return token;
  }

  @override
  Future<void> reset() async {
    _verificationId = null;
    try {
      if (Firebase.apps.isNotEmpty) await FirebaseAuth.instance.signOut();
    } catch (_) {}
  }

  static PhoneVerifyException _map(Object e) {
    if (e is PhoneVerifyException) return e;
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'invalid-verification-code':
          return PhoneVerifyException(tx('Kod hatalı.'));
        case 'session-expired':
        case 'code-expired':
          return PhoneVerifyException(tx('Kodun süresi doldu. Yeni kod iste.'));
        case 'too-many-requests':
          return PhoneVerifyException(tx('Çok fazla deneme yapıldı. Biraz sonra tekrar dene.'));
        case 'quota-exceeded':
          return PhoneVerifyException(tx('SMS sınırına ulaşıldı. Biraz sonra tekrar dene ya da şifrenle giriş yap.'));
        case 'invalid-phone-number':
          return PhoneVerifyException(tx('Telefon numarası geçersiz.'));
        case 'network-request-failed':
          return PhoneVerifyException(tx('Bağlantı hatası. Tekrar dene.'));
        case 'web-context-cancelled':
        case 'web-context-already-presented':
          return PhoneVerifyException(tx('Doğrulama iptal edildi. Tekrar dene.'));
      }
    }
    // Tanınmayan hata: sebebi görülebilsin diye Firebase'in kodu ve açıklaması da gösterilir
    final detail = e is FirebaseAuthException
        ? '${e.code}${(e.message ?? '').isNotEmpty ? ' — ${e.message}' : ''}'
        : e.toString();
    debugPrint('Firebase telefon doğrulama hatası: $detail');
    return PhoneVerifyException(tx('Telefonla giriş şu an yapılamadı ({0}). Şifrenle giriş yapabilirsin.', [detail]));
  }
}
