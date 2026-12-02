import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../native/lyrebird_engine.dart';
import 'voice_palette.dart';

/// Full port of M5Stack-Lyrebird's 3D Galaxy band renderer (src/galaxy.cpp),
/// adapted to high-DPI Android displays with smooth 60fps camera tracking.
class GalaxyState {
  static const int trailTags = 32;
  static const int trailLen = 72;
  static const int maxStrikes = 6;

  static const double camDistNear = 1.5;
  static const double camDistFar = 6.0;
  static const double camDistIdle = 2.2;
  static const double fitFrac = 0.80;
  static const int frameHoldMs = 1200;
  static const double camF = 2.0;
  static const double dollyEase = 0.035;
  static const double camEase = 0.06;
  static const double turnXS = 197.0;
  static const double turnYS = 131.0;
  static const double yawEase = 0.020;
  static const int gestureSpan = 10;

  static const double growStep = 0.10;
  static const double wiggle = 0.55;
  static const double twistAmp = 0.15;
  static const double twistRate = 0.16;

  static const int songGapMs = 500;
  static const double strikeDash = 4.0;
  static const double strikeGap = 12.0;
  static const double strikeAmp = 0.34;
  static const int strikeAttack = 4;
  static const int strikeLife = 45;

  static const double dotRQuiet = 1.1;
  static const double dotRLoud = 5.6;
  static const double beadR = 6.4;
  static const int haloRings = 3;
  static const double haloStep = 0.85;
  static const double haloAmp = 0.24;

  final List<_Trail> _trails = List.generate(trailTags, (_) => _Trail());
  final List<_Strike> _strikes = List.generate(maxStrikes, (_) => _Strike());
  final List<int> _sangMs = List.filled(trailTags, 0);

  int _frame = 0;
  double _accumSec = 0.0;
  double _camX = 0.0, _camY = 0.0, _camZ = 0.0;
  double _camDist = camDistIdle;
  double _yaw = 0.0, _pitch = 0.0;
  double _cax = 1.0, _sax = 0.0, _cay = 1.0, _say = 0.0;
  bool _allBirds = true;
  int _rosterSize = 24;

  void reset() {
    for (final t in _trails) {
      t.reset();
    }
    for (final s in _strikes) {
      s.live = false;
    }
    _sangMs.fillRange(0, trailTags, 0);
    _frame = 0;
    _accumSec = 0.0;
    _yaw = 0.0;
    _pitch = 0.0;
    _camX = _camY = _camZ = 0.0;
    _camDist = camDistIdle;
  }

  /// Advances the simulation. Internally paced at 25 Hz steps (matching the
  /// hardware's 40 ms trail cadence) while smoothly easing camera motion.
  void step(
    double dtSec,
    List<ActiveVoice> voices,
    bool allBirds,
    int rosterSize,
    Size viewport,
  ) {
    _allBirds = allBirds;
    _rosterSize = rosterSize;

    // Smooth continuous drift every render frame
    _pitch += (2.0 * math.pi / turnXS) * dtSec;
    _yaw += (2.0 * math.pi / turnYS) * dtSec;

    _accumSec += dtSec.clamp(0.0, 0.12);
    const stepPeriod = 0.04; // 25 Hz trail cadence
    while (_accumSec >= stepPeriod) {
      _accumSec -= stepPeriod;
      _stepTrailTick(voices, viewport);
    }

    _cax = math.cos(_pitch);
    _sax = math.sin(_pitch);
    _cay = math.cos(_yaw);
    _say = math.sin(_yaw);
  }

