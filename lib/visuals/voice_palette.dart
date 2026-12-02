import 'dart:math' as math;
import 'dart:ui';

const Color kCanvasLightBg = Color(0xFFF4F8F2);

/// Nature-inspired voice palette tuned for a light grass-green canvas:
/// rich saturation with moderate lightness so beads and contours stay crisp.
Color voiceColor(int tag, double env, bool allBirds, int rosterSize) {
  double hue;
  double sat;
  double val;
  if (allBirds) {
    final pairs = rosterSize ~/ 2;
    hue = (tag ~/ 2) / (pairs > 0 ? pairs : 1);
    sat = (tag & 1) != 0 ? 0.68 : 0.78;
    val = (tag & 1) != 0 ? 0.56 : 0.68;
  } else {
    hue = 0.28 + 0.14 * (tag & 3); // fresh leaf green -> teal -> warm amber
    sat = 0.72;
    val = 0.62;
  }
  final e = env.clamp(0.0, 1.0);
  final alpha = (0.30 + 0.70 * math.sqrt(e)).clamp(0.0, 1.0);
  final base = _hsvToColor(hue, sat, val);
  return base.withValues(alpha: alpha);
}

/// Fades a color smoothly toward transparent on the light canvas.
Color dimColor(Color c, double amp) {
  final a = (c.a * amp).clamp(0.0, 1.0);
  return c.withValues(alpha: a);
}

Color _hsvToColor(double h, double s, double v) {
  final hh = h - h.floorToDouble();
  final i = (hh * 6.0).floor();
  final f = hh * 6.0 - i;
  final p = v * (1.0 - s);
  final q = v * (1.0 - s * f);
  final t = v * (1.0 - s * (1.0 - f));
  double r, g, b;
  switch (i % 6) {
    case 0:
      r = v;
      g = t;
      b = p;
      break;
    case 1:
      r = q;
      g = v;
      b = p;
      break;
    case 2:
      r = p;
      g = v;
      b = t;
      break;
    case 3:
      r = p;
      g = q;
      b = v;
      break;
    case 4:
      r = t;
      g = p;
      b = v;
      break;
    default:
      r = v;
      g = p;
      b = q;
      break;
  }
  return Color.fromARGB(
    255,
    (r * 255.0).round().clamp(0, 255),
    (g * 255.0).round().clamp(0, 255),
    (b * 255.0).round().clamp(0, 255),
  );
}

/// Log pitch axis: 250 Hz .. 10 kHz -> 0..1
double pitchNorm(double f0) {
  if (f0 <= 250.0) return 0.0;
  final v = math.log(f0 / 250.0) / 3.6888795; // ln(40)
  return v.clamp(0.0, 1.0);
}
