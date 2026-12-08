import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 将规范音源 ID 映射为展示名称。
String onlineProviderLabel(String provider) =>
    switch (provider.trim().toLowerCase()) {
      'netease' => '网易云音乐',
      'qq' => 'QQ音乐',
      'kugou' => '酷狗音乐',
      'kuwo' => '酷我音乐',
      'migu' => '咪咕音乐',
      'bilibili' => 'Bilibili',
      'spotify' => 'Spotify',
      'apple' => 'Apple Music',
      'joox' => 'JOOX',
      'fivesing' => '5sing',
      'qianqian' => '千千音乐',
      'soda' => '汽水音乐',
      'jamendo' => 'Jamendo',
      _ => provider.trim().isEmpty ? '未知音源' : provider,
    };

/// 用紧凑矢量徽标指示歌曲所属在线音源。
class OnlineProviderIcon extends StatelessWidget {
  const OnlineProviderIcon({required this.provider, this.size = 16, super.key});

  final String provider;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: '音源：${onlineProviderLabel(provider)}',
      excludeFromSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _OnlineProviderIconPainter(
            provider: provider.trim().toLowerCase(),
            fallbackBackground: colorScheme.secondaryContainer,
            fallbackForeground: colorScheme.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}

class _OnlineProviderIconPainter extends CustomPainter {
  const _OnlineProviderIconPainter({
    required this.provider,
    required this.fallbackBackground,
    required this.fallbackForeground,
  });

  final String provider;
  final Color fallbackBackground;
  final Color fallbackForeground;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    switch (provider) {
      case 'netease':
        _paintCircleBase(canvas, s, const Color(0xFFE60026));
        _paintNeteaseGlyph(canvas, s);
      case 'qq':
        _paintCircleBase(canvas, s, const Color(0xFF26C16C));
        _paintQqGlyph(canvas, s);
      case 'kugou':
        _paintCircleBase(canvas, s, const Color(0xFF0090FF));
        _paintKugouGlyph(canvas, s);
      case 'kuwo':
        _paintCircleBase(canvas, s, const Color(0xFFFFAE00));
        _paintKuwoGlyph(canvas, s);
      case 'migu':
        _paintCircleBase(canvas, s, const Color(0xFFE50056));
        _paintMiguGlyph(canvas, s);
      case 'bilibili':
        _paintBilibili(canvas, s);
      case 'spotify':
        _paintCircleBase(canvas, s, const Color(0xFF1DB954));
        _paintSpotifyGlyph(canvas, s);
      case 'apple':
        _paintRoundedBase(canvas, s, const Color(0xFFFA243C));
        _paintAppleGlyph(canvas, s);
      case 'joox':
        _paintCircleBase(canvas, s, const Color(0xFF182026));
        _paintJooxGlyph(canvas, s);
      case 'fivesing':
        _paintRoundedBase(canvas, s, const Color(0xFF39B54A));
        _paintFivesingGlyph(canvas, s);
      case 'qianqian':
        _paintCircleBase(canvas, s, const Color(0xFF1976D2));
        _paintQianqianGlyph(canvas, s);
      case 'soda':
        _paintCircleBase(canvas, s, const Color(0xFF14181F));
        _paintSodaGlyph(canvas, s);
      case 'jamendo':
        _paintRoundedBase(canvas, s, const Color(0xFFD81B60));
        _paintJamendoGlyph(canvas, s);
      default:
        _paintCircleBase(canvas, s, fallbackBackground);
        _paintFallbackGlyph(canvas, s, fallbackForeground);
    }
  }

  void _paintCircleBase(Canvas canvas, double s, Color color) {
    canvas.drawCircle(Offset(s / 2, s / 2), s * 0.48, Paint()..color = color);
  }