  void _stepTrailTick(List<ActiveVoice> voices, Size viewport) {
    _frame++;
    final now = DateTime.now().millisecondsSinceEpoch;

    final loudest = List<double>.filled(trailTags, 0.0);
    final pitch = List<double>.filled(trailTags, 0.5);
    final voiceByTag = List<ActiveVoice?>.filled(trailTags, null);

    for (final v in voices) {
      if (v.tag >= trailTags || v.env <= 0.004) continue;
      if (v.env > loudest[v.tag]) {
        loudest[v.tag] = v.env;
        pitch[v.tag] = pitchNorm(v.f0);
        voiceByTag[v.tag] = v;
      }
    }

    for (var tag = 0; tag < trailTags; tag++) {
      if (loudest[tag] <= 0.0) continue;
      final v = voiceByTag[tag]!;
      if (v.speciesIdx < 0) continue;

      final tr = _trails[tag];
      final fresh = (now - tr.lastMs) > songGapMs;
      if (fresh) tr.songAge = 0;
      tr.lastMs = now;

      final frame = _armFrame(v.speciesIdx, v.gx, v.gy, v.gz);
      final len = tr.songAge * growStep;
      final w = (pitch[tag] - 0.5) * wiggle;
      final tw = math.sin(tr.songAge * twistRate) * twistAmp;

      final k = tr.head;
      tr.x[k] = frame.ax + frame.gx * len + frame.ox * w + frame.tx * tw;
      tr.y[k] = frame.ay + frame.gy * len + frame.oy * w + frame.ty * tw;
      tr.z[k] = frame.az + frame.gz * len + frame.oz * w + frame.tz * tw;
      tr.born[k] = _frame;
      tr.env[k] = loudest[tag].clamp(0.0, 1.0);
      tr.brk[k] = fresh;

      tr.head = (k + 1) % trailLen;
      if (tr.n < trailLen) tr.n++;
      tr.songAge++;
      _sangMs[tag] = now;

      if (fresh) {
        int slot = -1;
        int oldest = -1;
        int oldestAge = -1;
        for (var i = 0; i < maxStrikes; i++) {
          if (_strikes[i].live && _strikes[i].tag == tag) {
            slot = i;
            break;
          }
          if (!_strikes[i].live) {
            if (slot < 0) slot = i;
            continue;
          }
          final age = _frame - _strikes[i].born;
          if (age >= oldestAge) {
            oldestAge = age;
            oldest = i;
          }
        }
        if (slot < 0) slot = oldest < 0 ? 0 : oldest;
        _strikes[slot]
          ..tag = tag
          ..born = _frame
          ..color = voiceColor(tag, 1.0, _allBirds, _rosterSize)
          ..live = true;
      }
    }

    int loudestTag = -1;
    double loudestEnv = 0.0;
    final inShot = <int>[];
    double sumX = 0, sumY = 0, sumZ = 0;

    for (var tag = 0; tag < trailTags; tag++) {
      if (loudest[tag] > loudestEnv) {
        loudestEnv = loudest[tag];
        loudestTag = tag;
      }
      if (_sangMs[tag] == 0 || (now - _sangMs[tag]) > frameHoldMs) continue;
      final head = _trails[tag].headPoint();
      if (head == null) continue;
      sumX += head.$1;
      sumY += head.$2;
      sumZ += head.$3;
      inShot.add(tag);
    }

    if (loudestTag >= 0) {
      final dir = _trails[loudestTag].direction();
      if (dir != null && (dir.$1 * dir.$1 + dir.$3 * dir.$3) > 0.02) {
        final wantYaw = math.atan2(dir.$3, dir.$1);
        double d = _wrapPi(wantYaw - _yaw);
        final alt = _wrapPi(wantYaw + math.pi - _yaw);
        if (alt.abs() < d.abs()) d = alt;
        _yaw += d * yawEase;
      }
    }

    _cax = math.cos(_pitch);
    _sax = math.sin(_pitch);
    _cay = math.cos(_yaw);
    _say = math.sin(_yaw);

    if (inShot.isNotEmpty && viewport.width > 10 && viewport.height > 10) {
      final inv = 1.0 / inShot.length;
      _camX += (sumX * inv - _camX) * camEase;
      _camY += (sumY * inv - _camY) * camEase;
      _camZ += (sumZ * inv - _camZ) * camEase;

      double fill = 0.0;
      for (final tag in inShot) {
        final tr = _trails[tag];
        for (var j = 0; j < tr.n; j++) {
          final k = (tr.head + trailLen - 1 - j) % trailLen;
          if (_frame - tr.born[k] >= trailLen) break;
          final p = _project(tr.x[k], tr.y[k], tr.z[k], viewport);
          final fx =
              (p.$1 - viewport.width * 0.5).abs() / (viewport.width * 0.5);
          final fy =
              (p.$2 - viewport.height * 0.5).abs() / (viewport.height * 0.5);
          if (fx > fill) fill = fx;
          if (fy > fill) fill = fy;
          if (tr.brk[k]) break;
        }
      }

      double want = fill > 0.01 ? _camDist * fill / fitFrac : camDistNear;
      want = want.clamp(camDistNear, camDistFar);
      _camDist += (want - _camDist) * dollyEase;
    } else {
      _camDist += (camDistIdle - _camDist) * dollyEase;
    }
  }

