import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Lets the listener frame the picture at [path] and returns the cropped
/// picture, or null when they backed out.
typedef PhotoCrop = Future<Uint8List?> Function(String path);

/// The listener's own pictures (their round photo and the banner across the
/// top of their page): chosen from the phone's photos and kept as a small copy
/// inside the app, so they survive the original being moved or deleted. They
/// never leave the phone.
class ProfilePictureStore {
  ProfilePictureStore({
    Future<String?> Function(double maxSide)? pick,
    Future<Directory> Function()? directory,
    DateTime Function()? clock,
  }) : _pick = pick ?? _pickFromGallery,
       _directory = directory ?? getApplicationDocumentsDirectory,
       _clock = clock ?? DateTime.now;

  final Future<String?> Function(double maxSide) _pick;
  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;

  /// Longest side kept, in pixels: plenty for a round picture, small to store.
  static const maxSide = 768.0;

  /// The same for the banner, which is shown much larger.
  static const maxBannerSide = 1440.0;

  static Future<String?> _pickFromGallery(double maxSide) async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: maxSide,
      maxHeight: maxSide,
      imageQuality: 88,
    );
    return file?.path;
  }

  /// Lets the listener pick a photo and keeps a copy; [banner] keeps it larger.
  /// With [crop] they frame it first and the framed part is what is kept;
  /// backing out of that is backing out of the choice. Returns the path of the
  /// copy, or null when they backed out. Throws when the photos cannot be
  /// opened.
  Future<String?> choose({bool banner = false, PhotoCrop? crop}) async {
    final picked = await _pick(banner ? maxBannerSide : maxSide);
    if (picked == null || picked.isEmpty) return null;
    Uint8List? framed;
    if (crop != null) {
      framed = await crop(picked);
      if (framed == null || framed.isEmpty) return null;
    }
    final dir = await _directory();
    await dir.create(recursive: true);
    // A new name each time, so the screen never shows the old picture from cache.
    final target =
        '${dir.path}${Platform.pathSeparator}profile_${banner ? 'banner' : 'picture'}_${_clock().millisecondsSinceEpoch}.jpg';
    if (framed != null) {
      await File(target).writeAsBytes(framed);
    } else {
      await File(picked).copy(target);
    }
    return target;
  }

  /// Keeps [bytes] (a picture fetched on request) as the round photo and
  /// returns the path of the copy.
  Future<String> saveBytes(List<int> bytes) async {
    final dir = await _directory();
    await dir.create(recursive: true);
    final target =
        '${dir.path}${Platform.pathSeparator}profile_picture_${_clock().millisecondsSinceEpoch}.jpg';
    await File(target).writeAsBytes(bytes);
    return target;
  }

  Future<bool> exists(String path) => File(path).exists();

  /// Removes a kept copy; a missing file is fine.
  Future<void> delete(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Nothing to do: the next change overwrites the saved path anyway.
    }
  }
}
