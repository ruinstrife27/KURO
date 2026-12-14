import '../models/artist_hit.dart';
import '../models/artist_suggestion.dart';
import 'artist_key.dart';

/// Where a priority artist came from, which sets how strongly they are boosted.
enum PriorityTier {
  /// Named outright by the app's owner.
  named,

  /// From the owner's "Trending Music PH 2026" list.
  trending,
}

/// An artist KURO leads with while a listener has little history of their own.
class PriorityArtist {
  const PriorityArtist(this.name, this.tier, [this.browseId]);

  /// The artist's name as their page spells it (checked against the real pages).
  final String name;
  final PriorityTier tier;

  /// The artist's page id (`UC…`), shipped so the introduction can offer them
  /// with no lookup. Null falls back to searching by name.
  final String? browseId;

  String get key => primaryArtistKey(name);
}

/// Every number behind the priority boost. Starting guesses meant to be tuned.
///
/// The boost is `tierWeight * fade(plays)`, where `plays` is the listener's
/// history plus favourites. It is whole while the listener is new, falls in a
/// straight line as they listen, and is gone once they have enough history of
/// their own to recommend from.
class PriorityWeights {
  const PriorityWeights({
    this.fullUntil = 8,
    this.zeroAt = 40,
    this.namedWeight = 1.0,
    this.trendingWeight = 0.6,
    this.feedSlots = 2,
    this.rowSlots = 8,
  });

  /// Up to this many plays the boost is whole.
  final int fullUntil;

  /// From this many plays on there is no boost. Kept under the 50 songs the
  /// history holds, so a listener who never favourites anything still outgrows it.
  final int zeroAt;

  final double namedWeight;
  final double trendingWeight;

  /// Most priority artists searched for in the first feed (of its six searches).
  final int feedSlots;

  /// Most priority artists in the "Artists you might like" row.
  final int rowSlots;
}

/// The priority artists and the rules that use them. Pure: no network, no clock
/// (the day is passed in), no storage.
///
/// Every name was looked up on YouTube Music and matched an artist page exactly,
/// except that "Janine" on the source list is the artist whose page is named
/// "Janine Berdin". Four of them (UDS, Jayson Sia, Mico Salazar, ambo dolores)
/// have only small channel pages, so they come after the others.
class PriorityArtists {
  const PriorityArtists._();

  static const weights = PriorityWeights();