  (double, double, double) _project(double x, double y, double z, Size size) {
    final dx = x - _camX;
    final dy = y - _camY;
    final dz = z - _camZ;

    final x1 = dx * _cay + dz * _say;
    final z1 = -dx * _say + dz * _cay;
    final y2 = dy * _cax - z1 * _sax;
    final z2 = dy * _sax + z1 * _cax;

    double denom = _camDist + z2;
    if (denom < 0.25) denom = 0.25;
    final k = camF / denom;

    // Scale zoom proportionally to screen shorter edge so gestures fill the canvas
    final zoom = math.min(size.width, size.height) * 0.88;
    final stretchX = size.width > size.height ? 1.25 : 1.05;

    final outX = size.width * 0.5 + x1 * zoom * stretchX * k;
    final outY = size.height * 0.5 - y2 * zoom * k;
    return (outX, outY, k);
  }

  static double _hash01(int n, int salt) {
    int h = ((n * 0x9E3779B1) + (salt * 0x85EBCA6B)) & 0xFFFFFFFF;
    h ^= (h >>> 15);
    h = (h * 0x2545F491) & 0xFFFFFFFF;
    h ^= (h >>> 13);
    return h / 4294967296.0;
  }

  static double _wrapPi(double a) {
    while (a > math.pi) {
      a -= 2.0 * math.pi;
    }
    while (a < -math.pi) {
      a += 2.0 * math.pi;
    }
    return a;
  }

  static _ArmFrame _armFrame(int sp, double ax, double ay, double az) {
    double ox, oy, oz;
    double len = math.sqrt(ax * ax + ay * ay + az * az);
    if (len < 1e-4) {
      ox = 0;
      oy = 1;
      oz = 0;
    } else {
      ox = ax / len;
      oy = ay / len;
      oz = az / len;
    }

    double gx = oz, gy = 0.0, gz = -ox;
    len = math.sqrt(gx * gx + gz * gz);
    if (len < 1e-4) {
      gx = 1.0;
      gy = 0.0;
      gz = 0.0;
    } else {
      gx /= len;
      gz /= len;
    }

    double tx = oy * gz - oz * gy;
    double ty = oz * gx - ox * gz;
    double tz = ox * gy - oy * gx;

    final th = _hash01(sp, 11) * 2.0 * math.pi;
    final ct = math.cos(th);
    final st = math.sin(th);
    final ngX = gx * ct + tx * st;
    final ngY = gy * ct + ty * st;
    final ngZ = gz * ct + tz * st;
    final ntX = -gx * st + tx * ct;
    final ntY = -gy * st + ty * ct;
    final ntZ = -gz * st + tz * ct;

    return _ArmFrame(ax, ay, az, ngX, ngY, ngZ, ox, oy, oz, ntX, ntY, ntZ);
  }
}

class GalaxyPainter extends CustomPainter {
  GalaxyPainter(this.state, {super.repaint});

