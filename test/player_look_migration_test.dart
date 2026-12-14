// The Cover banner is the default look. A Mesh saved before it existed is moved
// to Cover once; a look chosen afterwards is kept.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<String> _look(Map<String, Object> saved) async {
  SharedPreferences.setMockInitialValues(saved);
  final storage = StorageService();
  storage.resetForTesting();
  return storage.getPlayerLook();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('nothing saved gives Cover', () async {
    expect(await _look({}), 'cover');
  });

  test('a Mesh saved before the banner existed becomes Cover', () async {
    expect(await _look({'kuro_player_look': 'mesh'}), 'cover');
  });

  test('it is moved only once: Mesh picked afterwards stays', () async {
    SharedPreferences.setMockInitialValues({'kuro_player_look': 'mesh'});
    final storage = StorageService();
    storage.resetForTesting();
    expect(await storage.getPlayerLook(), 'cover');
    await storage.setPlayerLook('mesh');
    expect(await storage.getPlayerLook(), 'mesh');
  });

  test('other saved looks are left alone', () async {
    expect(await _look({'kuro_player_look': 'simple'}), 'simple');
    expect(await _look({'kuro_player_look': 'gradient'}), 'gradient');
  });
}
