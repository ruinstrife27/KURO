import 'playlist_model.dart';
import 'song_model.dart';

/// Deterministic, offline-first genre attribution for Year Wrapped.
/// Combines containing playlist titles, explicit title/album style markers,
/// curated artist style associations, and Unicode script hints before gently
/// falling back to onboarding vibes only when plays carry no direct cues.
class WrappedGenreClassifier {
  const WrappedGenreClassifier._();

  static const List<_GenreRule> _rules = [
    _GenreRule(
      genre: 'OPM',
      playlistKeywords: ['opm', 'pinoy', 'tagalog', 'manila', 'harana', 'kundiman', 'p-pop', 'ppop'],
      songKeywords: ['harana', 'kundiman', 'tagalog', 'opm'],
      artists: [
        'ben&ben', 'zack tabudlo', 'moira dela torre',
        'sb19', 'bini', 'hevs abi', 'hev abi', 'al james', 'cup of joe',
        'ivos', 'iv of spades', 'eraserheads', 'parokya ni edgar', 'kamikazee',
        'december avenue', 'silent sanctuary', 'up dharma down', 'udd', 'adie',
        'tj monterde', 'rob deniel', 'sunkissed lola', 'lola amour',
        'makihara', 'juan karlos', 'rico blanco', 'bamboo', 'yeng constantino',
        'kz tandingan', 'morissette', 'sarah geronimo', 'regine velasquez',
        'maki', 'earl agustin', 'amiel sol', 'tono', 'munimuni', 'over october',
        'arthur miguel', 'janine teñoso', 'janine tenoso', 'flow g', 'skusta clee',
        'shanti dope', 'gloc-9', 'gloc 9', 'andrew e',
        'hale', 'cueshe', 'cueshé', 'rivermaya', 'sponge cola', 'sugarfree',
        'moonstar88', 'urbandub', 'franco', 'itchyworms', 'callalily',
        'mayonnaise', '6cyclemind', 'south border', 'kitchie nadal',
        'barbie almalbis',
      ],
    ),
    _GenreRule(
      genre: 'Pinoy R&B',
      playlistKeywords: ['pinoy r&b', 'opm r&b', 'tagalog r&b', 'manila sound'],
      songKeywords: ['pagsamo', 'oksihina', 'binibini', 'pasilyo', 'palagi'],
      artists: [
        'arthur nery', 'dionela', 'jay r', 'kyla', 'alisson shore',
        'because', 'just hush', 'denise julia', 'jolianne', 'paul pablo',
        'kris lawrence', 'marion aunor', 'quest', 'thyro', 'yumi',
      ],
    ),
    _GenreRule(
      genre: 'Phonk',
      playlistKeywords: ['phonk', 'drift', 'memphis', 'cowbell'],
      songKeywords: ['phonk', 'drift', 'cowbell', 'sped up phonk'],
      artists: [
        'kordhell', 'dvrst', 'playaphonk', 'interworld', 'shadxwbxrn',
        'ghostface playa', 'pharmacist', 'hxvvxn', 'mxracle', 'djonga',
        'kslv noh', 'hensonn', 'moon deity',
        'prxsxnt fxture', 'scxr soul', 'zxcursed', 'twisty', 'lumi athena',
      ],
    ),
    _GenreRule(
      genre: 'Brazilian Phonk',
      playlistKeywords: ['brazilian phonk', 'baile', 'funk', 'montagem'],
      songKeywords: ['montagem', 'automotivo', 'sequencia', 'toma', 'baile', 'medusa funk'],
      artists: [
        'bibi babydoll', 'mc gw', 'dj ramon sucesso', 'slowboy', 'jmilton',
        'dj nk3', 'sxid', 'rvfv', 'ogryzek', 'nakama', 'atx',
      ],
    ),
    _GenreRule(
      genre: 'K-Pop',
      playlistKeywords: ['k-pop', 'kpop', 'korean pop', 'seoul'],
      songKeywords: ['(ver.)', 'k-pop', 'kpop'],
      artists: [
        'bts', 'blackpink', 'twice', 'newjeans', 'lesserafim', 'le sserafim',
        'stray kids', 'aespa', 'ive', 'seventeen', 'exo', 'nct', 'enhypen',
        'itzy', 'red velvet', 'iu', 'jung kook', 'jungkook', 'jimin', 'v',
        'rose', 'rosé', 'lisa', 'jennie', 'txt', 'tomorrow x together',
        'illit', 'babymonster', 'kiss of life', 'stayc', 'riize', 'boynextdoor',
        'bigbang', 'g-dragon', 'taeyeon', 'chungha',
      ],
    ),
    _GenreRule(
      genre: 'J-Pop',
      playlistKeywords: ['j-pop', 'jpop', 'anime', 'city pop', 'vocaloid'],
      songKeywords: ['anime op', 'city pop', 'vocaloid', 'j-pop', 'jpop'],
      artists: [
        'yoasobi', 'ado', 'kenshi yonezu', 'fujii kaze', 'king gnu', 'imase',
        'vaundy', 'official hige dandism', 'aimer', 'eve', 'yuuri',
        'mrs. green apple', 'yorushika', 'radwimps', 'tatsuro yamashita',
        'mariya takeuchi', 'anri', 'miki matsubara', 'babymetal', 'perfume',
        'creepynuts', 'creepy nuts', 'one ok rock', 'atan',
      ],
    ),
    _GenreRule(
      genre: 'Pop',
      playlistKeywords: ['pop', 'top hits', 'mainstream', 'synth pop'],
      songKeywords: ['synth pop', 'radio edit'],
      artists: [
        'taylor swift', 'ariana grande', 'olivia rodrigo', 'sabrina carpenter',
        'dua lipa', 'billie eilish', 'ed sheeran', 'justin bieber', 'shawn mendes',
        'charlie puth', 'katy perry', 'lady gaga', 'harry styles', 'gracie abrams',
        'chappell roan', 'tate mcrae', 'benson boone', 'bruno mars', 'adele',
        'coldplay', 'maroon 5', 'the neighbourhood', 'conan gray',
        'troye sivan', 'camila cabello', 'selena gomez', 'halsey', 'lorde',
        'doja cat', 'miley cyrus',
      ],
    ),
    _GenreRule(
      genre: 'Soft Pop',
      playlistKeywords: ['soft pop', 'acoustic pop', 'mellow', 'easy listening'],
      songKeywords: ['acoustic', 'unplugged', 'stripped'],
      artists: [
        'lauv', 'jeremy zucker', 'niki', 'clairo', 'beabadoobee',
        'girl in red', 'mxmtoon', 'alec benjamin', 'sasha alex sloan',
        'maisie peters', 'lany', 'john mayer', 'norah jones', 'james arthur',
        'lewis capaldi', 'stephen sanchez',
      ],
    ),
    _GenreRule(
      genre: 'Alternative R&B',
      playlistKeywords: ['alternative r&b', 'alt r&b', 'dark r&b', 'moody r&b'],
      songKeywords: ['slowed', 'reverb', 'after hours'],
      artists: [
        'the weeknd', 'frank ocean', 'sza', 'brent faiyaz', 'daniel caesar',
        'giveon', 'summer walker', 'bryson tiller', 'partynextdoor', 'chase atlantic',
        'steve lacy', 'kali uchis', 'fka twigs', 'khalid', 'tory lanez',
        'joji', 'keshi', 'dean', 'bibi', 'dprian', 'dpr ian', '6lack',
      ],
    ),
    _GenreRule(
      genre: 'R&B / Soul',
      playlistKeywords: ['r&b', 'soul', 'smooth', 'neo soul'],
      songKeywords: ['soul', 'groove'],
      artists: [
        'chris brown', 'usher', 'alicia keys', 'h.e.r.', 'her', 'ne-yo',
        'trey songz', 'miguel', 'anderson .paak', 'silk sonic', 'victoria monet',
        'coco jones', 'kehlani', 'ella mai', 'snoh aalegra', 'leon bridges',
        'beyonce', 'beyoncé', 'rihanna', 'mariah carey',
      ],
    ),
    _GenreRule(
      genre: 'Hip-Hop & Rap',
      playlistKeywords: ['hip-hop', 'hip hop', 'rap', 'trap', 'drill', 'bars'],
      songKeywords: ['freestyle', 'cypher', 'remix', 'feat.', 'ft.', 'trap'],
      artists: [
        'kendrick lamar', 'drake', 'travis scott', 'kanye west', 'ye',
        'j. cole', 'j cole', 'metro boomin', 'future', '21 savage', 'playboi carti',
        'lil uzi vert', 'tyler, the creator', 'eminem', 'post malone',
        'nicki minaj', 'cardi b', 'megan thee stallion', 'central cee',
        'dave', r'a$ap rocky', 'asap rocky', 'gunna', 'lil baby', 'juice wrld',
        'xxxtentacion', 'kid cudi', 'mac miller', 'denzel curry', 'baby keem',
      ],
    ),
    _GenreRule(
      genre: 'Dream Pop',
      playlistKeywords: ['dream pop', 'shoegaze', 'ethereal', 'ambient pop'],
      songKeywords: ['dream', 'haze', 'fade', 'midnight', 'sunset'],
      artists: [
        'cigarettes after sex', 'beach house', 'men i trust', 'cocteau twins',
        'alvvays', 'mazzy star', 'm83', 'tame impala', 'faye webster',
        'crumb', 'slowdive', 'my bloody valentine', 'the marias', 'the marías',
        'tv girl', 'mac demarco',
      ],
    ),
    _GenreRule(
      genre: 'Indie & Alternative',
      playlistKeywords: ['indie', 'alternative', 'alt', 'bedroom pop'],
      songKeywords: ['indie', 'demo', 'bedroom'],
      artists: [
        'arctic monkeys', 'the 1975', 'the strokes', 'vampire weekend',
        'phoebe bridgers', 'boygenius', 'rex orange county', 'wallows',
        'mitski', 'dominic fike', 'foster the people', 'two door cinema club',
        'cage the elephant', 'glass animals', 'twenty one pilots', 'imagine dragons',
        'haim', 'paramore', 'weezer', 'radiohead', 'oasis', 'nirvana',
      ],
    ),
    _GenreRule(
      genre: 'Lo-Fi',
      playlistKeywords: ['lo-fi', 'lofi', 'chill beats', 'study beats', 'lofi study', 'chillhop'],
      songKeywords: ['lofi', 'lo-fi', 'lofi beats', 'chillhop', 'instrumental beat'],
      artists: [
        'chilledcow', 'lofi girl', 'potsu', 'jinsang', 'kupla', 'idealism',
        'nujabes', 'jdilla', 'j dilla', 'eevee', 'swum', 'sagun', 'rook1e',
        'elijah who', 'sleepy fish', 'beneath the rain',
      ],
    ),
    _GenreRule(
      genre: 'Rock & Metal',
      playlistKeywords: ['rock', 'metal', 'punk', 'grunge', 'hard rock'],
      songKeywords: ['live', 'guitar solo', 'metal', 'rock', 'punk'],
      artists: [
        'linkin park', 'metallica', 'queen', 'ac/dc', 'guns n\' roses',
        'foo fighters', 'green day', 'blink-182', 'my chemical romance',
        'fall out boy', 'panic! at the disco', 'bring me the horizon', 'slipknot',
        'system of a down', 'avenged sevenfold', 'deftones', 'evanescence',
        'the beatles', 'led zeppelin', 'pink floyd', 'red hot chili peppers',
      ],
    ),
    _GenreRule(
      genre: 'Electronic & Dance',
      playlistKeywords: ['edm', 'electronic', 'dance', 'house', 'techno', 'dubstep'],
      songKeywords: ['club mix', 'club edit', 'house', 'techno', 'dubstep', 'trance', 'edm'],
      artists: [
        'calvin harris', 'david guetta', 'martin garrix', 'tiësto', 'tiesto',
        'avicii', 'marshmello', 'the chainsmokers', 'skrillex', 'deadmau5',
        'fred again..', 'fred again', 'disclosure', 'kaytranada', 'odesza',
        'illenium', 'porter robinson', 'flume', 'kygo', 'alan walker', 'zedd',
        'daft punk', 'justice', 'peggy gou',
      ],
    ),
    _GenreRule(
      genre: 'Jazz & Classical',
      playlistKeywords: ['jazz', 'classical', 'piano', 'orchestra', 'bossa nova'],
      songKeywords: ['nocturne', 'sonata', 'symphony', 'concerto', 'prelude', 'etude', 'quartet', 'waltz'],
      artists: [
        'laufey', 'frank sinatra', 'chet baker', 'miles davis', 'bill evans',
        'john coltrane', 'ella fitzgerald', 'louis armstrong', 'ludovico einaudi',
        'max richter', 'yiruma', 'joe hisaishi', 'ryuichi sakamoto', 'chopin',
        'debussy', 'beethoven', 'mozart', 'bach', 'tchaikovsky',
      ],
    ),
    _GenreRule(
      genre: 'Latin & Reggaeton',
      playlistKeywords: ['latin', 'reggaeton', 'salsa', 'urbano', 'bachata'],
      songKeywords: ['reggaeton', 'cumbia', 'salsa', 'bachata'],
      artists: [
        'bad bunny', 'j balvin', 'karol g', 'peso pluma', 'feid', 'rauw alejandro',
        'shakira', 'maluma', 'ozuna', 'daddy yankee', 'rosalía', 'rosalia',
        'anitta', 'becky g', 'luis fonsi', 'nicky jam',
      ],
    ),
  ];

