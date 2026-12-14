import 'package:flutter/foundation.dart';

import 'storage_service.dart';

/// The sections of the online Home that the listener can move or hide. The
/// resume card and the connection notices stay at the top.
enum HomeSection {
  quickPicks,
  keepListening,
  account,
  mixes,
  favoriteArtists,
  artistsForYou,
  madeForYou,
  playlists,
  trending,
  community,
  moods,
  fresh,
}

extension HomeSectionText on HomeSection {
  String get label => switch (this) {
    HomeSection.quickPicks => 'On repeat',
    HomeSection.keepListening => 'Keep listening',
    HomeSection.account => 'From your YouTube Music',
    HomeSection.mixes => 'Your mixes',
    HomeSection.favoriteArtists => 'Your favorite artists',
    HomeSection.artistsForYou => 'Artists you might like',
    HomeSection.madeForYou => 'Made for you',
    HomeSection.playlists => 'Your playlists',
    HomeSection.trending => 'Trending now',
    HomeSection.community => 'Community playlists',
    HomeSection.moods => 'Moods & moments',
    HomeSection.fresh => 'Fresh finds',
  };
}

/// The order of the Home sections and which are hidden.
@immutable
class HomeLayout {
  HomeLayout({
    List<HomeSection> order = HomeSection.values,
    Set<HomeSection> hidden = const {},
  }) : order = List.unmodifiable(_complete(order)),
       hidden = Set.unmodifiable(hidden);

  /// Every section once, in the listener's order.
  final List<HomeSection> order;
  final Set<HomeSection> hidden;

  static final HomeLayout standard = HomeLayout();

  /// The sections drawn, in order.
  List<HomeSection> get visible => [
    for (final s in order)
      if (!hidden.contains(s)) s,
  ];

  bool get isStandard => this == standard;

  /// [section] moved to [to], counted in the list without it.
  HomeLayout moved(HomeSection section, int to) {
    final list = [...order]..remove(section);
    list.insert(to.clamp(0, list.length), section);
    return HomeLayout(order: list, hidden: hidden);
  }

  HomeLayout toggled(HomeSection section) => HomeLayout(
    order: order,
    hidden: hidden.contains(section)
        ? ({...hidden}..remove(section))
        : {...hidden, section},
  );

  Map<String, Object> toMap() => {
    'order': [for (final s in order) s.name],
    'hidden': [for (final s in hidden) s.name],
  };

  /// Unknown names are dropped. Sections the saved order does not know (added
  /// in a later version) go back to their usual place, shown.
  factory HomeLayout.fromMap(Map<String, dynamic> map) {
    List<HomeSection> names(Object? raw) => [
      if (raw is List)
        for (final n in raw)
          for (final s in HomeSection.values)
            if (s.name == n) s,
    ];
    return HomeLayout(
      order: names(map['order']),
      hidden: names(map['hidden']).toSet(),
    );
  }

  /// [order] with repeats dropped and every missing section put back after
  /// the section it normally follows.
  static List<HomeSection> _complete(List<HomeSection> order) {
    final list = <HomeSection>[];
    for (final s in order) {
      if (!list.contains(s)) list.add(s);
    }
    for (final s in HomeSection.values) {
      if (list.contains(s)) continue;
      var at = 0;
      for (var i = s.index - 1; i >= 0; i--) {
        final before = list.indexOf(HomeSection.values[i]);
        if (before != -1) {
          at = before + 1;
          break;
        }
      }
      list.insert(at, s);
    }
    return list;
  }

  @override
  bool operator ==(Object other) =>
      other is HomeLayout &&
      listEquals(other.order, order) &&
      setEquals(other.hidden, hidden);

  @override
  int get hashCode => Object.hash(Object.hashAll(order), hidden.length);
}

/// The Home layout for the whole app: read once from the phone, saved on each
/// change. Home listens to it.
class HomeLayoutStore extends ChangeNotifier {
  HomeLayoutStore._();

  static final HomeLayoutStore shared = HomeLayoutStore._();

  HomeLayout _layout = HomeLayout.standard;
  HomeLayout get layout => _layout;

  /// Reads the saved layout (again).
  Future<void> load() async {
    final saved = await StorageService().loadHomeLayout();
    if (saved == _layout) return;
    _layout = saved;
    notifyListeners();
  }

  Future<void> set(HomeLayout layout) async {
    if (layout == _layout) return;
    _layout = layout;
    notifyListeners();
    await StorageService().saveHomeLayout(layout);
  }
}
