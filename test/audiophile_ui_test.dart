import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/audio_stream_spec.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/audio_equalizer.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/player/now_playing_parts.dart';
import 'package:kuro_music/ui/player/queue_guard.dart';
import 'package:kuro_music/ui/player/song_info_sheet.dart';
import 'package:kuro_music/ui/widgets/custom_equalizer_sheet.dart';
import 'package:kuro_music/ui/widgets/liquid_glass_toast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeEq implements EqualizerEngine {
  @override
  bool get supported => true;

  @override
  Future<void> apply({
    required bool enabled,
    required List<double> gains,
    double boostDb = 0.0,
  }) async {}
}

SongModel _song(String id, {String title = 'Song'}) => SongModel(
  id: id,
  title: title,
  artist: 'Artist',
  album: 'Studio Album',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3, seconds: 45),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late PlayerProvider player;
  late SettingsProvider settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    LiquidGlassToast.hide();
    library = LibraryProvider();
    await library.loadLibraryData();
    settings = SettingsProvider();
    await settings.whenReady;
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        equalizer: _FakeEq(),
        loadAudio: (s, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
        streamSpecFor: (s) => AudioStreamSpec.fromItagAndMime(
          itag: 251,
          bitrateBps: 160000,
          sampleRateHz: 48000,
          loudnessDb: 3.0,
          source: 'Direct',
        ),
      ),
    );
  });

  tearDown(() {
    LiquidGlassToast.hide();
    player.dispose();
    settings.dispose();
    library.dispose();
  });

  Widget wrap(Widget child) => MultiProvider(
    providers: [
      ChangeNotifierProvider<LibraryProvider>.value(value: library),
      ChangeNotifierProvider<PlayerProvider>.value(value: player),
      ChangeNotifierProvider<SettingsProvider>.value(value: settings),
    ],
    child: MaterialApp(home: Scaffold(body: child)),
  );

  Future<void> drainToasts(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('NowPlayingScrubber displays signal-path badge without extra height and fires tap', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      wrap(
        Center(
          child: NowPlayingScrubber(
            position: const Duration(minutes: 1),
            duration: const Duration(minutes: 3),
            onSeek: (_) {},
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('audio_signal_badge')), findsNothing);
    final plainHeight = tester.getSize(find.byType(NowPlayingScrubber)).height;

    await tester.pumpWidget(
      wrap(
        Center(
          child: NowPlayingScrubber(
            position: const Duration(minutes: 1),
            duration: const Duration(minutes: 3),
            onSeek: (_) {},
            badgeLabel: 'OPUS · 160 kbps',
            onBadgeTap: () => tapped = true,
          ),
        ),
      ),
    );
    expect(find.text('OPUS · 160 kbps'), findsOneWidget);
    final badgedHeight = tester.getSize(find.byType(NowPlayingScrubber)).height;
    expect(badgedHeight, plainHeight);

    await tester.tap(find.byKey(const ValueKey('audio_signal_badge')));
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('SongInfoBody renders active stream format, bitrate/sample rate, source, and loudness', (
    tester,
  ) async {
    final track = _song('s_hi', title: 'Audiophile Cut');
    await player.playSong(track);
    await player.setVolumeNormalization(true);

    await tester.pumpWidget(
      wrap(SongInfoBody(song: track, year: (_) async => 2026)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Opus · WebM'), findsOneWidget);
    expect(find.text('160 kbps · 48 kHz'), findsOneWidget);
    expect(find.text('Direct'), findsOneWidget);
    expect(find.text('+3.0 dB · Normalized -3.0 dB'), findsOneWidget);
  });

  testWidgets('CustomEqualizerSheet saves a custom headphone profile and toggles anti-clipping', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await player.setEqualizerEnabled(true);
    await player.setEqualizerBandGain(0, 4.0);

    await tester.pumpWidget(wrap(const CustomEqualizerSheet()));
    await tester.pump();

    expect(find.text('Pre-amp gain'), findsOneWidget);
    expect(find.text('Prevent clipping'), findsOneWidget);

    // Scroll preset row to reveal Save profile chip and tap it
    await tester.drag(find.byType(ListView).first, const Offset(-400, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('eq_save_preset_chip')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Studio IEMs');
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(player.equalizerPreset, 'Studio IEMs');
    expect(player.customEqualizerPresets.containsKey('Studio IEMs'), isTrue);
    expect(find.text('Studio IEMs'), findsWidgets);
    await drainToasts(tester);
  });

  testWidgets('guardQueueReplacement prompts when queue has upcoming tracks and Play next preserves queue', (
    tester,
  ) async {
    final s1 = _song('q1', title: 'First');
    final s2 = _song('q2', title: 'Second');
    final s3 = _song('q3', title: 'Tapped Song');
    await player.playSong(s1, newQueue: [s1, s2], label: 'My Queue');
    await settings.setConfirmReplaceQueue(true);

    var replaced = false;
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (ctx) => TextButton(
            onPressed: guardQueueReplacement(
              ctx,
              s3,
              replaceAction: () => replaced = true,
            ),
            child: const Text('Tap track'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Tap track'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(replaced, isFalse);
    expect(find.text('Queue is active'), findsOneWidget);
    expect(find.text('Play next'), findsOneWidget);

    await tester.tap(find.text('Play next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(replaced, isFalse);
    expect(player.queue.map((s) => s.id).toList(), ['q1', 'q3', 'q2']);
    await drainToasts(tester);
  });
}
