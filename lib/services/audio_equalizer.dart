import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// The centre of each of the five bands the equalizer page shows, in hertz.
const List<double> kEqualizerBandHertz = [60, 230, 910, 3600, 14000];

/// What the equalizer page can ask of the sound.
abstract class EqualizerEngine {
  /// Whether this phone can change the sound at all.
  bool get supported;

  /// Turns the effect on or off and sets the gain, in decibels, of each of the
  /// five bands shown on the page, plus optional positive pre-amp [boostDb].
  /// Safe to call often; the latest call wins.
  Future<void> apply({
    required bool enabled,
    required List<double> gains,
    double boostDb = 0.0,
  });
}

/// The phone has no equalizer we can reach (iOS, desktop, web): the page says so.
class NoEqualizerEngine implements EqualizerEngine {
  const NoEqualizerEngine();

  @override
  bool get supported => false;

  @override
  Future<void> apply({
    required bool enabled,
    required List<double> gains,
    double boostDb = 0.0,
  }) async {}
}

/// Drives the Android system equalizer that sits on the player's audio output.
class AndroidEqualizerEngine implements EqualizerEngine {
  AndroidEqualizerEngine([
    AndroidEqualizer? effect,
    AndroidLoudnessEnhancer? loudnessEnhancer,
  ]) : effect = effect ?? AndroidEqualizer(),
       loudnessEnhancer = loudnessEnhancer ?? AndroidLoudnessEnhancer();

  /// The effect to hand to the player's `AudioPipeline`.
  final AndroidEqualizer effect;

  /// Optional hardware loudness enhancer for positive pre-amp gain (`> 0 dB`).
  final AndroidLoudnessEnhancer loudnessEnhancer;

  /// How long to wait for the phone to report its bands. They are known once the
  /// first song has loaded; a call before that gives up and is repeated later.
  static const Duration waitForBands = Duration(seconds: 4);

  /// The latest ask, so a burst of slider moves ends on the last one.
  int _asks = 0;

  @override
  bool get supported => true;

  @override
  Future<void> apply({
    required bool enabled,
    required List<double> gains,
    double boostDb = 0.0,
  }) async {
    final ask = ++_asks;
    try {
      final params = await effect.parameters.timeout(waitForBands);
      if (ask != _asks) return;
      final centres = [for (final band in params.bands) band.centerFrequency];
      final mapped = mapEqualizerGains(
        gains,
        centres,
        min: params.minDecibels,
        max: params.maxDecibels,
      );
      for (var i = 0; i < params.bands.length; i++) {
        await params.bands[i].setGain(enabled ? mapped[i] : 0);
      }
      await effect.setEnabled(enabled);
    } on TimeoutException {
      // No song has been loaded yet; the player calls again once one has.
    } catch (error) {
      debugPrint('Equalizer could not be applied: $error');
    }
    try {
      final activeBoost = enabled && boostDb > 0.05;
      await loudnessEnhancer.setTargetGain(
        activeBoost ? boostDb.clamp(0.0, 6.0) : 0.0,
      );
      await loudnessEnhancer.setEnabled(activeBoost);
    } catch (_) {
      // Devices without LoudnessEnhancer still use the 5-band EQ cleanly.
    }
  }
}

/// Spreads the five page gains over a phone's own bands (often five, sometimes
/// more or fewer): each phone band takes the gain at its centre, found between
/// the nearest two page bands on a log-frequency scale, then held inside the
/// range the phone reports.
List<double> mapEqualizerGains(
  List<double> gains,
  List<double> deviceCentres, {
  required double min,
  required double max,
  List<double> pageCentres = kEqualizerBandHertz,
}) {
  double at(double hertz) {
    if (gains.isEmpty) return 0;
    final n = math.min(gains.length, pageCentres.length);
    if (hertz <= pageCentres.first) return gains.first;
    if (hertz >= pageCentres[n - 1]) return gains[n - 1];
    for (var i = 0; i < n - 1; i++) {
      final lo = pageCentres[i];
      final hi = pageCentres[i + 1];
      if (hertz >= lo && hertz <= hi) {
        final t =
            (math.log(hertz) - math.log(lo)) / (math.log(hi) - math.log(lo));
        return gains[i] + (gains[i + 1] - gains[i]) * t;
      }
    }
    return 0;
  }

  return [
    for (final centre in deviceCentres)
      // The system reports centres in hertz on some phones, millihertz on others.
      at(centre > 100000 ? centre / 1000 : centre).clamp(min, max).toDouble(),
  ];
}

/// The engine the app uses on this phone.
EqualizerEngine defaultEqualizerEngine() {
  if (kIsWeb || !Platform.isAndroid) return const NoEqualizerEngine();
  return AndroidEqualizerEngine();
}
