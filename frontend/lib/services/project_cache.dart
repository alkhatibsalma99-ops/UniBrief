class _CacheEntry {
  final Object value;
  final DateTime createdAt;

  _CacheEntry(this.value) : createdAt = DateTime.now();
}

class ProjectCache {
  ProjectCache._();

  static final ProjectCache instance = ProjectCache._();

  static const Duration cacheDuration = Duration(minutes: 5);

  final Map<String, _CacheEntry> _entries = {};

  String? _sessionScope;
  int _revision = 0;

  int get revision => _revision;
  bool belongsToSession(String sessionScope) {
    return _sessionScope == sessionScope;
  }

  // SESSION MANAGEMENT

  void setSession(String sessionScope) {
    if (_sessionScope != sessionScope) {
      clear();
      _sessionScope = sessionScope;
    }
  }

  // SAVE DATA

  void set<T extends Object>(String key, T value) {
    if (_sessionScope == null) return;

    _entries[key] = _CacheEntry(value);
  }

  // READ DATA

  T? get<T>(String key) {
    if (_sessionScope == null) return null;

    final entry = _entries[key];

    if (entry == null) return null;

    final expired = DateTime.now().difference(entry.createdAt) >= cacheDuration;

    if (expired) {
      _entries.remove(key);
      return null;
    }

    final value = entry.value;

    return value is T ? value as T : null;
  }

  // REMOVE SINGLE ENTRY

  void invalidate(String key) {
    _revision++;
    _entries.remove(key);
  }

  // REMOVE PROJECT DATA
  void invalidateProject(int projectId) {
    _revision++;

    final prefix = 'project:$projectId:';

    _entries.removeWhere((key, value) => key.startsWith(prefix));
  }
  // CLEAR DATA WITHOUT ENDING SESSION

  void clearEntries() {
    _revision++;
    _entries.clear();
  }

  // CLEAR ALL DATA

  // CLEAR ALL DATA AND SESSION

  void clear() {
    clearEntries();
    _sessionScope = null;
  }

  // CACHE KEYS

  static const String projectsKey = 'projects';

  static String filesKey(int projectId) => 'project:$projectId:files';

  static String requirementsKey(int projectId) =>
      'project:$projectId:requirements';

  static String checklistKey(int projectId) => 'project:$projectId:checklist';

  static String submissionResultsKey(int projectId) =>
      'project:$projectId:submission-results';

  static String reportKey(int projectId, int fileId) =>
      'project:$projectId:report:$fileId';
}
