import 'package:audio_service/audio_service.dart' show MediaItem;
import '../services/offline_media.dart';
import '../services/yt_image.dart';
import '../utils/constants.dart';

class SongModel {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String thumbnailUrl;
  final Duration duration;
  final String? streamUrl;
  final String? localPath;
  final bool isDownloaded;
  final bool isFavorite;
  final DateTime? dateAdded;

  SongModel({
    required this.id,
    required this.title,
    required this.artist,
    this.album = 'Single',
    required this.thumbnailUrl,
    required this.duration,
    this.streamUrl,
    this.localPath,
    this.isDownloaded = false,
    this.isFavorite = false,
    DateTime? dateAdded,
  }) : dateAdded = dateAdded ?? DateTime.now();

  SongModel copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    String? thumbnailUrl,
    Duration? duration,
    String? streamUrl,
    String? localPath,
    bool? isDownloaded,
    bool? isFavorite,
    DateTime? dateAdded,
  }) {
    return SongModel(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      duration: duration ?? this.duration,
      streamUrl: streamUrl ?? this.streamUrl,
      localPath: localPath ?? this.localPath,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      isFavorite: isFavorite ?? this.isFavorite,
      dateAdded: dateAdded ?? this.dateAdded,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'artist': artist,
      'album': album,
      'thumbnailUrl': thumbnailUrl,
      'durationMs': duration.inMilliseconds,
      'streamUrl': streamUrl,
      'localPath': localPath,
      'isDownloaded': isDownloaded ? 1 : 0,
      'isFavorite': isFavorite ? 1 : 0,
      'dateAdded': dateAdded?.toIso8601String(),
    };
  }

  factory SongModel.fromMap(Map<String, dynamic> map) {
    return SongModel(
      id: map['id'] ?? '',
      title: map['title'] ?? 'Unknown Title',
      artist: map['artist'] ?? 'Unknown Artist',
      album: map['album'] ?? 'Single',
      thumbnailUrl: (map['thumbnailUrl'] as String?)?.trim().isNotEmpty == true
          ? map['thumbnailUrl'] as String
          : ((map['id'] as String?)?.isNotEmpty == true
                ? 'https://i.ytimg.com/vi/${map['id']}/hqdefault.jpg'
                : AppConstants.defaultArtUrl),
      duration: Duration(milliseconds: map['durationMs'] ?? 0),
      streamUrl: map['streamUrl'],
      localPath: map['localPath'],
      isDownloaded: (map['isDownloaded'] ?? 0) == 1,
      isFavorite: (map['isFavorite'] ?? 0) == 1,
      dateAdded: map['dateAdded'] != null
          ? DateTime.tryParse(map['dateAdded'])
          : null,
    );
  }

  MediaItem toMediaItem() {
    return MediaItem(
      id: id,
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      // The phone's controls draw the cover large; the list size would be soft.
      // A downloaded song's saved cover is used, so it shows with no network.
      artUri: thumbnailUrl.isEmpty
          ? null
          : OfflineMedia.shared.coverFor(thumbnailUrl) != null
          ? Uri.file(OfflineMedia.shared.coverFor(thumbnailUrl)!)
          : Uri.tryParse(YtImage.atWidth(thumbnailUrl, 544)),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SongModel && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
