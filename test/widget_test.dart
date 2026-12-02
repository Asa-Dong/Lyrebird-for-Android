import 'package:flutter_test/flutter_test.dart';
import 'package:lyrebird_android/visuals/voice_palette.dart';

void main() {
  test('pitchNorm maps 250 Hz .. 10 kHz onto [0, 1]', () {
    expect(pitchNorm(100.0), 0.0);
    expect(pitchNorm(250.0), closeTo(0.0, 1e-6));
    expect(pitchNorm(10000.0), closeTo(1.0, 1e-4));
    expect(pitchNorm(1581.1388), closeTo(0.5, 1e-3));
  });

  test('voiceColor produces valid colors with intensity-scaled alpha', () {
    final c0 = voiceColor(0, 1.0, true, 24);
    final c1 = voiceColor(1, 0.5, true, 24);
    final c2 = voiceColor(2, 0.8, false, 4);
    expect(c0.a, closeTo(1.0, 1e-6));
    expect(c1.a, inInclusiveRange(0.5, 1.0));
    expect(c2.a, inInclusiveRange(0.7, 1.0));
  });
}