  static final RegExp _hangul = RegExp(r'[\uAC00-\uD7AF\u1100-\u11FF]');
  static final RegExp _kana = RegExp(r'[\u3040-\u30FF]');

  /// Returns ranked primary genre names inferred for [song] (most confident
  /// first), empty when no direct signal matches.
  static List<String> genresForSong(
    SongModel song, {
    Iterable<PlaylistModel> playlists = const [],
  }) {
    final scores = <String, int>{};
    final artistLower = song.artist.trim().toLowerCase();
    final titleLower = song.title.trim().toLowerCase();
    final albumLower = song.album.trim().toLowerCase();
    final primaryArtist = artistLower.split(RegExp(r'\s*[,&]\s*|\s+feat\.?\s+|\s+ft\.?\s+')).first.trim();

    // Check containing playlist names first.
    final containingPlaylists = <String>[];
    for (final p in playlists) {
      if (p.songs.any((s) => s.id == song.id)) {
        containingPlaylists.add(p.title.toLowerCase());
      }
    }

    for (final rule in _rules) {
      var score = 0;

      if (rule.artists.contains(primaryArtist) ||
          rule.artists.any((a) => artistLower == a || artistLower.contains('$a ') || artistLower.contains(' $a'))) {
        score += 5;
      }

      for (final kw in rule.songKeywords) {
        if (titleLower.contains(kw) || albumLower.contains(kw)) {
          score += 2;
        }
      }

      for (final pTitle in containingPlaylists) {
        if (rule.playlistKeywords.any((kw) => pTitle.contains(kw))) {
          score += 4;
        }
      }

      if (score > 0) {
        scores[rule.genre] = (scores[rule.genre] ?? 0) + score;
      }
    }

    // Script heuristics when curated lists missed.
    if (scores.isEmpty) {
      if (_hangul.hasMatch(song.title) || _hangul.hasMatch(song.artist)) {
        scores['K-Pop'] = 3;
      } else if (_kana.hasMatch(song.title) || _kana.hasMatch(song.artist)) {
        scores['J-Pop'] = 3;
      }
    }

    if (scores.isEmpty) return const [];
    final ordered = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [ordered.first.key];
  }