  final GalaxyState state;

  @override
  void paint(Canvas canvas, Size size) {
    // Transparent canvas so the full-screen morning watercolor backdrop shines through

    final reachPx = math.sqrt(
      size.width * size.width + size.height * size.height,
    );
    final linePaint = Paint()
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round;

    // 1. GridBurst axis-aligned dashed strikes
    for (final st in state._strikes) {
      if (!st.live) continue;
      final age = state._frame - st.born;
      if (age >= GalaxyState.strikeLife || st.tag >= GalaxyState.trailTags) {
        st.live = false;
        continue;
      }
      final at = state._trails[st.tag].headPoint();
      if (at == null) {
        st.live = false;
        continue;
      }
      final center = state._project(at.$1, at.$2, at.$3, size);
      final rise = age < GalaxyState.strikeAttack
          ? age / GalaxyState.strikeAttack
          : 1.0;
      final fall = 1.0 - age / GalaxyState.strikeLife;
      final amp = rise * fall * fall * GalaxyState.strikeAmp;
      if (amp <= 0.015) continue;

      linePaint.color = dimColor(st.color, amp);

      for (var axis = 0; axis < 3; axis++) {
        const eps = 0.05;
        final ax = at.$1 + (axis == 0 ? eps : 0.0);
        final ay = at.$2 + (axis == 1 ? eps : 0.0);
        final az = at.$3 + (axis == 2 ? eps : 0.0);
        final p = state._project(ax, ay, az, size);
        double dx = p.$1 - center.$1;
        double dy = p.$2 - center.$2;
        final len = math.sqrt(dx * dx + dy * dy);
        if (len < 1e-3) continue;
        dx /= len;
        dy /= len;

        for (final side in const [-1.0, 1.0]) {
          for (
            double d = 0;
            d < reachPx;
            d += GalaxyState.strikeDash + GalaxyState.strikeGap
          ) {
            final x0 = center.$1 + dx * d * side;
            final y0 = center.$2 + dy * d * side;
            if (x0 < -12 ||
                y0 < -12 ||
                x0 > size.width + 12 ||
                y0 > size.height + 12) {
              break;
            }
            final x1 = center.$1 + dx * (d + GalaxyState.strikeDash) * side;
            final y1 = center.$2 + dy * (d + GalaxyState.strikeDash) * side;
            canvas.drawLine(Offset(x0, y0), Offset(x1, y1), linePaint);
          }
        }
      }
    }

    // 2. Song bead threads + haloed travelling head bead
    final fillPaint = Paint()..style = PaintingStyle.fill;

    for (var tag = 0; tag < GalaxyState.trailTags; tag++) {
      final tr = state._trails[tag];
      if (tr.n == 0) continue;

      double prevX = 0, prevY = 0, prevR = 0;
      bool havePrev = false;
      int alive = 0;

      for (var i = 0; i < tr.n; i++) {
        final k =
            (tr.head + GalaxyState.trailLen - tr.n + i) % GalaxyState.trailLen;
        final age = state._frame - tr.born[k];
        if (age >= GalaxyState.trailLen) {
          havePrev = false;
          continue;
        }
        alive++;

        final proj = state._project(tr.x[k], tr.y[k], tr.z[k], size);
        final x = proj.$1;
        final y = proj.$2;
        final persp = proj.$3;

        final fade = 1.0 - age / GalaxyState.trailLen;
        final env = tr.env[k];
        final color = voiceColor(
          tag,
          fade * fade,
          state._allBirds,
          state._rosterSize,
        );
        double r =
            (GalaxyState.dotRQuiet +
                (GalaxyState.dotRLoud - GalaxyState.dotRQuiet) * env) *
            fade *
            persp;
        if (r < 0.7) r = 0.7;

        fillPaint.color = color;
        if (havePrev && !tr.brk[k]) {
          _drawWedge(canvas, prevX, prevY, prevR, x, y, r, fillPaint);
        } else {
          canvas.drawCircle(Offset(x, y), r, fillPaint);
        }

        prevX = x;
        prevY = y;
        prevR = r;
        havePrev = true;

        if (i == tr.n - 1 && age < 2) {
          for (var ring = GalaxyState.haloRings; ring >= 1; ring--) {
            final hr =
                GalaxyState.beadR * persp * (1.0 + GalaxyState.haloStep * ring);
            fillPaint.color = dimColor(color, GalaxyState.haloAmp / ring);
            canvas.drawCircle(Offset(x, y), hr, fillPaint);
          }
          fillPaint.color = color;
          canvas.drawCircle(Offset(x, y), GalaxyState.beadR * persp, fillPaint);
        }
      }

      if (alive == 0) tr.n = 0;
    }
  }

