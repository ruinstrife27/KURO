import 'song_model.dart';

/// A playlist from the service (not one the listener made): what its page shows.
class PlaylistPage {
  const PlaylistPage({
    required this.playlistId,
    required this.title,
    this.owner = '',
    this.thumbnailUrl,
    this.description = '',
    this.stats = '',
    this.tracks = const [],
    this.continuation,
  });

  /// The playlist's id, without the `VL` that browsing it adds.
  final String playlistId;
  final String title;

  /// Who made it, as the page words it ("Playlist • 2026" when it names nobody).
  final String owner;
  final String? thumbnailUrl;
  final String description;

  /// "101K views · 90 tracks · 4 hours, 32 minutes", as given.
  final String stats;

  /// The playable tracks; ones the service lists as unavailable are left out.
  final List<SongModel> tracks;

  /// Token for the tracks after these, when the playlist is longer than one page.
  final String? continuation;

  bool get hasMore => continuation != null;

  PlaylistPage withMore(List<SongModel> more, {String? continuation}) {
    final known = {for (final s in tracks) s.id};
    return PlaylistPage(
      playlistId: playlistId,
      title: title,
      owner: owner,
      thumbnailUrl: thumbnailUrl,
      description: description,
      stats: stats,
      tracks: [...tracks, for (final s in more) if (known.add(s.id)) s],
      continuation: continuation,
    );
  }
}
