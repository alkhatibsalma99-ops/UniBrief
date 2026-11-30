import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/services/project_cache.dart';

void main() {
  final cache = ProjectCache.instance;

  setUp(() {
    cache.clear();
  });

  tearDown(() {
    cache.clear();
  });

  group('ProjectCache Security Tests', () {
    test('Cannot save data without an active session', () {
      cache.set('projects', ['Project A']);

      expect(cache.get<List>('projects'), isNull);
    });

    test('Can save and read data within the same session', () {
      cache.setSession('session:A');

      cache.set('projects', ['Project A']);

      expect(cache.get<List>('projects'), ['Project A']);
    });

    test('Switching sessions removes previous user data', () {
      cache.setSession('session:A');
      cache.set('projects', ['Project A']);

      cache.setSession('session:B');

      expect(cache.get<List>('projects'), isNull);
      expect(cache.belongsToSession('session:A'), isFalse);
      expect(cache.belongsToSession('session:B'), isTrue);
    });

    test('Same session preserves cached data', () {
      cache.setSession('session:A');
      cache.set('projects', ['Project A']);

      cache.setSession('session:A');

      expect(cache.get<List>('projects'), ['Project A']);
    });

    test('Logout clears all cached data', () {
      cache.setSession('session:A');
      cache.set('projects', ['Project A']);
      cache.set(ProjectCache.filesKey(1), ['file.pdf']);

      cache.clear();

      expect(cache.get<List>('projects'), isNull);
      expect(cache.get<List>(ProjectCache.filesKey(1)), isNull);
      expect(cache.belongsToSession('session:A'), isFalse);
    });

    test('Invalidating projects removes cached project list', () {
      cache.setSession('session:A');
      cache.set(ProjectCache.projectsKey, ['Project A']);

      cache.invalidate(ProjectCache.projectsKey);

      expect(cache.get<List>(ProjectCache.projectsKey), isNull);
    });

    test('Invalidating a project removes all related data', () {
      cache.setSession('session:A');

      cache.set(ProjectCache.filesKey(1), ['file.pdf']);
      cache.set(ProjectCache.requirementsKey(1), ['Requirement']);
      cache.set(ProjectCache.checklistKey(1), ['Task']);
      cache.set(ProjectCache.submissionResultsKey(1), ['Result']);
      cache.set(ProjectCache.reportKey(1, 10), {'status': 'done'});

      cache.invalidateProject(1);

      expect(cache.get<List>(ProjectCache.filesKey(1)), isNull);
      expect(cache.get<List>(ProjectCache.requirementsKey(1)), isNull);
      expect(cache.get<List>(ProjectCache.checklistKey(1)), isNull);
      expect(cache.get<List>(ProjectCache.submissionResultsKey(1)), isNull);
      expect(cache.get<Map>(ProjectCache.reportKey(1, 10)), isNull);
    });

    test('Invalidating one project preserves other projects', () {
      cache.setSession('session:A');

      cache.set(ProjectCache.filesKey(1), ['file1.pdf']);
      cache.set(ProjectCache.filesKey(2), ['file2.pdf']);

      cache.invalidateProject(1);

      expect(cache.get<List>(ProjectCache.filesKey(1)), isNull);

      expect(cache.get<List>(ProjectCache.filesKey(2)), ['file2.pdf']);
    });

    test('Cache revision changes after invalidation', () {
      cache.setSession('session:A');

      final previousRevision = cache.revision;

      cache.invalidate('projects');

      expect(cache.revision, greaterThan(previousRevision));
    });

    test('Cache revision changes after switching sessions', () {
      cache.setSession('session:A');

      final previousRevision = cache.revision;

      cache.setSession('session:B');

      expect(cache.revision, greaterThan(previousRevision));
    });

    test('Reading with an incorrect type returns null', () {
      cache.setSession('session:A');
      cache.set('projects', ['Project A']);

      expect(cache.get<int>('projects'), isNull);
    });
    test('clearEntries preserves active session', () {
      cache.setSession('session:A');
      cache.set('projects', ['Project A']);

      final previousRevision = cache.revision;

      cache.clearEntries();

      expect(cache.get<List>('projects'), isNull);
      expect(cache.belongsToSession('session:A'), isTrue);
      expect(cache.revision, greaterThan(previousRevision));

      cache.set('projects', ['New Project']);

      expect(cache.get<List>('projects'), ['New Project']);
    });
    test('Switching accounts removes all sensitive data', () {
      cache.setSession('session:A');

      cache.set(ProjectCache.projectsKey, ['Project A']);
      cache.set(ProjectCache.filesKey(1), ['private.pdf']);
      cache.set(ProjectCache.requirementsKey(1), ['Requirement']);
      cache.set(ProjectCache.checklistKey(1), ['Task']);
      cache.set(ProjectCache.submissionResultsKey(1), ['Result']);
      cache.set(ProjectCache.reportKey(1, 10), {'score': 90});

      cache.setSession('session:B');

      expect(cache.get<List>(ProjectCache.projectsKey), isNull);
      expect(cache.get<List>(ProjectCache.filesKey(1)), isNull);
      expect(cache.get<List>(ProjectCache.requirementsKey(1)), isNull);
      expect(cache.get<List>(ProjectCache.checklistKey(1)), isNull);
      expect(cache.get<List>(ProjectCache.submissionResultsKey(1)), isNull);
      expect(cache.get<Map>(ProjectCache.reportKey(1, 10)), isNull);
    });
    test('Reports are isolated by project and file', () {
      cache.setSession('session:A');

      cache.set(ProjectCache.reportKey(1, 10), {'score': 90});

      cache.set(ProjectCache.reportKey(1, 20), {'score': 60});

      cache.set(ProjectCache.reportKey(2, 10), {'score': 30});

      expect(cache.get<Map>(ProjectCache.reportKey(1, 10)), {'score': 90});

      expect(cache.get<Map>(ProjectCache.reportKey(1, 20)), {'score': 60});

      expect(cache.get<Map>(ProjectCache.reportKey(2, 10)), {'score': 30});
    });
    test('Logout invalidates previous cache revision', () {
      cache.setSession('session:A');

      final previousRevision = cache.revision;

      cache.clear();

      expect(cache.revision, greaterThan(previousRevision));

      expect(cache.belongsToSession('session:A'), isFalse);
    });
    test('Project invalidation respects exact project prefix', () {
      cache.setSession('session:A');

      cache.set(ProjectCache.filesKey(1), ['file1.pdf']);
      cache.set(ProjectCache.filesKey(10), ['file10.pdf']);

      cache.invalidateProject(1);

      expect(cache.get<List>(ProjectCache.filesKey(1)), isNull);

      expect(cache.get<List>(ProjectCache.filesKey(10)), ['file10.pdf']);
    });
  });
}
