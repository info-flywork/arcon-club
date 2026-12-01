import 'dart:math' as math;

import 'package:flutter/material.dart';

/// ARCON AI işareti: #E558FF → #684BFF degrade küre, parıltı yıldızlar ve eğik yörünge.
///
/// [animated] true ise yörünge yavaş döner, parıltılar hafif nabız yapar
/// (karşılama ekranındaki büyük ikon için).
class ArconAiLogo extends StatelessWidget {
  const ArconAiLogo({super.key, this.size = 40, this.dark, this.animated = false});

  /// Marka — küre / yörünge (#E558FF → #684BFF).
  static const magenta = Color(0xFFE558FF);
  static const violet = Color(0xFF684BFF);
  static const glow = Color(0xFFF0B8FF);

  /// UI vurgusu (onay rozeti vb.).
  static const accent = violet;

  /// Geriye dönük takma adlar.
  static const blue = violet;
  static const cyan = magenta;
  static const blueDeep = violet;
  static const blueGlow = glow;
  static const purple = magenta;
  static const purpleDeep = violet;
  static const purpleGlow = glow;

  final double size;

  /// Verilmezse temadan alınır (kontrast için hafif fark).
  final bool? dark;

  final bool animated;

  @override
  Widget build(BuildContext context) {
    final d = dark ?? Theme.of(context).brightness == Brightness.dark;
    if (animated) return _ArconAiLogoAnimated(size: size, dark: d);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _OrbPainter(dark: d)),
    );
  }
}

class _ArconAiLogoAnimated extends StatefulWidget {
  const _ArconAiLogoAnimated({required this.size, required this.dark});

  final double size;
  final bool dark;

  @override
  State<_ArconAiLogoAnimated> createState() => _ArconAiLogoAnimatedState();
}

class _ArconAiLogoAnimatedState extends State<_ArconAiLogoAnimated> with SingleTickerProviderStateMixin {
  late final AnimationController _tick = AnimationController(vsync: this, duration: const Duration(seconds: 8))..repeat();

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _tick,
      builder: (context, _) {
        final t = _tick.value;
        final breathe = 1 + math.sin(t * math.pi * 2) * 0.025;
        final sparkle = 0.75 + 0.25 * (0.5 + 0.5 * math.sin(t * math.pi * 2 * 1.5));
        return Transform.scale(
          scale: breathe,
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: CustomPaint(
              painter: _OrbPainter(
                dark: widget.dark,
                orbitTurn: t,
                sparkle: sparkle,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _OrbPainter extends CustomPainter {
  _OrbPainter({required this.dark, this.orbitTurn = 0, this.sparkle = 1});
  final bool dark;

  /// 0→1 tam tur
  final double orbitTurn;

  /// Parıltı opaklık çarpanı (0.75–1)
  final double sparkle;

  /// Kavisli dört köşeli parıltı yıldızı
  static Path _sparkle(Offset c, double r) {
    final k = r * 0.22; // bel inceliği
    return Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + k, c.dy - k, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + k, c.dy + k, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - k, c.dy + k, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - k, c.dy - k, c.dx, c.dy - r)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    if (s <= 0) return;
    final c = Offset(size.width / 2, size.height / 2);
    final orbR = s * 0.36;
    final orb = Rect.fromCircle(center: c, radius: orbR);
    final tilt = -0.42 + orbitTurn * math.pi * 2;

    final orbitShader = SweepGradient(
      colors: const [
        ArconAiLogo.glow,
        ArconAiLogo.magenta,
        ArconAiLogo.violet,
        ArconAiLogo.magenta,
        ArconAiLogo.glow,
      ],
    ).createShader(Rect.fromCircle(center: c, radius: s * 0.5));

    final orbit = Rect.fromCenter(center: c, width: s * 0.98, height: s * 0.36);
    final backPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.045
      ..strokeCap = StrokeCap.round
      ..color = ArconAiLogo.glow.withValues(alpha: 0.4);
    final frontPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.045
      ..strokeCap = StrokeCap.round
      ..shader = orbitShader;

    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(tilt);
    canvas.translate(-c.dx, -c.dy);
    canvas.drawArc(orbit, math.pi, math.pi, false, backPaint);
    canvas.restore();

    // Küre: #E558FF → #684BFF
    canvas.drawCircle(
      c,
      orbR,
      Paint()
        ..shader = LinearGradient(
          begin: const Alignment(-0.85, -0.9),
          end: const Alignment(0.95, 0.85),
          colors: const [
            ArconAiLogo.magenta,
            ArconAiLogo.violet,
          ],
        ).createShader(orb),
    );

    // Üst parlaklık (cam hissi)
    canvas.drawCircle(
      c + Offset(-orbR * 0.28, -orbR * 0.32),
      orbR * 0.38,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: dark ? 0.45 : 0.55),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c + Offset(-orbR * 0.28, -orbR * 0.32), radius: orbR * 0.38)),
    );

    final star = Colors.white;
    final a = sparkle.clamp(0.0, 1.0);
    canvas.drawPath(
      _sparkle(c + Offset(-s * 0.02, s * 0.02), orbR * 0.62),
      Paint()..color = star.withValues(alpha: a),
    );
    canvas.drawPath(
      _sparkle(c + Offset(orbR * 0.5, -orbR * 0.5), orbR * 0.2),
      Paint()..color = star.withValues(alpha: (0.55 + a * 0.45).clamp(0.0, 1.0)),
    );

    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(tilt);
    canvas.translate(-c.dx, -c.dy);
    canvas.drawArc(orbit, 0, math.pi, false, frontPaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OrbPainter old) =>
      old.dark != dark || old.orbitTurn != orbitTurn || old.sparkle != sparkle;
}
