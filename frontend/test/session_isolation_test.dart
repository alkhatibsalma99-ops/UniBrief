import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/auth_storage.dart';
import 'package:frontend/services/project_cache.dart';
import 'package:frontend/services/error_handler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final cache = ProjectCache.instance;

  Future<void> loginAs(String user) async {
    await ApiService.saveLoginTokens({
      'access_token': 'access-$user',
      'refresh_token': 'refresh-$user',
    });
  }

  http.Response jsonResponse(Object data) {
    return http.Response(
      jsonEncode(data),
      200,
      headers: {'content-type': 'application/json'},
    );
  }

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});

    ApiService.setHttpClientForTesting(
      MockClient((request) async {
        return jsonResponse({});
      }),
    );

    await ApiService.logout();
    cache.clear();
  });

  tearDown(() async {
    ApiService.setHttpClientForTesting(
      MockClient((request) async {
        return jsonResponse({});
      }),
    );

    await ApiService.logout();
    cache.clear();

    ApiService.resetHttpClientForTesting();
  });

  group('API Session Isolation Tests', () {
    // TEST 1
    test('Old account token is rejected', () async {
      await loginAs('A');
      await ApiService.logout();
      await loginAs('B');

      await expectLater(
        ApiService.getProjects('access-A'),
        throwsA(isA<SessionExpiredException>()),
      );
    });

    // TEST 2
    test('Late response after logout is rejected', () async {
      final started = Completer<void>();
      final response = Completer<http.Response>();

      await loginAs('A');

      ApiService.setHttpClientForTesting(
        MockClient((request) async {
          if (request.url.path.endsWith('/logout')) {
            return jsonResponse({});
          }

          started.complete();
          return response.future;
        }),
      );

      final pending = ApiService.getProjects('access-A', forceRefresh: true);

      final assertion = expectLater(
        pending,
        throwsA(isA<SessionExpiredException>()),
      );

      await started.future;
      await ApiService.logout();

      response.complete(
        jsonResponse([
          {'id': 1, 'title': 'Private Project A'},
        ]),
      );

      await assertion;

      expect(cache.get<List>(ProjectCache.projectsKey), isNull);
    });

    // TEST 3
    test('Late response cannot enter new account cache', () async {
      final started = Completer<void>();
      final response = Completer<http.Response>();

      await loginAs('A');

      ApiService.setHttpClientForTesting(
        MockClient((request) async {
          if (request.url.path.endsWith('/logout')) {
            return jsonResponse({});
          }

          if (request.headers['authorization'] == 'Bearer access-A') {
            started.complete();
            return response.future;
          }

          return jsonResponse([
            {'id': 2, 'title': 'Project B'},
          ]);
        }),
      );

      final pending = ApiService.getProjects('access-A', forceRefresh: true);

      final assertion = expectLater(
        pending,
        throwsA(isA<SessionExpiredException>()),
      );

      await started.future;

      await ApiService.logout();
      await loginAs('B');

      final projectsB = await ApiService.getProjects('access-B');

      response.complete(
        jsonResponse([
          {'id': 1, 'title': 'Private Project A'},
        ]),
      );

      await assertion;

      expect(cache.get<List>(ProjectCache.projectsKey), projectsB);

      expect(projectsB.first['title'], 'Project B');
    });

    // TEST 4
    test('Repeated request uses cached data', () async {
      var requestCount = 0;

      await loginAs('A');

      ApiService.setHttpClientForTesting(
        MockClient((request) async {
          requestCount++;

          return jsonResponse([
            {'id': 1, 'title': 'Project A'},
          ]);
        }),
      );

      final first = await ApiService.getProjects('access-A');

      final second = await ApiService.getProjects('access-A');

      expect(first, second);
      expect(requestCount, 1);
    });

    // TEST 5
    test('Force refresh bypasses cached data', () async {
      var requestCount = 0;

      await loginAs('A');

      ApiService.setHttpClientForTesting(
        MockClient((request) async {
          requestCount++;

          return jsonResponse([
            {'id': 1, 'title': 'Version $requestCount'},
          ]);
        }),
      );

      await ApiService.getProjects('access-A');

      final refreshed = await ApiService.getProjects(
        'access-A',
        forceRefresh: true,
      );

      expect(requestCount, 2);
      expect(refreshed.first['title'], 'Version 2');
    });

    // TEST 6
    test('Invalidated request cannot refill cache', () async {
      final started = Completer<void>();
      final response = Completer<http.Response>();

      await loginAs('A');

      ApiService.setHttpClientForTesting(
        MockClient((request) async {
          started.complete();
          return response.future;
        }),
      );

      final pending = ApiService.getProjects('access-A', forceRefresh: true);

      await started.future;

      cache.invalidate(ProjectCache.projectsKey);

      response.complete(
        jsonResponse([
          {'id': 1, 'title': 'Old Project'},
        ]),
      );

      await pending;

      expect(cache.get<List>(ProjectCache.projectsKey), isNull);
    });

    // TEST 7
    test('Logout removes tokens and cached projects', () async {
      await loginAs('A');

      ApiService.setHttpClientForTesting(
        MockClient((request) async {
          if (request.url.path.endsWith('/logout')) {
            return jsonResponse({});
          }

          return jsonResponse([
            {'id': 1, 'title': 'Private Project'},
          ]);
        }),
      );

      await ApiService.getProjects('access-A');

      await ApiService.logout();

      expect(await AuthStorage.getToken(), isNull);
      expect(await AuthStorage.getRefreshToken(), isNull);

      expect(cache.get<List>(ProjectCache.projectsKey), isNull);
    });
  });
}
