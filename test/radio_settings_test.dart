// Saved radio settings: defaults and limits.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/services/storage_service.dart';

void main() {
  late StorageService storage;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    storage = StorageService()..resetForTesting();
  });

  test('official artists only is on by default', () async {
    expect(await storage.getRadioOfficialOnly(), isTrue);
  });

  test('the official-only choice is saved', () async {
    await storage.setRadioOfficialOnly(false);
    expect(await storage.getRadioOfficialOnly(), isFalse);
  });

  test('the queue size defaults to 40 and keeps a saved choice', () async {
    expect(await storage.getRadioTargetSize(), 40);
    await storage.setRadioTargetSize(60);
    expect(await storage.getRadioTargetSize(), 60);
  });

  test('the queue size never drops below 40', () async {
    await storage.setRadioTargetSize(10);
    expect(await storage.getRadioTargetSize(), 40);

    SharedPreferences.setMockInitialValues({'kuro_radio_target_size': 5});
    storage.resetForTesting();
    expect(await storage.getRadioTargetSize(), 40);
  });
}
