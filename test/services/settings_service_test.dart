import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/services/settings_service.dart';

class _Store implements SettingsStore {
  _Store([this.saved]);

  List<String>? saved;
  int writes = 0;
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<List<String>?> readLanguages() async {
    if (failRead) throw StateError('locked');
    return saved;
  }

  @override
  Future<void> writeLanguages(List<String> codes) async {
    if (failWrite) throw StateError('full');
    writes++;
    saved = codes;
  }
}

void main() {
  group('SettingsService languages', () {
    test('Hindi and English are on before she has ever chosen', () async {
      final service = SettingsService(store: _Store());
      expect(service.languages, ['hi', 'en']);
      await service.load();
      expect(service.languages, ['hi', 'en']);
      expect(service.isOn('hi'), isTrue);
      expect(service.isOn('es'), isFalse);
    });

    test('adding a language is saved and tells listeners', () async {
      final store = _Store();
      final service = SettingsService(store: store);
      var told = 0;
      service.addListener(() => told++);
      expect(await service.setLanguage('es', true), isTrue);
      expect(service.languages, ['hi', 'en', 'es']);
      expect(store.saved, ['hi', 'en', 'es']);
      expect(told, 1);
    });

    test('the languages are always listed in the catalogue order', () async {
      final service = SettingsService(store: _Store());
      await service.setLanguage('ko', true);
      await service.setLanguage('pa', true);
      expect(service.languages, ['hi', 'en', 'pa', 'ko']);
    });

    test('a language can be turned off', () async {
      final store = _Store();
      final service = SettingsService(store: store);
      expect(await service.setLanguage('en', false), isTrue);
      expect(service.languages, ['hi']);
      expect(store.saved, ['hi']);
    });

    test('the last language that is on can not be turned off', () async {
      final store = _Store(['hi']);
      final service = SettingsService(store: store);
      await service.load();
      expect(await service.setLanguage('hi', false), isFalse);
      expect(service.languages, ['hi']);
      expect(store.writes, 0);
    });

    test('choosing what it already is does nothing', () async {
      final store = _Store();
      final service = SettingsService(store: store);
      var told = 0;
      service.addListener(() => told++);
      expect(await service.setLanguage('hi', true), isFalse);
      expect(await service.setLanguage('es', false), isFalse);
      expect(told, 0);
      expect(store.writes, 0);
    });

    test('a language that does not exist is refused', () async {
      final store = _Store();
      final service = SettingsService(store: store);
      expect(await service.setLanguage('xx', true), isFalse);
      expect(service.languages, ['hi', 'en']);
      expect(store.writes, 0);
    });

    test('load brings back what she chose', () async {
      final service = SettingsService(store: _Store(['en', 'es', 'ko']));
      await service.load();
      expect(service.languages, ['en', 'es', 'ko']);
    });

    test('load ignores languages that no longer exist', () async {
      final service = SettingsService(store: _Store(['xx', 'es']));
      await service.load();
      expect(service.languages, ['es']);
    });

    test('a saved list with nothing usable falls back to the usual two', () async {
      final service = SettingsService(store: _Store(['xx', 'yy']));
      await service.load();
      expect(service.languages, ['hi', 'en']);
      final empty = SettingsService(store: _Store(const []));
      await empty.load();
      expect(empty.languages, ['hi', 'en']);
    });

    test('a store that can not be read leaves the usual two', () async {
      final service = SettingsService(store: _Store()..failRead = true);
      await service.load();
      expect(service.languages, ['hi', 'en']);
    });

    test('a store that can not be written still changes the chips', () async {
      final service = SettingsService(store: _Store()..failWrite = true);
      expect(await service.setLanguage('es', true), isTrue);
      expect(service.isOn('es'), isTrue);
    });
  });
}