  static const Set<String> _moodTitles = {
    'late night drive',
    'focus mode',
    'chill & relax',
    'opm essentials',
    'workout energy',
    'indie discovery',
  };

  /// Normalizes a curated onboarding genre string cleanly for display, ignoring
  /// mood-only tags so they are never presented as music genres.
  static String? normalizePreferredGenre(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (_moodTitles.contains(lower)) return null;
    if (lower == 'opm classics' || lower == 'opm') return 'OPM';
    if (lower == 'asian pop / k-pop') return 'K-Pop';
    if (lower == 'phonk & drift') return 'Phonk';
    if (lower == 'lo-fi & chill' ||
        lower == 'lofi & chill' ||
        lower == 'lo-fi' ||
        lower == 'lofi') {
      return 'Lo-Fi';
    }
    if (lower == 'rock & alternative') return 'Rock & Alternative';
    if (lower == 'hip-hop & rap') return 'Hip-Hop & Rap';
    if (lower == 'indie & acoustic') return 'Indie & Acoustic';
    if (lower == 'jazz & soul') return 'Jazz & Soul';
    if (lower == 'pop & hits') return 'Pop';
    if (lower == 'classical & ambient') return 'Classical & Ambient';
    return trimmed;
  }
}

class _GenreRule {
  const _GenreRule({
    required this.genre,
    this.playlistKeywords = const [],
    this.songKeywords = const [],
    this.artists = const [],
  });

  final String genre;
  final List<String> playlistKeywords;
  final List<String> songKeywords;
  final List<String> artists;
}