  /// Tapered capsule connecting two circles of radii r0 and r1 (drawWedgeLine).
  static void _drawWedge(
    Canvas canvas,
    double x0,
    double y0,
    double r0,
    double x1,
    double y1,
    double r1,
    Paint paint,
  ) {
    final dx = x1 - x0;
    final dy = y1 - y0;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < 0.5) {
      canvas.drawCircle(Offset(x1, y1), math.max(r0, r1), paint);
      return;
    }
    final nx = -dy / dist;
    final ny = dx / dist;
    final path = Path()
      ..moveTo(x0 + nx * r0, y0 + ny * r0)
      ..lineTo(x1 + nx * r1, y1 + ny * r1)
      ..lineTo(x1 - nx * r1, y1 - ny * r1)
      ..lineTo(x0 - nx * r0, y0 - ny * r0)
      ..close();
    canvas.drawPath(path, paint);
    canvas.drawCircle(Offset(x1, y1), r1, paint);
  }

  @override
  bool shouldRepaint(covariant GalaxyPainter oldDelegate) =>
      oldDelegate.state != state;
}

class _Trail {
  final List<double> x = List.filled(GalaxyState.trailLen, 0.0);
  final List<double> y = List.filled(GalaxyState.trailLen, 0.0);
  final List<double> z = List.filled(GalaxyState.trailLen, 0.0);
  final List<int> born = List.filled(GalaxyState.trailLen, 0);
  final List<double> env = List.filled(GalaxyState.trailLen, 0.0);
  final List<bool> brk = List.filled(GalaxyState.trailLen, false);
  int n = 0;
  int head = 0;
  int songAge = 0;
  int lastMs = 0;

  void reset() {
    n = 0;
    head = 0;
    songAge = 0;
    lastMs = 0;
  }

  (double, double, double)? headPoint() {
    if (n == 0) return null;
    final k = (head + GalaxyState.trailLen - 1) % GalaxyState.trailLen;
    return (x[k], y[k], z[k]);
  }

  (double, double, double)? direction() {
    if (n < 3) return null;
    final span = math.min(n - 1, GalaxyState.gestureSpan);
    final a = (head + GalaxyState.trailLen - 1) % GalaxyState.trailLen;
    final b = (head + GalaxyState.trailLen - 1 - span) % GalaxyState.trailLen;
    final dx = x[a] - x[b];
    final dy = y[a] - y[b];
    final dz = z[a] - z[b];
    final len = math.sqrt(dx * dx + dy * dy + dz * dz);
    if (len < 1e-3) return null;
    return (dx / len, dy / len, dz / len);
  }
}

class _Strike {
  int tag = 0;
  int born = 0;
  Color color = Colors.white;
  bool live = false;
}

class _ArmFrame {
  const _ArmFrame(
    this.ax,
    this.ay,
    this.az,
    this.gx,
    this.gy,
    this.gz,
    this.ox,
    this.oy,
    this.oz,
    this.tx,
    this.ty,
    this.tz,
  );
  final double ax, ay, az;
  final double gx, gy, gz;
  final double ox, oy, oz;
  final double tx, ty, tz;
}
