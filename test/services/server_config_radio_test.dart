import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/services/server_config.dart';

void main() {
  group('ServerConfig.radioUri', () {
    test('points at /api/radio with the ids joined and the limit', () {
      final uri = const ServerConfig().radioUri(['aaaaaaaaaaa', 'bbbbbbbbbbb']);
      expect(uri.host, 'swarved.duckdns.org');
      expect(uri.path, '/api/radio');
      expect(uri.queryParameters['ids'], 'aaaaaaaaaaa,bbbbbbbbbbb');
      expect(uri.queryParameters['limit'], '40');
    });

    test('the limit can be changed', () {
      final uri = const ServerConfig().radioUri(['aaaaaaaaaaa'], limit: 12);
      expect(uri.queryParameters['limit'], '12');
    });
  });
}
