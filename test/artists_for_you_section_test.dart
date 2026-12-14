import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/artist_suggestion.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/home/artists_for_you_section.dart';
import 'package:kuro_music/ui/screens/artists_for_you_screen.dart';
import 'package:kuro_music/ui/widgets/artist_avatar.dart';

class _FixedProvider extends ArtistsForYouProvider {
  _FixedProvider(this._items);

  final List<ArtistSuggestion> _items;

  @override
  List<ArtistSuggestion> get suggestions => _items;
}

ArtistSuggestion _s(String name, {String because = 'Rex Orange County', String? audience}) =>
    ArtistSuggestion(name: name, browseId: 'UC_$name', becauseOf: because, audience: audience);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;

  setUp(() {
    // The page asks for the top artist's banner; nothing is fetched here.
    ArtistsForYouScreen.profileLoaderForTesting = (_) async => throw StateError('no page');
    addTearDown(() => ArtistsForYouScreen.profileLoaderForTesting = null);
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    library = LibraryProvider();
    addTearDown(library.dispose);
  });

  Future<void> pump(WidgetTester tester, List<ArtistSuggestion> items, Widget child) async {
    final provider = _FixedProvider(items);
    final player = PlayerProvider();
    addTearDown(provider.dispose);
    addTearDown(player.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<ArtistsForYouProvider>.value(value: provider),
        ],
        child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))),
      ),
    );
    await tester.pump();
  }

  testWidgets('is absent with no suggestions', (tester) async {
    await pump(tester, const [], const ArtistsForYouSection());
    expect(find.text('Artists you might like'), findsNothing);
  });

  testWidgets('shows each artist with the reason', (tester) async {
    await pump(tester, [_s('The Walters'), _s('Omar Apollo', because: 'Frank Ocean')], const ArtistsForYouSection());

    expect(find.text('Artists you might like'), findsOneWidget);
    expect(find.text('The Walters'), findsOneWidget);
    expect(find.text('Because you listen to Rex Orange County'), findsOneWidget);
    expect(find.text('Because you listen to Frank Ocean'), findsOneWidget);
    expect(find.byType(ArtistAvatar), findsNWidgets(2));
  });

  testWidgets('a priority artist shows their audience, not a reason nobody gave', (tester) async {
    await pump(
      tester,
      [_s('Joji', because: '', audience: '41.2M monthly listeners'), _s('The Walters')],
      const ArtistsForYouSection(),
    );
    expect(find.text('41.2M monthly listeners'), findsOneWidget);
    expect(find.textContaining('Because you listen to'), findsOneWidget, reason: 'only The Walters has one');
    expect(find.text('Because you listen to '), findsNothing);
  });

  testWidgets('the home row stops at the limit; See all shows everyone', (tester) async {
    final many = [for (var i = 0; i < 20; i++) _s('Artist ${i.toString().padLeft(2, '0')}')];
    await pump(tester, many, const ArtistsForYouSection());
    // The row is built lazily, so ask the list how many items it has.
    final row = tester.widget<ListView>(find.byType(ListView));
    expect(row.semanticChildCount, ArtistsForYouSection.homeLimit);

    await tester.tap(find.text('See all'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ArtistsForYouScreen), findsOneWidget);
    expect(find.text('Artist 00'), findsOneWidget);
  });

  testWidgets('the See all page shows reason and audience, and a hint when empty', (tester) async {
    await pump(
      tester,
      [_s('The Walters', audience: '68.1M monthly audience')],
      const SizedBox(height: 600, child: ArtistsForYouScreen()),
    );
    expect(find.text('The Walters'), findsOneWidget);
    expect(find.text('Because you listen to Rex Orange County'), findsOneWidget);
    expect(find.text('68.1M monthly audience'), findsOneWidget);

    await pump(tester, const [], const SizedBox(height: 600, child: ArtistsForYouScreen()));
    expect(find.textContaining('Play some music'), findsOneWidget);
  });
}
