import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:frontend/services/auth_storage.dart';
import 'package:frontend/services/project_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final cache = ProjectCache.instance;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    cache.clear();
  });

  tearDown(() {
    cache.clear();
  });

  group('AuthStorage Security Tests', () {
    test('Access and refresh tokens are saved correctly', () async {
      await AuthStorage.saveTokens(
        accessToken: 'access-A',
        refreshToken: 'refresh-A',
      );

      expect(await AuthStorage.getToken(), 'access-A');

      expect(await AuthStorage.getRefreshToken(), 'refresh-A');
    });

    test('Logout removes both tokens', () async {
      await AuthStorage.saveTokens(
        accessToken: 'access-A',
        refreshToken: 'refresh-A',
      );

      await AuthStorage.clearTokens();

      expect(await AuthStorage.getToken(), isNull);
      expect(await AuthStorage.getRefreshToken(), isNull);
    });

    test('Logout removes cached user data', () async {
      cache.setSession('session:A');

      cache.set(ProjectCache.projectsKey, ['Private Project']);

      cache.set(ProjectCache.filesKey(1), ['private.pdf']);

      await AuthStorage.clearTokens();

      expect(cache.get<List>(ProjectCache.projectsKey), isNull);

      expect(cache.get<List>(ProjectCache.filesKey(1)), isNull);

      expect(cache.belongsToSession('session:A'), isFalse);
    });

    test('Logout prevents cache writes without session', () async {
      cache.setSession('session:A');

      await AuthStorage.clearTokens();

      cache.set(ProjectCache.projectsKey, ['Old Project']);

      expect(cache.get<List>(ProjectCache.projectsKey), isNull);
    });

    test('New account replaces previous tokens', () async {
      await AuthStorage.saveTokens(
        accessToken: 'access-A',
        refreshToken: 'refresh-A',
      );

      await AuthStorage.clearTokens();

      await AuthStorage.saveTokens(
        accessToken: 'access-B',
        refreshToken: 'refresh-B',
      );

      expect(await AuthStorage.getToken(), 'access-B');
      expect(await AuthStorage.getRefreshToken(), 'refresh-B');
    });

    test('Repeated logout remains safe', () async {
      await AuthStorage.clearTokens();
      await AuthStorage.clearTokens();

      expect(await AuthStorage.getToken(), isNull);
      expect(await AuthStorage.getRefreshToken(), isNull);
    });

    test('Legacy clearToken removes both tokens', () async {
      await AuthStorage.saveTokens(
        accessToken: 'access-A',
        refreshToken: 'refresh-A',
      );

      await AuthStorage.clearToken();

      expect(await AuthStorage.getToken(), isNull);
      expect(await AuthStorage.getRefreshToken(), isNull);
    });
  });
}