  void _paintRoundedBase(Canvas canvas, double s, Color color) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.04, s * 0.04, s * 0.92, s * 0.92),
        Radius.circular(s * 0.24),
      ),
      Paint()..color = color,
    );
  }

  Paint _strokePaint(double s, Color color, {double widthFactor = 0.11}) =>
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * widthFactor
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

  void _paintNeteaseGlyph(Canvas canvas, double s) {
    final path = Path()
      ..moveTo(s * 0.56, s * 0.24)
      ..lineTo(s * 0.52, s * 0.62)
      ..arcToPoint(
        Offset(s * 0.34, s * 0.59),
        radius: Radius.circular(s * 0.11),
      )
      ..arcToPoint(
        Offset(s * 0.56, s * 0.41),
        radius: Radius.circular(s * 0.19),
      )
      ..arcToPoint(
        Offset(s * 0.72, s * 0.58),
        radius: Radius.circular(s * 0.15),
      )
      ..arcToPoint(
        Offset(s * 0.45, s * 0.76),
        radius: Radius.circular(s * 0.23),
      )
      ..arcToPoint(
        Offset(s * 0.26, s * 0.56),
        radius: Radius.circular(s * 0.21),
      );
    canvas.drawPath(path, _strokePaint(s, Colors.white, widthFactor: 0.095));
  }

  void _paintQqGlyph(Canvas canvas, double s) {
    final noteHead = Paint()..color = const Color(0xFFFFE200);
    canvas.save();
    canvas.translate(s * 0.41, s * 0.65);
    canvas.rotate(-0.35);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: s * 0.24, height: s * 0.17),
      noteHead,
    );
    canvas.restore();

    final stem = Path()
      ..moveTo(s * 0.50, s * 0.63)
      ..lineTo(s * 0.50, s * 0.27)
      ..quadraticBezierTo(s * 0.68, s * 0.31, s * 0.69, s * 0.44);
    canvas.drawPath(stem, _strokePaint(s, Colors.white, widthFactor: 0.10));
  }

  void _paintKugouGlyph(Canvas canvas, double s) {
    final path = Path()
      ..moveTo(s * 0.34, s * 0.26)
      ..lineTo(s * 0.34, s * 0.74)
      ..moveTo(s * 0.66, s * 0.28)
      ..lineTo(s * 0.37, s * 0.50)
      ..lineTo(s * 0.67, s * 0.74);
    canvas.drawPath(path, _strokePaint(s, Colors.white, widthFactor: 0.12));
  }

  void _paintKuwoGlyph(Canvas canvas, double s) {
    final path = Path()
      ..moveTo(s * 0.23, s * 0.34)
      ..lineTo(s * 0.36, s * 0.68)
      ..lineTo(s * 0.50, s * 0.42)
      ..lineTo(s * 0.64, s * 0.68)
      ..lineTo(s * 0.77, s * 0.34);
    canvas.drawPath(path, _strokePaint(s, Colors.white, widthFactor: 0.105));
  }

  void _paintMiguGlyph(Canvas canvas, double s) {
    final path = Path()
      ..moveTo(s * 0.24, s * 0.68)
      ..lineTo(s * 0.32, s * 0.33)
      ..lineTo(s * 0.50, s * 0.58)
      ..lineTo(s * 0.68, s * 0.33)
      ..lineTo(s * 0.76, s * 0.68);
    canvas.drawPath(path, _strokePaint(s, Colors.white, widthFactor: 0.105));
  }

  void _paintBilibili(Canvas canvas, double s) {
    const pink = Color(0xFFFB7299);
    final antenna = _strokePaint(s, pink, widthFactor: 0.09);
    canvas.drawLine(
      Offset(s * 0.31, s * 0.14),
      Offset(s * 0.42, s * 0.27),
      antenna,
    );
    canvas.drawLine(
      Offset(s * 0.69, s * 0.14),
      Offset(s * 0.58, s * 0.27),
      antenna,
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.10, s * 0.26, s * 0.80, s * 0.60),
        Radius.circular(s * 0.18),
      ),
      Paint()..color = pink,
    );

    final eyePaint = _strokePaint(s, Colors.white, widthFactor: 0.095);
    canvas.drawLine(
      Offset(s * 0.31, s * 0.50),
      Offset(s * 0.38, s * 0.56),
      eyePaint,
    );
    canvas.drawLine(
      Offset(s * 0.69, s * 0.50),
      Offset(s * 0.62, s * 0.56),
      eyePaint,
    );
    canvas.drawLine(
      Offset(s * 0.43, s * 0.68),
      Offset(s * 0.57, s * 0.68),
      _strokePaint(s, Colors.white, widthFactor: 0.08),
    );
  }

  void _paintSpotifyGlyph(Canvas canvas, double s) {
    final wavePaint = _strokePaint(s, Colors.white, widthFactor: 0.085);
    canvas.drawArc(
      Rect.fromLTWH(s * 0.22, s * 0.30, s * 0.56, s * 0.26),
      -math.pi * 0.80,
      math.pi * 0.60,
      false,
      wavePaint,
    );
    canvas.drawArc(
      Rect.fromLTWH(s * 0.26, s * 0.44, s * 0.48, s * 0.22),
      -math.pi * 0.80,
      math.pi * 0.60,
      false,
      wavePaint,
    );
    canvas.drawArc(
      Rect.fromLTWH(s * 0.31, s * 0.58, s * 0.38, s * 0.18),
      -math.pi * 0.80,
      math.pi * 0.60,
      false,
      wavePaint,
    );
  }

  void _paintAppleGlyph(Canvas canvas, double s) {
    final fill = Paint()..color = Colors.white;
    canvas.drawCircle(Offset(s * 0.33, s * 0.69), s * 0.09, fill);
    canvas.drawCircle(Offset(s * 0.64, s * 0.64), s * 0.09, fill);

    final stem = Path()
      ..moveTo(s * 0.40, s * 0.67)
      ..lineTo(s * 0.40, s * 0.31)
      ..lineTo(s * 0.71, s * 0.25)
      ..lineTo(s * 0.71, s * 0.62);
    canvas.drawPath(stem, _strokePaint(s, Colors.white, widthFactor: 0.09));
  }

  void _paintJooxGlyph(Canvas canvas, double s) {
    const neon = Color(0xFF22E564);
    final path = Path()
      ..moveTo(s * 0.58, s * 0.27)
      ..lineTo(s * 0.58, s * 0.59)
      ..arcToPoint(
        Offset(s * 0.33, s * 0.61),
        radius: Radius.circular(s * 0.13),
      );
    canvas.drawPath(path, _strokePaint(s, neon, widthFactor: 0.12));
    canvas.drawCircle(
      Offset(s * 0.38, s * 0.36),
      s * 0.065,
      Paint()..color = neon,
    );
  }

  void _paintFivesingGlyph(Canvas canvas, double s) {
    final path = Path()
      ..moveTo(s * 0.65, s * 0.27)
      ..lineTo(s * 0.37, s * 0.27)
      ..lineTo(s * 0.35, s * 0.48)
      ..quadraticBezierTo(s * 0.66, s * 0.44, s * 0.65, s * 0.62)
      ..quadraticBezierTo(s * 0.64, s * 0.75, s * 0.35, s * 0.71);
    canvas.drawPath(path, _strokePaint(s, Colors.white, widthFactor: 0.105));
  }

  void _paintQianqianGlyph(Canvas canvas, double s) {
    final arch = _strokePaint(s, Colors.white, widthFactor: 0.095);
    canvas.drawArc(
      Rect.fromLTWH(s * 0.24, s * 0.26, s * 0.52, s * 0.48),
      math.pi,
      math.pi,
      false,
      arch,
    );
    final cup = Paint()..color = Colors.white;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.21, s * 0.50, s * 0.14, s * 0.22),
        Radius.circular(s * 0.06),
      ),
      cup,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.65, s * 0.50, s * 0.14, s * 0.22),
        Radius.circular(s * 0.06),
      ),
      cup,
    );
  }

  void _paintSodaGlyph(Canvas canvas, double s) {
    const mint = Color(0xFF00E5B0);
    canvas.drawCircle(
      Offset(s * 0.41, s * 0.65),
      s * 0.10,
      Paint()..color = mint,
    );
    final stem = Path()
      ..moveTo(s * 0.49, s * 0.64)
      ..lineTo(s * 0.49, s * 0.28)
      ..quadraticBezierTo(s * 0.66, s * 0.30, s * 0.69, s * 0.42);
    canvas.drawPath(stem, _strokePaint(s, mint, widthFactor: 0.10));
    canvas.drawCircle(
      Offset(s * 0.33, s * 0.35),
      s * 0.055,
      Paint()..color = const Color(0xFFFF4D8D),
    );
  }

  void _paintJamendoGlyph(Canvas canvas, double s) {
    final wave = Path()
      ..moveTo(s * 0.22, s * 0.58)
      ..quadraticBezierTo(s * 0.38, s * 0.26, s * 0.50, s * 0.50)
      ..quadraticBezierTo(s * 0.62, s * 0.74, s * 0.78, s * 0.42);
    canvas.drawPath(wave, _strokePaint(s, Colors.white, widthFactor: 0.11));
  }

  void _paintFallbackGlyph(Canvas canvas, double s, Color color) {
    final paint = _strokePaint(s, color, widthFactor: 0.10);
    canvas.drawLine(
      Offset(s * 0.31, s * 0.42),
      Offset(s * 0.31, s * 0.68),
      paint,
    );
    canvas.drawLine(
      Offset(s * 0.50, s * 0.30),
      Offset(s * 0.50, s * 0.70),
      paint,
    );
    canvas.drawLine(
      Offset(s * 0.69, s * 0.46),
      Offset(s * 0.69, s * 0.66),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _OnlineProviderIconPainter oldDelegate) =>
      oldDelegate.provider != provider ||
      oldDelegate.fallbackBackground != fallbackBackground ||
      oldDelegate.fallbackForeground != fallbackForeground;
}
