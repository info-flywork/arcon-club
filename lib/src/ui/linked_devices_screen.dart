import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../api/api_client.dart';
import '../auth/session_controller.dart';
import '../i18n/i18n.dart';
import 'theme.dart';

/// Bağlı bir oturum (web / mobil) — `GET /api/v1/linked_devices`.
class LinkedDevice {
  const LinkedDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.lastSeenLabel,
    this.location = '',
    this.thisDevice = false,
  });

  factory LinkedDevice.fromJson(Map<String, dynamic> j) => LinkedDevice(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? j['device_name'] ?? tx('Cihaz')}',
        platform: '${j['platform'] ?? j['app'] ?? ''}',
        lastSeenLabel: '${j['last_seen_label'] ?? j['last_seen'] ?? ''}',
        location: '${j['location'] ?? ''}',
        thisDevice: j['this_device'] == true,
      );

  final String id;
  final String name;
  final String platform;
  final String lastSeenLabel;
  final String location;
  final bool thisDevice;
}

/// Yalnızca ARCON web girişi QR biçimleri kabul edilir (alakasız QR sunucuya gitmez).
bool looksLikeArconLoginQr(String raw) {
  final s = raw.trim();
  return RegExp(r'^arcon-login:[a-f0-9]{32}$', caseSensitive: false).hasMatch(s) ||
      RegExp(r'^[a-f0-9]{32}$', caseSensitive: false).hasMatch(s) ||
      RegExp(r'[?&]arcon_qr=[a-f0-9]{32}', caseSensitive: false).hasMatch(s);
}

class _Palette {
  _Palette(BuildContext context) : dark = Theme.of(context).brightness == Brightness.dark;
  final bool dark;
  Color get bg => dark ? const Color(0xFF0F151D) : Colors.white;
  Color get card => dark ? const Color(0xFF1A222D) : const Color(0xFFF4F6F9);
  Color get ink => dark ? const Color(0xFFE8EEF5) : const Color(0xFF111111);
  Color get muted => dark ? const Color(0xFF8B98A8) : const Color(0xFF6B7280);
  Color get line => dark ? const Color(0x14FFFFFF) : const Color(0xFFD7DDE8);
  Color get accent => dark ? Colors.white : const Color(0xFF111111);
  Color get onAccent => dark ? const Color(0xFF111111) : Colors.white;
  static const danger = Color(0xFFDC2626);
}

TextStyle _t(double size, FontWeight w, Color c, {double? height}) =>
    TextStyle(fontFamily: arconFontFamily, fontSize: size, fontWeight: w, color: c, height: height);

void _toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
    content: Text(msg),
    backgroundColor: error ? _Palette.danger : null,
    behavior: SnackBarBehavior.floating,
  ));
}

PreferredSizeWidget _appBar(BuildContext context, _Palette p, String title) => AppBar(
      backgroundColor: p.bg,
      foregroundColor: p.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      leading: IconButton(
        icon: const Icon(CupertinoIcons.chevron_back, size: 20),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      title: Text(title, style: _t(17, FontWeight.w700, p.ink)),
    );

/// Hesap › Bağlı cihazlar: liste → "Cihaz bağla" (QR) → cihaz detayı / çıkış.
class LinkedDevicesScreen extends StatefulWidget {
  const LinkedDevicesScreen({super.key, required this.session});

  final SessionController session;

  static Future<void> open(BuildContext context, SessionController session) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => LinkedDevicesScreen(session: session)));

  @override
  State<LinkedDevicesScreen> createState() => _LinkedDevicesScreenState();
}

class _LinkedDevicesScreenState extends State<LinkedDevicesScreen> {
  List<LinkedDevice> _devices = const [];
  var _loading = true;
  String? _error;

