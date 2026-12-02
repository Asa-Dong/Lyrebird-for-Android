import 'package:flutter/material.dart';
import '../native/lyrebird_engine.dart';
import 'voice_palette.dart';

/// Sweeping log-pitch spectrogram (250 Hz .. 10 kHz), matching the alternate
/// LYREBIRD_UI_GALAXY=0 mode in M5Stack-Lyrebird.
class SpectrogramState {
  static const int columns = 180;
  final List<List<_SpecDot>> _cols = List.generate(columns, (_) => []);
  int _cursor = 0;
  double _accum = 0.0;

  void reset() {
    for (final c in _cols) {
      c.clear();
    }
    _cursor = 0;
    _accum = 0.0;
  }

  void step(
    double dtSec,
    List<ActiveVoice> voices,
    bool allBirds,
    int rosterSize,
  ) {
    _accum += dtSec.clamp(0.0, 0.12);
    const stepPeriod = 0.033; // ~30 cols/sec (~6s sweep)
    while (_accum >= stepPeriod) {
      _accum -= stepPeriod;
      final col = _cols[_cursor];
      col.clear();
      for (final v in voices) {
        if (v.env <= 0.006) continue;
        col.add(
          _SpecDot(
            normY: pitchNorm(v.f0),
            env: v.env,
            color: voiceColor(v.tag, v.env, allBirds, rosterSize),
          ),
        );
      }
      _cursor = (_cursor + 1) % columns;
    }
  }
}

class SpectrogramPainter extends CustomPainter {
  SpectrogramPainter(this.state, {super.repaint});

  final SpectrogramState state;

  static const _gridFreqs = [500.0, 1000.0, 2000.0, 4000.0, 8000.0];
  static const _gridLabels = ['500 Hz', '1 kHz', '2 kHz', '4 kHz', '8 kHz'];

  @override
  void paint(Canvas canvas, Size size) {
    // Transparent canvas so the full-screen morning watercolor backdrop shines through

    const double topPad = 12.0;
    const double bottomPad = 12.0;
    final double plotH = (size.height - topPad - bottomPad).clamp(
      1.0,
      size.height,
    );

    final gridPaint = Paint()
      ..color = const Color(0xFFE1ECE0)
      ..strokeWidth = 1.0;

    // Octave guide lines
    for (var i = 0; i < _gridFreqs.length; i++) {
      final y = topPad + plotH * (1.0 - pitchNorm(_gridFreqs[i]));
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: _gridLabels[i],
          style: const TextStyle(
            color: Color(0xFF8AA08D),
            fontSize: 10,
            fontFamily: 'monospace',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(4, y - tp.height - 2));
    }

    final colW = size.width / SpectrogramState.columns;
    final dotPaint = Paint()..style = PaintingStyle.fill;

    for (var c = 0; c < SpectrogramState.columns; c++) {
      final dots = state._cols[c];
      if (dots.isEmpty) continue;
      // Age fade relative to sweep playhead
      final dist =
          (state._cursor - 1 - c + SpectrogramState.columns) %
          SpectrogramState.columns;
      final fade = (1.0 - dist / SpectrogramState.columns).clamp(0.15, 1.0);
      final x = c * colW + colW * 0.5;
      for (final d in dots) {
        final y = topPad + plotH * (1.0 - d.normY);
        final r = 1.6 + d.env * 3.0;
        dotPaint.color = dimColor(d.color, fade);
        canvas.drawCircle(Offset(x, y), r, dotPaint);
      }
    }

    // Playhead line
    final headX = state._cursor * colW;
    canvas.drawLine(
      Offset(headX, topPad),
      Offset(headX, size.height - bottomPad),
      Paint()
        ..color = const Color(0x9958A85B)
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant SpectrogramPainter oldDelegate) =>
      oldDelegate.state != state;
}

class _SpecDot {
  const _SpecDot({required this.normY, required this.env, required this.color});
  final double normY;
  final double env;
  final Color color;
}
