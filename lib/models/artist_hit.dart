/// An artist as a search lists them: their page id, a portrait and how many
/// people listen. Search by name returns these directly, so no song has to be
/// found first to reach the artist's page.
class ArtistHit {
  const ArtistHit({required this.name, required this.browseId, this.photoUrl, this.audience});

  final String name;

  /// Browse id of the artist's page (`UC…`).
  final String browseId;

  /// A square portrait, when the result has one.
  final String? photoUrl;

  /// As the service words it ("5.28M monthly audience"), when given.
  final String? audience;
}
