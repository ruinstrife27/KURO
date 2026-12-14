// CuratedRadioSource: paging until the target is met, and loosening the rules
// when the source runs out. A scripted inner source stands in for the network.
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/curated_radio_source.dart';
import 'package:kuro_music/services/curation_policy.dart';
import 'package:kuro_music/services/radio_queue_source.dart';

SongModel _song(String id, {String? artist}) => SongModel(
      id: id,
      title: 'Song $id',
      artist: artist ?? 'Artist $id',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

const _official = TrackInfo(kind: TrackKind.officialAudio, artistOfficial: true);

RadioPage _page(Iterable<SongModel> songs, {TrackInfo info = _official}) =>
    RadioPage(songs: songs.toList(), info: {for (final s in songs) s.id: info});

class _Inner implements RadioQueueSource {
  _Inner(this.first, [this.rest = const []]);

  final RadioPage first;
  final List<RadioPage> rest;
  int pulled = 0;

  @override
  bool get hasNext => pulled < rest.length;

  @override
  Future<RadioPage> initial(SongModel seed) async => first;

  @override
  Future<RadioPage> nextPage() async => hasNext ? rest[pulled++] : const RadioPage(songs: []);
}

List<String> _ids(RadioPage page) => page.songs.map((s) => s.id).toList();

CuratedRadioSource _source(_Inner inner, [CurationPolicy policy = const CurationPolicy()]) =>
    CuratedRadioSource(inner: inner, policy: () async => policy);

void main() {
  final seed = _song('seed');

  test('exposes the policy target', () async {
    final source = _source(_Inner(_page([_song('a')])), const CurationPolicy(targetSize: 60));
    await source.initial(seed);
    expect(source.targetSize, 60);
  });

  test('initial returns only songs that qualify, with their info', () async {
    final source = _source(_Inner(RadioPage(
      songs: [_song('a'), _song('b')],
      info: const {
        'a': _official,
        'b': TrackInfo(kind: TrackKind.userUpload, artistOfficial: true),
      },
    )));

    final page = await source.initial(seed);

    expect(_ids(page), ['a']);
    expect(page.infoFor('a')!.kind, TrackKind.officialAudio);
  });

  test('keeps pulling pages until the first one yields something', () async {
    final source = _source(_Inner(
      _page([_song('x')], info: const TrackInfo(kind: TrackKind.userUpload, artistOfficial: true)),
      [_page([_song('a')])],
    ));

    expect(_ids(await source.initial(seed)), ['a']);
  });

  test('nextPage keeps pulling while the queue is short of the target', () async {
    final inner = _Inner(
      _page([_song('a')]),
      [
        _page([_song('b')]),
        _page([_song('c')]),
        _page([_song('d')]),
      ],
    );
    final source = _source(inner, const CurationPolicy(targetSize: 40));
    await source.initial(seed);

    final page = await source.nextPage();

    expect(_ids(page), ['b', 'c', 'd']);
  });

  test('nextPage returns after one batch once the target is met', () async {
    final inner = _Inner(
      _page([for (var i = 0; i < 40; i++) _song('a$i')], info: _official),
      [
        _page([_song('b')]),
        _page([_song('c')]),
      ],
    );
    final source = _source(inner, const CurationPolicy(targetSize: 40, maxPerArtist: 99, maxFromSeedArtist: 99));
    await source.initial(seed);

    final page = await source.nextPage();

    expect(_ids(page), ['b'], reason: 'target already met, one batch is enough');
    expect(inner.pulled, 1);
  });

  test('loosens the rules when the inner source runs dry short of the target', () async {
    final inner = _Inner(
      _page([_song('a')]),
      [_page([_song('b')], info: const TrackInfo(kind: TrackKind.officialSource, artistOfficial: true))],
    );
    final source = _source(inner);
    await source.initial(seed);

    final page = await source.nextPage();

    expect(_ids(page), ['b']);
    expect(source.hasNext, isFalse);
  });

  test('has nothing more once the inner source and the ladder are used up', () async {
    final source = _source(_Inner(_page([_song('a')])));
    await source.initial(seed);

    expect(source.hasNext, isFalse);
    expect((await source.nextPage()).isEmpty, isTrue);
  });

  test('nextPage before initial is empty', () async {
    expect((await _source(_Inner(_page([_song('a')]))).nextPage()).isEmpty, isTrue);
  });

  test('falls back to the default policy if loading the settings fails', () async {
    final source = CuratedRadioSource(
      inner: _Inner(_page([_song('a')])),
      policy: () async => throw StateError('no settings'),
    );

    expect(_ids(await source.initial(seed)), ['a']);
    expect(source.targetSize, 40);
  });
}