  ArconApi get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _api.listLinkedDevices();
      if (!mounted) return;
      setState(() {
        // Bu telefonun oturumu gösterilmez; yalnızca QR ile bağlanan web / diğer cihazlar.
        _devices = list.map(LinkedDevice.fromJson).where((d) => !d.thisDevice).toList(growable: false);
        _loading = false;
      });
    } on ArconApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _devices = const [];
        _loading = false;
      });
    }
  }

  Future<void> _linkDevice() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => QrLoginScannerScreen(session: widget.session)),
    );
    if (ok != true || !mounted) return;
    await _load();
    // Web tarafı oturumu yoklayarak açar; liste birkaç yüz ms gecikebilir.
    for (var i = 0; i < 3 && mounted && _devices.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (mounted) await _load();
    }
  }

  Future<void> _openDevice(LinkedDevice d) async {
    final revoked = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => LinkedDeviceDetailScreen(session: widget.session, device: d)),
    );
    if (revoked == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = _Palette(context);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: _appBar(context, p, tx('Bağlı cihazlar')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          color: p.accent,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                  child: Column(children: [
                    const Spacer(flex: 2),
                    Icon(CupertinoIcons.qrcode_viewfinder, size: 84, color: p.accent),
                    const SizedBox(height: 24),
                    Text(
                      tx('ARCON paneline QR ile giriş yap'),
                      textAlign: TextAlign.center,
                      style: _t(24, FontWeight.w700, p.ink, height: 1.2),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      tx('Bilgisayarda ARCON giriş sayfasını aç, ekrandaki QR kodu bu telefonla okut. Şifre yazmadan giriş yapılır.'),
                      textAlign: TextAlign.center,
                      style: _t(15, FontWeight.w400, p.muted, height: 1.4),
                    ),
                    if (_loading) ...[
                      const SizedBox(height: 28),
                      const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                    ] else if (_error != null) ...[
                      const SizedBox(height: 28),
                      Text(_error!, textAlign: TextAlign.center, style: _t(14, FontWeight.w400, _Palette.danger)),
                    ] else if (_devices.isNotEmpty) ...[
                      const SizedBox(height: 28),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(tx('Bağlı cihazlar'), style: _t(13, FontWeight.w600, p.muted)),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(14)),
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: [
                          for (var i = 0; i < _devices.length; i++) ...[
                            if (i > 0) Divider(height: 1, thickness: 0.6, indent: 64, color: p.line),
                            _DeviceRow(device: _devices[i], onTap: () => _openDevice(_devices[i])),
                          ],
                        ]),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(tx('Çıkış yapmak istediğin cihaza dokun.'), style: _t(13, FontWeight.w400, p.muted)),
                      ),
                    ],
                    const Spacer(flex: 3),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton.icon(
                        onPressed: _linkDevice,
                        style: FilledButton.styleFrom(
                          backgroundColor: p.accent,
                          foregroundColor: p.onAccent,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                          textStyle: _t(16, FontWeight.w700, p.onAccent),
                        ),
                        icon: const Icon(CupertinoIcons.qrcode, size: 20),
                        label: Text(tx('Cihaz bağla')),
                      ),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.device, required this.onTap});
  final LinkedDevice device;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = _Palette(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(children: [
          _DeviceGlyph(name: device.name, platform: device.platform, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(device.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(16, FontWeight.w600, p.ink)),
              const SizedBox(height: 2),
              Text(
                device.lastSeenLabel.isEmpty ? device.platform : device.lastSeenLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _t(13.5, FontWeight.w400, p.muted),
              ),
            ]),
          ),
          Icon(CupertinoIcons.chevron_right, size: 16, color: p.muted),
        ]),
      ),
    );
  }
}

class _DeviceGlyph extends StatelessWidget {
  const _DeviceGlyph({required this.name, required this.platform, this.size = 40});
  final String name;
  final String platform;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = _Palette(context);
    final lower = '${name.toLowerCase()} ${platform.toLowerCase()}';
    final IconData icon;
    if (lower.contains('iphone') || lower.contains('ios') || lower.contains('android')) {
      icon = CupertinoIcons.device_phone_portrait;
    } else if (lower.contains('chrome') ||
        lower.contains('safari') ||
        lower.contains('edge') ||
        lower.contains('firefox') ||
        lower.contains('web')) {
      icon = CupertinoIcons.globe;
    } else {
      icon = CupertinoIcons.desktopcomputer;
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: p.dark ? const Color(0xFF243041) : Colors.white, shape: BoxShape.circle),
      child: Icon(icon, size: size * 0.5, color: p.ink),
    );
  }
}

/// Cihaz bilgileri + "Çıkış yap" (oturumu kapatır).
class LinkedDeviceDetailScreen extends StatefulWidget {
  const LinkedDeviceDetailScreen({super.key, required this.session, required this.device});

  final SessionController session;
  final LinkedDevice device;

  @override
  State<LinkedDeviceDetailScreen> createState() => _LinkedDeviceDetailScreenState();
}