  static const all = <PriorityArtist>[
    // Named by the owner.
    PriorityArtist('Joji', PriorityTier.named, 'UCXi-Rme73-wjVK5IE78a3SQ'),
    PriorityArtist('Laufey', PriorityTier.named, 'UCJtROTPxo3qnEzww8JyDxuA'),
    PriorityArtist('Daniel Caesar', PriorityTier.named, 'UCcbtSIy5DlnpVIxW8hIvxBw'),
    PriorityArtist('Arthur Nery', PriorityTier.named, 'UCnV3y1lEw750nsOcXhh4nlw'),
    PriorityArtist('Adie', PriorityTier.named, 'UCEjkelZik-VC4OFG7hwZcbg'),
    PriorityArtist('FitterKarma', PriorityTier.named, 'UCVZoM1H-jFwni_C4nogarjw'),
    PriorityArtist('Dionela', PriorityTier.named, 'UCqGVPcPVBDHc0iJMv-lelHQ'),
    // From the trending list: full artist pages first.
    PriorityArtist('Cup of Joe', PriorityTier.trending, 'UCgz-JXAkpKjIli7OTg_QM5g'),
    PriorityArtist('Zack Tabudlo', PriorityTier.trending, 'UCk_fq1NTFHNeZwHw2bcFE1g'),
    PriorityArtist('Maki', PriorityTier.trending, 'UCp0zAalXFeo-0D3geSpHMfA'),
    PriorityArtist('SB19', PriorityTier.trending, 'UC-YygbRRLygpuwCOOnOcn7g'),
    PriorityArtist('BINI', PriorityTier.trending, 'UC_hHN8w3v5AvhJ-krvylfiQ'),
    PriorityArtist('Ben&Ben', PriorityTier.trending, 'UCJP1ja0mfMvS5y_3V_PIaiw'),
    PriorityArtist('IV OF SPADES', PriorityTier.trending, 'UCDXTJp6GlR2jDTy_M09ym3Q'),
    PriorityArtist('TJ Monterde', PriorityTier.trending, 'UCe31HAk8IQ2NJgQ9C2rFOIw'),
    PriorityArtist('Janine Berdin', PriorityTier.trending, 'UChNvC04eQWlooUViSXr3NAg'),
    PriorityArtist('Lola Amour', PriorityTier.trending, 'UCqk_YtTMFaakpeDKvy_dD7Q'),
    PriorityArtist('December Avenue', PriorityTier.trending, 'UCt8mVrdKyR0JvkuXs2HOmvg'),
    PriorityArtist('Rob Deniel', PriorityTier.trending, 'UC5Qxidh_M28StzrJrn6DWBA'),
    PriorityArtist('Dilaw', PriorityTier.trending, 'UCmu6s82eBTMnYc8xMyhSvDQ'),
    PriorityArtist('Al James', PriorityTier.trending, 'UCxqbNjzMe9KOegPvSE3l5ww'),
    PriorityArtist('Skusta Clee', PriorityTier.trending, 'UCzbGQ1-t-pdd9fOlLmcjQ5Q'),
    PriorityArtist('Yuridope', PriorityTier.trending, 'UCBntXM4kORuRgdT3WU9Q0Vw'),
    PriorityArtist('Flow G', PriorityTier.trending, 'UCUxcRvhDz_5Lv4PGjieVV3Q'),
    PriorityArtist('KZ Tandingan', PriorityTier.trending, 'UCCJPQ0yfQbqHEXzZne_jYeg'),
    PriorityArtist('Sam Concepcion', PriorityTier.trending, 'UCkPPxWvGVBNCV9J5lDAuWRQ'),
    PriorityArtist('anees', PriorityTier.trending, 'UCuPEHdtdx7XilrGFlKyjXzQ'),
    PriorityArtist('Amiel Sol', PriorityTier.trending, 'UCoVWr481S40HdDXBxYUESmQ'),
    PriorityArtist('NIKI', PriorityTier.trending, 'UCFeCzD2Fqr3jlMcGTt0Jnlg'),
    PriorityArtist('Juan Caoile', PriorityTier.trending, 'UC0-Q7Mv32yL_Btk6JIHFV7Q'),
    PriorityArtist('Skyforce', PriorityTier.trending, 'UC1hlaMrIpl_-wgnZhrPZXLg'),
    PriorityArtist('Olivia Dean', PriorityTier.trending, 'UC6GBKGYX6b3guHlqHLx6IzQ'),
    PriorityArtist('Sabrina Carpenter', PriorityTier.trending, 'UCz51ZodJbYUNfkdPHOjJKKw'),
    PriorityArtist('Taylor Swift', PriorityTier.trending, 'UCPC0L1d253x-KuMNwa05TpA'),
    PriorityArtist('Bruno Mars', PriorityTier.trending, 'UCZn4r7heNOPY-C43YIywnVA'),
    PriorityArtist('Justin Bieber', PriorityTier.trending, 'UCGvj8kfUV5Q6lzECIrGY19g'),
    // Small channel pages: still theirs, but last.
    PriorityArtist('ambo dolores', PriorityTier.trending, 'UC4lwDgv23eaEnusrxAOMZqA'),
    PriorityArtist('UDS', PriorityTier.trending, 'UCUcBMR8gVYo-Ubd0-Omu8Pw'),
    PriorityArtist('Jayson Sia', PriorityTier.trending, 'UCYV_Xw90kyeUTL5bREY0X0w'),
    PriorityArtist('Mico Salazar', PriorityTier.trending, 'UC7xQVG8s4_9Iz-VIKtyHgDw'),
  ];

  /// 1 while the listener is new, falling to 0 as their history grows.
  static double fade(int plays, {PriorityWeights w = weights}) {
    if (plays <= w.fullUntil) return 1;
    if (plays >= w.zeroAt) return 0;
    return (w.zeroAt - plays) / (w.zeroAt - w.fullUntil);
  }

  /// [fade] in quarters (0 to 4), to tell when a saved list is out of date.
  static int bucket(int plays, {PriorityWeights w = weights}) => (fade(plays, w: w) * 4).ceil();

  static double tierWeight(PriorityTier tier, {PriorityWeights w = weights}) =>
      tier == PriorityTier.named ? w.namedWeight : w.trendingWeight;

  /// The boost for each priority artist (by key) at [plays]; empty once it is gone.
  static Map<String, double> boostsByKey(
    int plays, {
    List<PriorityArtist> list = all,
    PriorityWeights w = weights,
  }) {
    final f = fade(plays, w: w);
    if (f <= 0) return const {};
    return {for (final a in list) a.key: tierWeight(a.tier, w: w) * f};
  }

