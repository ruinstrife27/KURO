import '../models/blocked_content.dart';
import '../models/radio_page.dart';
import '../models/song_model.dart';
import '../models/track_info.dart';
import 'artist_key.dart';
import 'curation_policy.dart';

/// Why a candidate was left out.
enum DropReason {
  noId,
  repeat,
  blockedSong,
  blockedArtist,
  duplicateSong,
  recentlyPlayed,
  podcast,
  notAllowedType,
  notOfficialArtist,
  tooShort,
  tooLong,
  alternateVersion,
  artistCap,
}

/// A song that passed curation, with what is known about it.
class CuratedSong {
  const CuratedSong(this.song, this.info);

  final SongModel song;
  final TrackInfo? info;
}

/// Decides which radio candidates belong in a music queue. Pure: no I/O.
///
/// One instance serves one radio session. Feed it pages with [accept]; when
/// too few songs qualified, [relax] moves one step down the policy's ladder and
/// re-checks the songs that only failed for being too strict.
class RadioCurator {
  RadioCurator({required this.policy, required SongModel seed})
      : _seedArtist = _primaryArtist(seed.artist),
        _exempt = _versionWords(seed.title),
        _blocklist = (policy.blockedSongIds.isEmpty &&
                policy.blockedArtistKeys.isEmpty)
            ? BlocklistSnapshot.empty
            : BlocklistSnapshot(
                songIds: policy.blockedSongIds,
                artistKeys: policy.blockedArtistKeys,
              ) {
    _seenIds.add(seed.id);
    _remember(seed);
  }

  final CurationPolicy policy;
  final String _seedArtist;
  final Set<String> _exempt;
  final BlocklistSnapshot _blocklist;

  int _step = 0;
  final Set<String> _seenIds = {};
  final Set<String> _deferredIds = {};

  /// Credited artists seen per normalised title, to spot one song uploaded
  /// twice or credited in a different order.
  final Map<String, List<Set<String>>> _creditsByTitle = {};
  final Map<String, int> _artistCounts = {};
  final List<CuratedSong> _deferred = [];

  /// Songs accepted so far, not counting the seed.
  int accepted = 0;

  /// How many candidates were dropped, by reason. For the debug log.
  final Map<DropReason, int> dropped = {};

  CurationStep get _current => policy.ladder[_step];

  /// The strictness currently applied.
  CurationLevel get level => _current.level;

  /// True when a looser step exists and there are songs it could admit.
  bool get canRelax => _step < policy.ladder.length - 1 && _deferred.isNotEmpty;

  /// Checks a page and returns the songs that qualify, in page order.
  List<CuratedSong> accept(RadioPage page) {
    final result = <CuratedSong>[];
    for (final song in page.songs) {
      final candidate = CuratedSong(song, page.infoFor(song.id));
      final verdict = _check(candidate, recheck: false);
      if (verdict == null) {
        _take(candidate);
        result.add(candidate);
      } else {
        _drop(candidate, verdict);
      }
    }
    return result;
  }

  /// Moves one step down the ladder and re-checks the deferred songs.
  List<CuratedSong> relax() {
    if (_step >= policy.ladder.length - 1) return const [];
    _step++;
    final pending = List<CuratedSong>.of(_deferred);
    _deferred.clear();
    _deferredIds.clear();
    final result = <CuratedSong>[];
    for (final candidate in pending) {
      final verdict = _check(candidate, recheck: true);
      if (verdict == null) {
        _take(candidate);
        result.add(candidate);
      } else if (_isDeferrable(verdict)) {
        _deferred.add(candidate);
        _deferredIds.add(candidate.song.id);
      } else {
        _count(verdict);
      }
    }
    return result;
  }

  /// One line for the debug log. Contains counts only.
  String summary() {
    final parts = dropped.entries.map((e) => '${e.key.name}=${e.value}').join(', ');
    return 'kept $accepted at ${level.name}${parts.isEmpty ? '' : ', dropped $parts'}';
  }

  // ---- checks -------------------------------------------------------------

  /// Null when the candidate qualifies, otherwise the reason it does not.
  DropReason? _check(CuratedSong c, {required bool recheck}) {
    final song = c.song;
    final info = c.info;

    if (song.id.isEmpty) return DropReason.noId;
    if (!recheck && (_seenIds.contains(song.id) || _deferredIds.contains(song.id))) return DropReason.repeat;
    if (_seenIds.contains(song.id)) return DropReason.repeat;
    if (!_blocklist.isEmpty) {
      final blockReason = _blocklist.reasonForSong(song);
      if (blockReason != null) {
        return blockReason.isSong
            ? DropReason.blockedSong
            : DropReason.blockedArtist;
      }
    }
    if (policy.avoidIds.contains(song.id)) return DropReason.recentlyPlayed;
    if (_isDuplicate(song)) return DropReason.duplicateSong;

    if (info != null) {
      if (info.kind == TrackKind.podcast) return DropReason.podcast;
      if (!_typeAllowed(info.kind)) return DropReason.notAllowedType;
      // A user channel is never an official artist, whatever the song type.
      if (info.kind != TrackKind.unknown && !info.artistOfficial) return DropReason.notOfficialArtist;

      if (info.durationKnown) {
        if (song.duration < policy.minDuration) return DropReason.tooShort;
        if (song.duration > policy.maxDuration) return DropReason.tooLong;
      }
    } else {
      // No label at all (fallback source): the length is still known.
      if (song.duration > Duration.zero) {
        if (song.duration < policy.minDuration) return DropReason.tooShort;
        if (song.duration > policy.maxDuration) return DropReason.tooLong;
      }
    }

    if (policy.dropAlternateVersions && _hasAlternateVersion(song.title)) return DropReason.alternateVersion;

    final artist = _primaryArtist(song.artist);
    final used = _artistCounts[artist] ?? 0;
    final cap = (artist == _seedArtist ? policy.maxFromSeedArtist : policy.maxPerArtist) + _current.extraPerArtist;
    if (used >= cap) return DropReason.artistCap;

    return null;
  }