class _LinkedDeviceDetailScreenState extends State<LinkedDeviceDetailScreen> {
  var _busy = false;

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tx('Bu cihazdan çıkış yapılsın mı?')),
        content: Text(tx('{0} üzerindeki ARCON oturumu kapatılacak.', [widget.device.name])),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tx('Vazgeç'))),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: _Palette.danger),
            child: Text(tx('Çıkış yap')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.session.api.revokeLinkedDevice(widget.device.id);
      if (!mounted) return;
      _toast(context, tx('Cihazdan çıkış yapıldı'));
      Navigator.of(context).pop(true);
    } on ArconApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _Palette(context);
    final d = widget.device;
    Widget line(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(children: [
            Text(label, style: _t(15, FontWeight.w400, p.ink)),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                value.replaceAll(RegExp(r'\s+'), ' ').trim(),
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _t(15, FontWeight.w400, p.muted),
              ),
            ),
          ]),
        );
    final rows = <Widget>[
      line(tx('Cihaz adı'), d.name),
      if (d.platform.trim().isNotEmpty) line(tx('Platform'), d.platform),
      if (d.lastSeenLabel.trim().isNotEmpty) line(tx('Son etkinlik'), d.lastSeenLabel),
      if (d.location.trim().isNotEmpty) line(tx('Konum'), d.location),
    ];
    return Scaffold(
      backgroundColor: p.bg,
      appBar: _appBar(context, p, tx('Cihaz bilgileri')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          Center(child: _DeviceGlyph(name: d.name, platform: d.platform, size: 84)),
          const SizedBox(height: 24),
          Container(
            decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(12)),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 0.5, indent: 16, color: p.line),
                rows[i],
              ],
            ]),
          ),
          const SizedBox(height: 18),
          Material(
            color: p.card,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _busy ? null : _logout,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 15),
                child: Center(
                  child: _busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(tx('Çıkış yap'), style: _t(16, FontWeight.w500, _Palette.danger)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Cihaz bağla" → kamera ile web giriş QR'ı okunur ve onaylanır.
class QrLoginScannerScreen extends StatefulWidget {
  const QrLoginScannerScreen({super.key, required this.session});

  final SessionController session;

  @override
  State<QrLoginScannerScreen> createState() => _QrLoginScannerScreenState();
}

class _QrLoginScannerScreenState extends State<QrLoginScannerScreen> {
  final _scanner = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  var _busy = false;
  var _handled = false;
  DateTime _lastWrongToast = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture cap) async {
    if (_busy || _handled) return;
    final raw = cap.barcodes.map((b) => b.rawValue?.trim() ?? '').firstWhere((s) => s.isNotEmpty, orElse: () => '');
    if (raw.isEmpty) return;
    if (!looksLikeArconLoginQr(raw)) {
      // Alakasız QR: sunucuya gönderme, en fazla 3 sn'de bir uyar.
      final now = DateTime.now();
      if (now.difference(_lastWrongToast) > const Duration(seconds: 3)) {
        _lastWrongToast = now;
        _toast(context, tx('Bu bir ARCON giriş QR kodu değil.'), error: true);
      }
      return;
    }

    setState(() {
      _busy = true;
      _handled = true;
    });
    await _scanner.stop();
    try {
      await widget.session.api.approveQrLogin(raw);
      if (!mounted) return;
      _toast(context, tx('Web girişi onaylandı'));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      _toast(context, e is ArconApiException ? e.message : tx('QR okunamadı. Tekrar dene.'), error: true);
      setState(() {
        _busy = false;
        _handled = false;
      });
      await _scanner.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        MobileScanner(
          controller: _scanner,
          onDetect: _onDetect,
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                error.errorCode == MobileScannerErrorCode.permissionDenied
                    ? tx('Kamera izni gerekli. Ayarlar’dan ARCON Club için kamerayı aç.')
                    : tx('Kamera açılamadı.'),
                textAlign: TextAlign.center,
                style: _t(15, FontWeight.w500, Colors.white),
              ),
            ),
          ),
        ),
        IgnorePointer(child: CustomPaint(painter: _ScanFramePainter())),
        if (_busy)
          const ColoredBox(
            color: Color(0x66000000),
            child: Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5)),
          ),
        SafeArea(
          child: Column(children: [
            Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black.withValues(alpha: 0.35),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(CupertinoIcons.xmark, size: 18),
                ),
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 36),
              child: Text(
                tx('ARCON web giriş sayfasındaki QR kodu çerçeveye hizala.'),
                textAlign: TextAlign.center,
                style: _t(14, FontWeight.w500, Colors.white.withValues(alpha: 0.9)),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _ScanFramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.62;
    final left = (size.width - w) / 2;
    final top = (size.height - w) / 2;
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(left, top, w, w), const Radius.circular(18));
    final overlay = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(r)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(overlay, Paint()..color = const Color(0x66000000));

    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    const arm = 28.0;
    void corner(double x, double y, double dx, double dy) {
      canvas.drawLine(Offset(x, y), Offset(x + dx * arm, y), paint);
      canvas.drawLine(Offset(x, y), Offset(x, y + dy * arm), paint);
    }

    corner(left, top, 1, 1);
    corner(left + w, top, -1, 1);
    corner(left, top + w, 1, -1);
    corner(left + w, top + w, -1, -1);
  }

  @override
  bool shouldRepaint(covariant _ScanFramePainter old) => false;
}
