import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/artist_hit.dart';
import '../../services/artist_details_filler.dart';
import '../../services/artist_key.dart';
import '../../services/favorite_artists_rules.dart';
import '../../services/yt_music_next_client.dart';
import '../screens/artist_screen.dart';
import '../widgets/liquid_glass_toast.dart';

/// What sits under a favourite artist's name: their plays, else whether they
/// are followed or liked.
String favoriteArtistNote(FavoriteArtist artist) {
  if (artist.plays > 0) {
    return artist.plays == 1 ? '1 play' : '${artist.plays} plays';
  }
  return artist.followed ? 'Following' : 'Liked';
}

/// What the section and its "See all" page share: finding the portrait of a
/// favourite who has none, and opening an artist's page however little is
/// known (their page id, one of their songs, or only a name).
mixin FavoriteArtistLookup<T extends StatefulWidget> on State<T> {
  /// Finds the portraits of artists the listener does not follow. Tests give a
  /// fake one so nothing is fetched.
  ArtistDetailsFiller? get fillerOverride;

  /// Finds an artist's page by name. Tests give a fake one.
  Future<List<ArtistHit>> Function(String query)? get searchOverride;

  late final ArtistDetailsFiller _filler =
      fillerOverride ?? ArtistDetailsFiller();

  /// Portraits found by name, by artist key. A key with an empty string was
  /// asked for and has none.
  final Map<String, String> found = {};
  final Set<String> _asked = {};

  /// Looks up the portraits of [artists] that have none, once each.
  void fillMissing(List<FavoriteArtist> artists) {
    for (final artist in artists) {
      if (artist.imageUrl != null || !_asked.add(artist.key)) continue;
      unawaited(_lookUp(artist));
    }
  }

  /// Opens the artist's page: by its id when known, else through one of their
  /// songs, else by searching the name.
  Future<void> openArtist(FavoriteArtist artist, String? imageUrl) async {
    final navigator = Navigator.of(context);
    var id = artist.browseId;
    if (id == null && artist.songId.isEmpty) {
      id = await _findPageId(artist);
      if (id == null) {
        if (mounted) {
          LiquidGlassToast.show(
            context,
            message: 'Could not open ${artist.name}',
            subtitle: 'Check your connection and try again',
            icon: Icons.person_off_outlined,
          );
        }
        return;
      }
    }
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ArtistScreen(
          browseId: id,
          songId: id == null ? artist.songId : null,
          name: artist.name,
          imageUrl: imageUrl,
        ),
      ),
    );
  }

  /// The artist's page id: the one known, else found by name, else through one
  /// of their songs. Null when none can be found.
  Future<String?> resolveBrowseId(FavoriteArtist artist) async {
    final known = artist.browseId;
    if (known != null && known.isNotEmpty) return known;
    final byName = await _findPageId(artist);
    if (byName != null) return byName;
    if (artist.songId.isEmpty) return null;
    try {
      return await YtMusicNextClient.shared
          .seedArtistId(artist.songId)
          .timeout(ArtistDetailsFiller.timeout);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _findPageId(FavoriteArtist artist) async {
    try {
      final search =
          searchOverride ??
          (query) => YtMusicNextClient.shared.searchArtists(query);
      final hits = await search(
        artist.name,
      ).timeout(ArtistDetailsFiller.timeout);
      for (final hit in hits) {
        if (hit.browseId.isNotEmpty &&
            primaryArtistKey(hit.name) == artist.key) {
          return hit.browseId;
        }
      }
    } catch (_) {
      // Falls through to "could not open".
    }
    return null;
  }

  Future<void> _lookUp(FavoriteArtist artist) async {
    final details = await _filler.byName(artist.name);
    if (!mounted) return;
    final url = details.photoUrl ?? '';
    if (url.isEmpty) return;
    setState(() => found[artist.key] = url);
  }
}
