# Releasing KURO

## One-time: make the release key

The release APK must be signed with a key only you hold. If it is signed with
the debug key, anyone can build an update that installs over yours, and a build
signed with a different key later cannot update the app at all.

1. Make the key. Keep it **outside the project folder**:

   ```
   keytool -genkey -v -keystore C:\Users\YOU\kuro-keys\kuro-release.jks ^
     -keyalg RSA -keysize 2048 -validity 10000 -alias kuro
   ```

   `keytool` comes with the JDK that Android Studio installs (`jbr\bin`).
   Choose strong passwords and write them down.

2. **Back the key up** (a password manager, or two separate drives). If it is
   lost, nobody can ever update the installed app; users would have to
   uninstall first and lose their data.

3. Copy `android/key.properties.example` to `android/key.properties` and fill
   it in. Use the full path to the `.jks` as `storeFile`. This file and `*.jks`
   are ignored by git; never commit or share them.

4. *(Optional cloud fallback)* Copy `release_defines.example.json` to
   `release_defines.json` (ignored by git) and fill in `KURO_RENDER_URL` and
   `KURO_RENDER_KEY` if your release APK uses a private fallback server. If
   omitted, KURO builds cleanly and simply skips the optional cloud tier.

If `android/key.properties` is missing the build still works, but it is signed
with the debug key and is for testing only. `flutter build` does not show
Gradle's warning about this, so always check the signature (step 4 below).

> Phones that have a debug-signed KURO must uninstall it once before the
> release-signed one installs (the signatures differ). After that, updates
> install over the top.

## Every release

1. Raise the version in `pubspec.yaml` (`version: 1.0.1+2`; the number after
   `+` must go up every release) and `kuroVersion` in
   `lib/ui/screens/settings_screen.dart`. A test keeps the two equal.
2. Run the checks:

   ```
   flutter analyze
   flutter test
   dart run tool/check_android_resources.dart
   ```

   The last one fails when an icon is named only in a string and is missing
   from `android/app/src/main/res/raw/keep.xml`. The release shrinker would
   remove it and the feature (a notification icon, a media control) would
   silently break. `flutter test` runs the same check.
3. Build: `flutter build apk --release --dart-define-from-file=release_defines.json`
   (or omit `--dart-define-from-file=...` if building without a cloud fallback;
   use `flutter build appbundle` for the Play Store). Do not wrap it in a
   `timeout`; it takes several minutes.
4. Check the signature is yours, not the debug key:

   ```
   apksigner verify --print-certs build\app\outputs\flutter-apk\app-release.apk
   ```

   (`apksigner` is in the Android SDK `build-tools` folder.) The certificate
   should show your name from step 1 of the key, not `Android Debug`.
5. Try the release APK on a real phone, not only a debug run:
   - a song plays, pauses, skips, and the media notification shows its icons
   - download a song; the download notification shows its icon; Retry works
   - airplane mode: a downloaded song plays with its cover and lyrics
   - Settings > Debug > Share report produces a file
6. Keep the APK, the version number and the commit it was built from together.

## When something fails on a phone

Settings > Storage > Debug > **Share report** (the share icon) sends a text
file with the app version, the phone, whether YouTube is letting requests
through, the last connection check, recent requests and the log. Cookies,
tokens and signatures are hidden before it is made.