  /// True when a song's [songArtist] is [artist]. Short names must match whole
  /// ("Adie" is not "Adie Beats"); longer ones may carry extra words.
  static bool matches(PriorityArtist artist, String songArtist) {
    final a = _squash(artist.name);
    final b = _squash(primaryArtistName(songArtist));
    if (a.isEmpty || b.isEmpty) return false;
    if (a == b) return true;
    return a.length >= 8 && (b.startsWith(a) || a.startsWith(b)) && b.length >= 8;
  }

  /// The first of [hits] (an artist search for [artist]'s name) that is them, or
  /// null when none is. Names are compared as [matches] does.
  static ArtistHit? pickHit(PriorityArtist artist, Iterable<ArtistHit> hits) {
    for (final hit in hits) {
      if (hit.browseId.isNotEmpty && matches(artist, hit.name)) return hit;
    }
    return null;
  }

  /// The priority artist [name] is, if any.
  static PriorityArtist? lookup(String name, {List<PriorityArtist> list = all}) {
    for (final a in list) {
      if (matches(a, name)) return a;
    }
    return null;
  }

  /// What the introduction offers first: every named artist, then the trending
  /// ones in list order, up to [limit].
  static List<PriorityArtist> forOnboarding({int limit = 12, List<PriorityArtist> list = all}) {
    final named = [for (final a in list) if (a.tier == PriorityTier.named) a];
    final rest = [for (final a in list) if (a.tier != PriorityTier.named) a];
    return [...named, ...rest].take(limit).toList();
  }

  /// Names to search for in the first feed: one named, then one trending,
  /// turning with [day] so the feed is not the same every time. Fewer (or none)
  /// as the listener's history grows. Artists in [exclude] (keys) are left out.
  static List<String> feedPicks({
    required int plays,
    required int day,
    Set<String> exclude = const {},
    List<PriorityArtist> list = all,
    PriorityWeights w = weights,
  }) {
    final slots = (w.feedSlots * fade(plays, w: w)).round();
    if (slots <= 0) return const [];
    return [for (final a in _alternate(list, day, exclude).take(slots)) a.name];
  }

  /// Who fills the "Artists you might like" row: named and trending taking
  /// turns, rotating with [day]; fewer as history grows. [exclude] holds keys.
  static List<PriorityArtist> rowPicks({
    required int plays,
    required int day,
    Set<String> exclude = const {},
    List<PriorityArtist> list = all,
    PriorityWeights w = weights,
  }) {
    final slots = (w.rowSlots * fade(plays, w: w)).ceil();
    if (slots <= 0) return const [];
    return _alternate(list, day, exclude).take(slots).toList();
  }

  /// Real suggestions first, then priority ones between them: one priority
  /// artist after each real one, and the rest of whichever list is longer after.
  /// Duplicates (by name) are dropped; at most [limit].
  static List<ArtistSuggestion> blend(List<ArtistSuggestion> real, List<ArtistSuggestion> priority, {int limit = 20}) {
    final out = <ArtistSuggestion>[];
    final seen = <String>{};
    void add(ArtistSuggestion s) {
      if (out.length < limit && seen.add(primaryArtistKey(s.name))) out.add(s);
    }

    final longest = real.length > priority.length ? real.length : priority.length;
    for (var i = 0; i < longest; i++) {
      if (i < real.length) add(real[i]);
      if (i < priority.length) add(priority[i]);
    }
    return out;
  }

  /// Named and trending artists in turn, each group turned by [day].
  static List<PriorityArtist> _alternate(List<PriorityArtist> list, int day, Set<String> exclude) {
    List<PriorityArtist> group(PriorityTier tier) {
      final items = [for (final a in list) if (a.tier == tier && !exclude.contains(a.key)) a];
      if (items.isEmpty) return items;
      final shift = day.abs() % items.length;
      return [...items.sublist(shift), ...items.sublist(0, shift)];
    }

    final named = group(PriorityTier.named);
    final trending = group(PriorityTier.trending);
    final out = <PriorityArtist>[];
    for (var i = 0; i < named.length || i < trending.length; i++) {
      if (i < named.length) out.add(named[i]);
      if (i < trending.length) out.add(trending[i]);
    }
    return out;
  }

  static String _squash(String text) => text.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
}

/// The first credited artist of a song as written ("Daniel Caesar, H.E.R." gives "Daniel Caesar").
String primaryArtistName(String artist) => artist.split(',').first.trim();
