import 'package:flutter/widgets.dart';

import '../services/profile_picture_store.dart';
import '../services/storage_service.dart';
import '../services/yt_account_info.dart';

/// What "Use my Google info" took.
enum GoogleProfileResult { nameAndPhoto, nameOnly }

/// Who the listener is on this device: a name they may choose, and the day the
/// profile began. Kept on the device only; nothing is sent anywhere.
class ProfileProvider extends ChangeNotifier {
  ProfileProvider({DateTime Function()? clock, ProfilePictureStore? pictures})
    : _clock = clock ?? DateTime.now,
      _pictures = pictures ?? ProfilePictureStore() {
    _load();
  }

  /// Longest name kept.
  static const maxNameLength = 24;

  final DateTime Function() _clock;
  final StorageService _storage = StorageService();
  final ProfilePictureStore _pictures;

  String _name = '';
  DateTime? _since;
  String? _picturePath;
  String? _bannerPath;
  bool _loaded = false;
  bool _disposed = false;

  /// The name chosen, or an empty string.
  String get name => _name;

  /// The name to show: the chosen one, else a plain word.
  String get displayName => _name.isEmpty ? 'You' : _name;

  /// The listener's own picture (a file kept on the phone), or null.
  String? get picturePath => _picturePath;

  /// The picture across the top of the profile page (a file kept on the
  /// phone), or null for the plain colour.
  String? get bannerPath => _bannerPath;

  /// The letter on the round picture.
  String get initial =>
      _name.isEmpty ? '' : _name.characters.first.toUpperCase();

  /// When the profile began (the first time it was opened). Null until loaded.
  DateTime? get since => _since;

  bool get loaded => _loaded;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _load() async {
    _name = await _storage.loadProfileName();
    final picture = await _storage.loadProfilePicture();
    // A picture whose file has gone is simply no picture.
    _picturePath = picture != null && await _pictures.exists(picture) ? picture : null;
    final banner = await _storage.loadProfileBanner();
    _bannerPath = banner != null && await _pictures.exists(banner) ? banner : null;
    final millis = await _storage.loadProfileSince();
    if (millis != null) {
      _since = DateTime.fromMillisecondsSinceEpoch(millis);
    } else {
      _since = _clock();
      await _storage.saveProfileSince(_since!.millisecondsSinceEpoch);
    }
    _loaded = true;
    notifyListeners();
  }

  /// Lets the listener choose a new picture from their photos, framing it first
  /// when [crop] is given. True when one was chosen; false when they backed out.
  /// Throws when the photos cannot be opened.
  Future<bool> changePicture({PhotoCrop? crop}) async {
    final path = await _pictures.choose(crop: crop);
    if (path == null) return false;
    final old = _picturePath;
    _picturePath = path;
    notifyListeners();
    await _storage.saveProfilePicture(path);
    await _pictures.delete(old);
    return true;
  }

  /// Goes back to the letter (or the person mark) and deletes the kept copy.
  Future<void> removePicture() async {
    final old = _picturePath;
    if (old == null) return;
    _picturePath = null;
    notifyListeners();
    await _storage.saveProfilePicture(null);
    await _pictures.delete(old);
  }

  /// Lets the listener choose the picture across the top of their page, framing
  /// it first when [crop] is given. True when one was chosen. Throws when the
  /// photos cannot be opened.
  Future<bool> changeBanner({PhotoCrop? crop}) async {
    final path = await _pictures.choose(banner: true, crop: crop);
    if (path == null) return false;
    final old = _bannerPath;
    _bannerPath = path;
    notifyListeners();
    await _storage.saveProfileBanner(path);
    await _pictures.delete(old);
    return true;
  }

  /// Goes back to the plain colour and deletes the kept copy.
  Future<void> removeBanner() async {
    final old = _bannerPath;
    if (old == null) return;
    _bannerPath = null;
    notifyListeners();
    await _storage.saveProfileBanner(null);
    await _pictures.delete(old);
  }

  /// Takes the name and picture of the signed-in Google account, on request
  /// only. The picture is fetched once with [download] and kept on the phone
  /// as the listener's own copy, so it stays after signing out. Returns what
  /// was taken: both, only the name (no picture, or it could not be fetched),
  /// or nothing.
  Future<GoogleProfileResult> useGoogleInfo(
    YtAccountInfo info, {
    required Future<List<int>?> Function(String url) download,
  }) async {
    await setName(info.name);
    final url = info.photoUrl;
    if (url == null) return GoogleProfileResult.nameOnly;
    try {
      final bytes = await download(url);
      if (bytes == null || bytes.isEmpty) return GoogleProfileResult.nameOnly;
      final path = await _pictures.saveBytes(bytes);
      final old = _picturePath;
      _picturePath = path;
      notifyListeners();
      await _storage.saveProfilePicture(path);
      await _pictures.delete(old);
      return GoogleProfileResult.nameAndPhoto;
    } catch (_) {
      return GoogleProfileResult.nameOnly;
    }
  }

  /// Sets the name; spaces at the ends go and a long name is cut. An empty name
  /// clears it.
  Future<void> setName(String name) async {
    final clean = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    _name = clean.characters.take(maxNameLength).toString();
    notifyListeners();
    await _storage.saveProfileName(_name);
  }
}
