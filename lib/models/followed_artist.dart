/// An artist the listener follows. Kept on the device only; nothing is sent
/// to the service.
class FollowedArtist {
  const FollowedArtist({required this.browseId, required this.name, this.imageUrl, this.audience});

  final String browseId;
  final String name;
  final String? imageUrl;

  /// How many people listen, as worded for display ("68.1M monthly listeners").
  final String? audience;

  bool get hasImage => imageUrl != null && imageUrl!.isNotEmpty;

  /// Whether the portrait or the audience is still unknown, so it is worth asking
  /// the service for them.
  bool get needsDetails => !hasImage || audience == null || audience!.isEmpty;

  FollowedArtist copyWith({String? imageUrl, String? audience}) => FollowedArtist(
    browseId: browseId,
    name: name,
    imageUrl: imageUrl ?? this.imageUrl,
    audience: audience ?? this.audience,
  );

  Map<String, Object?> toMap() => {'browseId': browseId, 'name': name, 'imageUrl': imageUrl, 'audience': audience};

  /// Null for anything unreadable.
  static FollowedArtist? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['browseId'], name = raw['name'], image = raw['imageUrl'], audience = raw['audience'];
    if (id is! String || id.isEmpty || name is! String || name.isEmpty) return null;
    return FollowedArtist(
      browseId: id,
      name: name,
      imageUrl: image is String ? image : null,
      audience: audience is String ? audience : null,
    );
  }
}
