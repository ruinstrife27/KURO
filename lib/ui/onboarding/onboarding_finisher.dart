import '../../models/followed_artist.dart';
import '../../models/onboarding_profile.dart';
import '../../providers/app_bootstrap.dart';
import '../../providers/artists_for_you_provider.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/home_feed_provider.dart';
import '../../providers/library_provider.dart';
import '../../services/artist_pick_service.dart';

/// What happens while "Building your home" shows: the picked artists are
/// followed, then the first feed is loaded from the picks (the profile is
/// already saved, which is what the feed reads).
typedef OnboardingFinish = Future<void> Function(
  OnboardingProfile profile,
  List<ArtistChoice> artists,
  void Function(String phase) onPhase,
);

class OnboardingFinisher {
  const OnboardingFinisher._();

  /// Longest the first load may take before Home opens with what it has.
  static const loadLimit = Duration(seconds: 12);

  /// The real thing, bound to the app's providers.
  static OnboardingFinish live({
    required LibraryProvider library,
    required ConnectivityProvider connectivity,
    required HomeFeedProvider feed,
    required ArtistsForYouProvider artists,
    ArtistPickService? service,
  }) {
    final picker = service ?? ArtistPickService();
    return (profile, choices, onPhase) async {
      // Follows added before the library has read its saved list would be
      // overwritten by that read.
      await AppBootstrap.libraryReady(library);

      if (choices.isNotEmpty) {
        onPhase(choices.length == 1 ? 'Following ${choices.first.name}' : 'Following ${choices.first.name} and ${choices.length - 1} more');
        final ids = await Future.wait([for (final c in choices) picker.resolveId(c)]);
        for (var i = 0; i < choices.length; i++) {
          final id = ids[i];
          if (id != null && !library.isFollowing(id)) {
            await library.toggleFollow(FollowedArtist(browseId: id, name: choices[i].name));
          }
        }
      }

      onPhase('Finding music for you');
      await AppBootstrap.run(library: library, connectivity: connectivity, feed: feed, artists: artists, limit: loadLimit);
    };
  }
}
