import 'dart:convert';

/// An artist suggested to the listener, and why.
class ArtistSuggestion {
  const ArtistSuggestion({
    required this.name,
    required this.browseId,
    required this.becauseOf,
    this.thumbnailUrl,
    this.audience,
    this.supporters = 1,
    this.score = 0,
    this.related = false,
    this.topic,
  });

  final String name;
  final String browseId;

  /// The listener's artist this suggestion came mostly from ("Because you
  /// listen to X").
  final String becauseOf;

  /// The line shown under the name: the reason when there is one, otherwise the
  /// audience (priority artists are not suggested because of anyone).
  String get reason {
    if (related) return 'Similar to $becauseOf';
    if (topic != null) return audience ?? 'Popular in $topic';
    return becauseOf.isEmpty ? (audience ?? '') : 'Because you listen to $becauseOf';
  }

  final String? thumbnailUrl;

  /// "68.1M monthly audience", as the service words it.
  final String? audience;

  /// How many of the listener's artists list this one as similar.
  final int supporters;
  final double score;

  /// Found by looking at who is similar to another suggestion ("Find more
  /// artists"), not to an artist the listener plays; [becauseOf] is then that
  /// suggestion.
  final bool related;

  /// The genre this artist was found in, for one suggested from a genre the
  /// listener picked. Null otherwise.
  final String? topic;

  /// This suggestion marked as found from another suggestion.
  ArtistSuggestion asRelated() => ArtistSuggestion(
        name: name,
        browseId: browseId,
        becauseOf: becauseOf,
        thumbnailUrl: thumbnailUrl,
        audience: audience,
        supporters: supporters,
        score: score,
        related: true,
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'browseId': browseId,
        'becauseOf': becauseOf,
        'thumbnailUrl': thumbnailUrl,
        'audience': audience,
        'supporters': supporters,
        'score': score,
        if (related) 'related': true,
        if (topic != null) 'topic': topic,
      };

  static ArtistSuggestion? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'], id = raw['browseId'], because = raw['becauseOf'];
    if (name is! String || id is! String || because is! String) return null;
    final thumb = raw['thumbnailUrl'], audience = raw['audience'];
    final supporters = raw['supporters'], score = raw['score'];
    final related = raw['related'], topic = raw['topic'];
    return ArtistSuggestion(
      name: name,
      browseId: id,
      becauseOf: because,
      thumbnailUrl: thumb is String ? thumb : null,
      audience: audience is String ? audience : null,
      supporters: supporters is int ? supporters : 1,
      score: score is num ? score.toDouble() : 0,
      related: related == true,
      topic: topic is String && topic.isNotEmpty ? topic : null,
    );
  }
}

/// A saved list of suggestions and what it was made from.
class ArtistSuggestionCache {
  const ArtistSuggestionCache({required this.signature, required this.savedAt, required this.items});

  /// The listener's seed artists the list was made for. A different signature
  /// means the taste changed and the list is stale.
  final String signature;
  final DateTime savedAt;
  final List<ArtistSuggestion> items;

  String toJson() => jsonEncode({
        'signature': signature,
        'savedAt': savedAt.millisecondsSinceEpoch,
        'items': [for (final i in items) i.toMap()],
      });

  /// Null for anything unreadable; unreadable single items are skipped.
  static ArtistSuggestionCache? fromJson(String? json) {
    if (json == null || json.isEmpty) return null;
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map) return null;
      final signature = decoded['signature'], savedAt = decoded['savedAt'], items = decoded['items'];
      if (signature is! String || savedAt is! int || items is! List) return null;
      return ArtistSuggestionCache(
        signature: signature,
        savedAt: DateTime.fromMillisecondsSinceEpoch(savedAt),
        items: [
          for (final raw in items) ?ArtistSuggestion.fromMap(raw),
        ],
      );
    } catch (_) {
      return null;
    }
  }
}
