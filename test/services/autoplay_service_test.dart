import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/services/autoplay_service.dart';

class _Store implements AutoplayStore {
  _Store([this.saved]);

  bool? saved;
  int writes = 0;
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<bool?> read() async {
    if (failRead) throw StateError('locked');
    return saved;
  }

  @override
  Future<void> write(bool enabled) async {
    if (failWrite) throw StateError('full');
    writes++;
    saved = enabled;
  }
}

void main() {
  group('AutoplayService', () {
    test('is on before she has ever chosen', () async {
      final service = AutoplayService(store: _Store());
      expect(service.enabled, isTrue);
      await service.load();
      expect(service.enabled, isTrue);
    });

    test('load brings back a saved "off"', () async {
      final service = AutoplayService(store: _Store(false));
      await service.load();
      expect(service.enabled, isFalse);
    });

    test('turning it off is saved and tells listeners', () async {
      final store = _Store();
      final service = AutoplayService(store: store);
      var told = 0;
      service.addListener(() => told++);
      await service.setEnabled(false);
      expect(service.enabled, isFalse);
      expect(store.saved, isFalse);
      expect(told, 1);
    });

    test('choosing what it already is does nothing', () async {
      final store = _Store();
      final service = AutoplayService(store: store);
      var told = 0;
      service.addListener(() => told++);
      await service.setEnabled(true);
      expect(told, 0);
      expect(store.writes, 0);
    });

    test('a store that can not be read leaves it on', () async {
      final service = AutoplayService(store: _Store()..failRead = true);
      await service.load();
      expect(service.enabled, isTrue);
    });

    test('a store that can not be written still changes the switch', () async {
      final service = AutoplayService(store: _Store()..failWrite = true);
      await service.setEnabled(false);
      expect(service.enabled, isFalse);
    });
  });
}
