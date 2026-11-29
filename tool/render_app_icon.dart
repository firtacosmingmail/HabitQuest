// Renders the Perseveo app icon PNGs in assets/icon/ from the same
// geometry as the SVG master (assets/icon/icon.svg, "Peak Ring").
//
// macOS has no SVG rasteriser that keeps transparency (qlmanage paints on
// white), so the layers are drawn with dart:ui instead. Run it with:
//
//   flutter test tool/render_app_icon.dart
//
// then regenerate the platform icons with `dart run flutter_launcher_icons`.
// It lives outside test/ so the normal `flutter test` run does not rewrite
// the assets. Keep the numbers below in sync with the SVG files.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

const double _size = 1024;

/// The adaptive-icon layers draw the motif at 2/3 scale around the centre so
/// the 66% visible area of an Android launcher matches the full-square icon.
const double _adaptiveScale = 2 / 3;

const _skyTop = Color(0xFF2A2357);
const _skyBottom = Color(0xFF17142B);
const _mountainTop = Color(0xFF6A55E0);
const _mountainBottom = Color(0xFF332A7A);
const _flagGold = Color(0xFFFFC93C);
const _white = Color(0xFFFFFFFF);

/// Trail step colours (mint, sky, lavender, bubblegum); the last step is a
/// faded white — still ahead of you.
const _stepColors = [
  Color(0xFF2EC4B6),
  Color(0xFF4CC9F0),
  Color(0xFFA57BFF),
  Color(0xFFF15BB5),
];
const _lastStep = Color(0x4DFFFFFF); // white at 30 %

const double _stepWidth = 62;
const double _stepGap = 40;

/// Switchback corners of the trail, bottom to summit.
const _trail = [
  Offset(560, 1000),
  Offset(290, 850),
  Offset(700, 705),
  Offset(415, 590),
  Offset(580, 490),
  Offset(512, 410),
];

/// (x, y, radius, opacity)
const _stars = [
  [220.0, 270.0, 8.0, 0.55],
  [330.0, 180.0, 6.0, 0.40],
  [800.0, 250.0, 7.0, 0.50],
  [870.0, 400.0, 5.0, 0.35],
  [160.0, 430.0, 5.0, 0.35],
];

Path _mountainPath() => Path()
  ..moveTo(20, 1080)
  ..lineTo(478, 368)
  ..quadraticBezierTo(512, 316, 546, 368)
  ..lineTo(1004, 1080)
  ..close();

Path _flagPath() => Path()
  ..moveTo(518, 194)
  ..lineTo(636, 234)
  ..quadraticBezierTo(650, 240, 636, 248)
  ..lineTo(518, 292)
  ..close();

final _flagPole = RRect.fromRectAndRadius(
  const Rect.fromLTWH(501, 186, 22, 170),
  const Radius.circular(11),
);

/// Each trail step as a line, shortened by [_stepGap] at both ends.
List<(Offset, Offset)> _steps() {
  final steps = <(Offset, Offset)>[];
  for (var i = 0; i < _trail.length - 1; i++) {
    final a = _trail[i];
    final b = _trail[i + 1];
    final d = b - a;
    final u = d / d.distance;
    steps.add((a + u * _stepGap, b - u * _stepGap));
  }
  return steps;
}

Paint _fill(Color c) => Paint()
  ..isAntiAlias = true
  ..color = c;

Paint _stroke(Color c, double width) => Paint()
  ..isAntiAlias = true
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..color = c;

void _scaleAroundCentre(Canvas canvas, double scale) => canvas
  ..translate(_size / 2, _size / 2)
  ..scale(scale)
  ..translate(-_size / 2, -_size / 2);

void _paintSky(Canvas canvas) {
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, _size, _size),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(0, _size),
        const [_skyTop, _skyBottom],
      ),
  );
}

void _paintStars(Canvas canvas) {
  for (final s in _stars) {
    canvas.drawCircle(
      Offset(s[0], s[1]),
      s[2],
      _fill(_white.withValues(alpha: s[3])),
    );
  }
}

void _paintFlag(Canvas canvas, Color flagColor) {
  canvas.drawRRect(_flagPole, _fill(_white));
  final flag = _flagPath();
  canvas.drawPath(flag, _fill(flagColor));
  canvas.drawPath(flag, _stroke(flagColor, 14));
}

void _paintMotif(Canvas canvas) {
  final mountain = _mountainPath();

  // Mountain with a lighter left (sunlit) half.
  canvas.drawPath(
    mountain,
    Paint()
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        const Offset(0, 316),
        const Offset(0, 1080),
        const [_mountainTop, _mountainBottom],
      ),
  );
  canvas.save();
  canvas.clipPath(mountain);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 512, 1080),
    _fill(const Color(0x12FFFFFF)), // white at 7 %
  );
  canvas.restore();

  // The trail, one coloured segment per step.
  final steps = _steps();
  for (var i = 0; i < steps.length; i++) {
    final color = i < _stepColors.length ? _stepColors[i] : _lastStep;
    canvas.drawLine(steps[i].$1, steps[i].$2, _stroke(color, _stepWidth));
  }

  _paintFlag(canvas, _flagGold);
}

void _paintMonochrome(Canvas canvas) {
  const bounds = Rect.fromLTWH(0, 0, _size, _size);
  _scaleAroundCentre(canvas, _adaptiveScale);

  canvas.saveLayer(bounds.inflate(_size), Paint());
  canvas.drawPath(_mountainPath(), _fill(_white));
  // Knock the trail out of the mountain; the last step only half-way.
  final steps = _steps();
  for (var i = 0; i < steps.length; i++) {
    final last = i == steps.length - 1;
    canvas.drawLine(
      steps[i].$1,
      steps[i].$2,
      _stroke(last ? const Color(0x80000000) : _white, _stepWidth)
        ..blendMode = BlendMode.dstOut,
    );
  }
  canvas.restore();

  _paintFlag(canvas, _white);
}

Future<void> _render(String name, void Function(Canvas) paint) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..clipRect(const Rect.fromLTWH(0, 0, _size, _size));
  paint(canvas);
  final image = await recorder.endRecording().toImage(
    _size.toInt(),
    _size.toInt(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File('assets/icon/$name').writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  testWidgets('render app icon PNGs', (tester) async {
    await tester.runAsync(() async {
      await _render('icon_1024.png', (c) {
        _paintSky(c);
        _paintStars(c);
        _paintMotif(c);
      });
      await _render('icon_background.png', (c) {
        _paintSky(c);
        _scaleAroundCentre(c, _adaptiveScale);
        _paintStars(c);
      });
      await _render('icon_foreground.png', (c) {
        _scaleAroundCentre(c, _adaptiveScale);
        _paintMotif(c);
      });
      await _render('icon_monochrome.png', _paintMonochrome);
    });
  });
}