  bool _typeAllowed(TrackKind kind) {
    switch (kind) {
      case TrackKind.podcast:
        return false;
      case TrackKind.unknown:
      case TrackKind.officialAudio:
      case TrackKind.officialVideo:
        return true;
      case TrackKind.officialSource:
        return level != CurationLevel.strict;
      case TrackKind.userUpload:
      case TrackKind.other:
        return level == CurationLevel.lenient;
    }
  }

  /// Reasons a looser step could overturn.
  bool _isDeferrable(DropReason reason) =>
      reason == DropReason.notAllowedType || reason == DropReason.artistCap;

  void _take(CuratedSong c) {
    _seenIds.add(c.song.id);
    _remember(c.song);
    final artist = _primaryArtist(c.song.artist);
    _artistCounts[artist] = (_artistCounts[artist] ?? 0) + 1;
    accepted++;
  }

  void _drop(CuratedSong c, DropReason reason) {
    if (_isDeferrable(reason) && _step < policy.ladder.length - 1) {
      _deferred.add(c);
      _deferredIds.add(c.song.id);
    }
    _count(reason);
  }

  void _count(DropReason reason) => dropped[reason] = (dropped[reason] ?? 0) + 1;

  // ---- text rules ---------------------------------------------------------

  static String _primaryArtist(String artist) => primaryArtistKey(artist);

  /// The title with versions, features and punctuation removed, so two uploads
  /// of one song share it.
  static String _titleKey(String raw) {
    var title = raw.toLowerCase();
    title = title.replaceAll(RegExp(r'[\(\[][^\)\]]*[\)\]]'), ' ');
    title = title.replaceAll(RegExp(r'\s[-–—]\s.*$'), ' ');
    title = title.replaceAll(RegExp(r'(feat|ft|featuring)\.?.*$'), ' ');
    return title.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');
  }

  static String _plain(String name) => name.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '').toLowerCase();

  /// Every artist credited on [song], so "A, B" and "B, A" overlap. Featured
  /// names are read from the title too ("(feat. B)", "(Duet with B)"), because
  /// one upload may list only the lead artist and another only the guest.
  static Set<String> _credits(SongModel song) {
    final names = <String>[...song.artist.split(RegExp(r'[,&]'))];
    final title = song.title;
    for (final m in RegExp(r'[\(\[]\s*(?:feat\.?|ft\.?|featuring|duet with|with)\s+([^\)\]]+)[\)\]]', caseSensitive: false)
        .allMatches(title)) {
      names.addAll(m.group(1)!.split(RegExp(r'[,&]|and', caseSensitive: false)));
    }
    final open = RegExp(r'(?:feat\.?|ft\.?|featuring)\s+([^\(\)\[\]]+)$', caseSensitive: false).firstMatch(title);
    if (open != null) names.addAll(open.group(1)!.split(RegExp(r'[,&]|and', caseSensitive: false)));
    return {
      for (final name in names)
        if (_plain(name).isNotEmpty) _plain(name),
    };
  }

  bool _isDuplicate(SongModel song) {
    final known = _creditsByTitle[_titleKey(song.title)];
    if (known == null) return false;
    final credits = _credits(song);
    return known.any((seen) => seen.intersection(credits).isNotEmpty);
  }

  void _remember(SongModel song) =>
      (_creditsByTitle[_titleKey(song.title)] ??= []).add(_credits(song));

  /// Words that mark a recording as a different version of a song. Plain
  /// phrases match anywhere; ambiguous words (a song may simply be called
  /// "Live Forever") only count inside brackets or after a dash.
  static final Map<String, RegExp> _anywhere = {
    'sped up': RegExp(r'\b(sped|speed)[\s-]?up\b'),
    'slowed': RegExp(r'\bslowed\b'),
    'reverb': RegExp(r'\breverb\b'),
    'nightcore': RegExp(r'\bnightcore\b'),
    '8d': RegExp(r'\b8d\b'),
    'bass boosted': RegExp(r'\bbass[\s-]?boosted\b'),
    'karaoke': RegExp(r'\bkaraoke\b'),
  };

  static final Map<String, RegExp> _qualified = {
    'live': RegExp(r'(?:[\(\[]|\s[-–—]\s)[^\)\]]*\blive\b'),
    'cover': RegExp(r'(?:[\(\[]|\s[-–—]\s)[^\)\]]*\bcover\b'),
    'instrumental': RegExp(r'(?:[\(\[]|\s[-–—]\s)[^\)\]]*\binstrumental\b'),
  };

  static Set<String> _versionWords(String title) {
    final lower = title.toLowerCase();
    return {
      for (final e in _anywhere.entries)
        if (e.value.hasMatch(lower)) e.key,
      for (final e in _qualified.entries)
        if (e.value.hasMatch(lower)) e.key,
    };
  }

  bool _hasAlternateVersion(String title) {
    final lower = title.toLowerCase();
    for (final e in _anywhere.entries) {
      if (!_exempt.contains(e.key) && e.value.hasMatch(lower)) return true;
    }
    for (final e in _qualified.entries) {
      if (!_exempt.contains(e.key) && e.value.hasMatch(lower)) return true;
    }
    return false;
  }
}
