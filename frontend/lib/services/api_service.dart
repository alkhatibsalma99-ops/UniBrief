import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart' as picker;
import 'package:http/http.dart' as http;
import 'error_handler.dart';
import 'auth_storage.dart';
import 'project_cache.dart';
import 'package:flutter/foundation.dart';

class ApiService {
  // =====================================
  // CONFIGURATION
  // =====================================

  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://unibrief-1.onrender.com',
  );
  static const Duration defaultTimeout = Duration(seconds: 45);
  static const Duration submissionTimeout = Duration(minutes: 10);

  static const Duration aiTimeout = Duration(minutes: 3);

  static const Duration uploadTimeout = Duration(minutes: 3);

  static Future<String?>? _refreshInProgress;
  static int _sessionGeneration = 0;

  static final Set<String> _sessionTokens = {};

  static bool _sessionClosing = false;

  static void _resetSession() {
    _sessionGeneration++;
    _sessionTokens.clear();
    clearCache();
  }

  static void _ensureSession(int generation) {
    if (_sessionClosing || generation != _sessionGeneration) {
      throw const SessionExpiredException();
    }
  }

  static http.Client _client = http.Client();

  @visibleForTesting
  static void setHttpClientForTesting(http.Client client) {
    _client.close();
    _client = client;
  }

  @visibleForTesting
  static void resetHttpClientForTesting() {
    _client.close();
    _client = http.Client();
  }

  // =====================================
  // HEADERS
  // =====================================

  static Map<String, String> _headers(String token) {
    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
  }

  static Future<void> deletePdf(String token, int projectId, int fileId) async {
    final response = await _authorizedRequest(
      token,
      (activeToken) => _client
          .delete(
            Uri.parse('$baseUrl/projects/$projectId/files/$fileId'),
            headers: _headers(activeToken),
          )
          .timeout(uploadTimeout),
    );

    _decode(response);

    ProjectCache.instance.invalidateProject(projectId);
  }

  static List<dynamic> _asList(dynamic data) {
    if (data is List) {
      return List<dynamic>.from(data);
    }

    if (data is Map) {
      for (final key in [
        'items',
        'results',
        'files',
        'projects',
        'requirements',
        'checklist',
        'submission_results',
        'details',
      ]) {
        if (data[key] is List) {
          return List<dynamic>.from(data[key]);
        }
      }
    }

    if (data == null) return [];

    throw Exception('Expected a list from server');
  }

  // =====================================
  // RESPONSE HELPERS
  // =====================================

  static dynamic _decode(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode);
    }

    if (response.bodyBytes.isEmpty) {
      return null;
    }

    final body = utf8.decode(response.bodyBytes);

    try {
      return jsonDecode(body);
    } on FormatException {
      return body;
    }
  }

  // =====================================
  // TOKEN STORAGE
  // =====================================

  static Future<void> saveLoginTokens(dynamic response) async {
    if (_sessionClosing) {
      throw const SessionExpiredException();
    }
    if (response is! Map) {
      throw Exception('Invalid login response');
    }

    final accessToken = response['access_token'];
    final refreshToken = response['refresh_token'];

    if (accessToken is! String || accessToken.isEmpty) {
      throw Exception('Access token is missing');
    }

    _sessionClosing = true;
    _resetSession();

    try {
      try {
        await _refreshInProgress;
      } catch (_) {
        // Continue after a failed refresh.
      }

      await AuthStorage.clearTokens();

      if (refreshToken is String && refreshToken.isNotEmpty) {
        await AuthStorage.saveTokens(
          accessToken: accessToken,
          refreshToken: refreshToken,
        );
      } else {
        await AuthStorage.saveToken(accessToken);
      }

      _sessionTokens.add(accessToken);
    } catch (_) {
      _resetSession();
      await AuthStorage.clearTokens();
      rethrow;
    } finally {
      _sessionClosing = false;
    }
  }
  // =====================================
  // REFRESH TOKEN
  // =====================================

  static Future<String?> refreshAccessToken() async {
    final generation = _sessionGeneration;

    _ensureSession(generation);

    final existing = _refreshInProgress;

    if (existing != null) {
      final result = await existing;

      _ensureSession(generation);

      return result;
    }

    final operation = _performTokenRefresh(generation);

    _refreshInProgress = operation;

    try {
      final result = await operation;

      _ensureSession(generation);

      return result;
    } finally {
      if (identical(_refreshInProgress, operation)) {
        _refreshInProgress = null;
      }
    }
  }

  static Future<String?> _performTokenRefresh(int generation) async {
    _ensureSession(generation);

    final refreshToken = await AuthStorage.getRefreshToken();

    _ensureSession(generation);

    if (refreshToken == null || refreshToken.isEmpty) {
      return null;
    }

    final response = await _client
        .post(
          Uri.parse('$baseUrl/refresh'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'refresh_token': refreshToken}),
        )
        .timeout(defaultTimeout);

    _ensureSession(generation);

    if (response.statusCode == 401) {
      _sessionClosing = true;
      _resetSession();

      try {
        await AuthStorage.clearTokens();
      } finally {
        _sessionClosing = false;
      }

      return null;
    }

    final data = _decode(response);

    if (data is! Map) {
      throw Exception('Invalid refresh response');
    }

    final accessToken = data['access_token'];
    final newRefreshToken = data['refresh_token'];

    if (accessToken is! String || accessToken.isEmpty) {
      throw Exception('Invalid access token');
    }

    _ensureSession(generation);

    if (newRefreshToken is String && newRefreshToken.isNotEmpty) {
      await AuthStorage.saveTokens(
        accessToken: accessToken,
        refreshToken: newRefreshToken,
      );
    } else {
      await AuthStorage.saveToken(accessToken);
    }

    _ensureSession(generation);

    _sessionTokens.add(accessToken);

    clearCache();

    return accessToken;
  }

  // =====================================
  // AUTHORIZED REQUESTS
  // =====================================

  static Future<http.Response> _authorizedRequest(
    String token,
    Future<http.Response> Function(String) send,
  ) async {
    final generation = _sessionGeneration;

    _ensureSession(generation);

    if (!_sessionTokens.contains(token)) {
      throw const SessionExpiredException();
    }

    final pendingRefresh = _refreshInProgress;

    if (pendingRefresh != null) {
      await pendingRefresh;

      _ensureSession(generation);
    }

    final storedToken = await AuthStorage.getToken();

    _ensureSession(generation);

    if (storedToken == null ||
        storedToken.isEmpty ||
        !_sessionTokens.contains(storedToken)) {
      throw const SessionExpiredException();
    }

    var activeToken = storedToken;

    var response = await send(activeToken);

    _ensureSession(generation);

    if (response.statusCode != 401) {
      return response;
    }

    final currentRefresh = _refreshInProgress;

    if (currentRefresh != null) {
      await currentRefresh;

      _ensureSession(generation);
    }

    final latestToken = await AuthStorage.getToken();

    _ensureSession(generation);

    if (latestToken != null &&
        latestToken.isNotEmpty &&
        latestToken != activeToken &&
        _sessionTokens.contains(latestToken)) {
      activeToken = latestToken;

      response = await send(activeToken);

      _ensureSession(generation);

      if (response.statusCode != 401) {
        return response;
      }
    }

    final refreshed = await refreshAccessToken();

    _ensureSession(generation);

    if (refreshed == null || !_sessionTokens.contains(refreshed)) {
      throw const SessionExpiredException();
    }

    response = await send(refreshed);

    _ensureSession(generation);

    return response;
  }
  // =====================================
  // HTTP METHODS
  // =====================================

  static Future<http.Response> _get(
    String path,
    String token, {
    Duration timeout = defaultTimeout,
  }) {
    return _authorizedRequest(
      token,
      (activeToken) => _client
          .get(Uri.parse('$baseUrl$path'), headers: _headers(activeToken))
          .timeout(timeout),
    );
  }

  static Future<http.Response> _post(
    String path,
    String token, {
    Object? body,
    Duration timeout = defaultTimeout,
  }) {
    return _authorizedRequest(
      token,
      (activeToken) => _client
          .post(
            Uri.parse('$baseUrl$path'),
            headers: _headers(activeToken),
            body: body == null ? null : jsonEncode(body),
          )
          .timeout(timeout),
    );
  }

  static Future<http.Response> _patch(
    String path,
    String token, {
    Object? body,
  }) {
    return _authorizedRequest(
      token,
      (activeToken) => _client
          .patch(
            Uri.parse('$baseUrl$path'),
            headers: _headers(activeToken),
            body: jsonEncode(body ?? {}),
          )
          .timeout(defaultTimeout),
    );
  }

  static Future<http.Response> _delete(String path, String token) {
    return _authorizedRequest(
      token,
      (activeToken) => _client
          .delete(Uri.parse('$baseUrl$path'), headers: _headers(activeToken))
          .timeout(defaultTimeout),
    );
  }

  static Future<List<dynamic>> _getList(
    String path,
    String token, {
    bool forceRefresh = false,
  }) async {
    final response = await _get(path, token);
    return _asList(_decode(response));
  }

  static Future<List<dynamic>> _getCachedList({
    required String token,
    required String path,
    required String cacheKey,
    bool forceRefresh = false,
  }) async {
    final generation = _sessionGeneration;

    _ensureSession(generation);

    if (!_sessionTokens.contains(token)) {
      throw const SessionExpiredException();
    }

    final pendingRefresh = _refreshInProgress;

    if (pendingRefresh != null) {
      await pendingRefresh;
      _ensureSession(generation);
    }

    final activeToken = await AuthStorage.getToken();

    _ensureSession(generation);

    if (activeToken == null || !_sessionTokens.contains(activeToken)) {
      throw const SessionExpiredException();
    }

    final cache = ProjectCache.instance;
    final scope = 'session:$generation';

    cache.setSession(scope);

    if (!forceRefresh) {
      final cached = cache.get<List<dynamic>>(cacheKey);

      if (cached != null) {
        return List<dynamic>.from(jsonDecode(jsonEncode(cached)) as List);
      }
    }

    final revision = cache.revision;

    final result = await _getList(path, token, forceRefresh: true);

    _ensureSession(generation);

    if (cache.revision == revision && cache.belongsToSession(scope)) {
      cache.set(cacheKey, jsonDecode(jsonEncode(result)));
    }

    return result;
  }

  static void clearCache() {
    ProjectCache.instance.clear();
  }

  static Future<List<dynamic>?> getCachedProjects(String token) async {
    final generation = _sessionGeneration;
    final cache = ProjectCache.instance;
    final revision = cache.revision;

    if (_sessionClosing || !_sessionTokens.contains(token)) {
      return null;
    }

    final activeToken = await AuthStorage.getToken();

    if (_sessionClosing ||
        generation != _sessionGeneration ||
        activeToken == null ||
        !_sessionTokens.contains(activeToken) ||
        cache.revision != revision ||
        !cache.belongsToSession('session:$generation')) {
      return null;
    }

    final cached = cache.get<List<dynamic>>(ProjectCache.projectsKey);

    if (cached == null) return null;

    return List<dynamic>.from(jsonDecode(jsonEncode(cached)) as List);
  }
  // =====================================
  // REGISTER
  // =====================================

  static Future<dynamic> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final response = await _client
        .post(
          Uri.parse('$baseUrl/register'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'name': name,
            'email': email,
            'password': password,
          }),
        )
        .timeout(defaultTimeout);

    return _decode(response);
  }

  // =====================================
  // LOGIN
  // Returns Map with access_token
  // =====================================

  static Future<dynamic> login(String email, String password) async {
    final generation = _sessionGeneration;

    _ensureSession(generation);

    final response = await _client
        .post(
          Uri.parse('$baseUrl/login'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email, 'password': password}),
        )
        .timeout(defaultTimeout);

    _ensureSession(generation);

    final data = _decode(response);

    await saveLoginTokens(data);

    return data;
  }
  // =====================================
  // CURRENT USER
  // =====================================

  static Future<dynamic> getMe(String token) async {
    final response = await _get('/me', token);
    return _decode(response);
  }
  // =====================================
  // RESTORE SAVED SESSION
  // =====================================

  static Future<String?> restoreSession() async {
    final generation = _sessionGeneration;

    _ensureSession(generation);

    var accessToken = await AuthStorage.getToken();

    _ensureSession(generation);

    final refreshToken = await AuthStorage.getRefreshToken();

    _ensureSession(generation);

    if ((accessToken == null || accessToken.isEmpty) &&
        (refreshToken == null || refreshToken.isEmpty)) {
      _resetSession();
      return null;
    }

    Future<http.Response> validateToken(String token) {
      return _client
          .get(Uri.parse('$baseUrl/me'), headers: _headers(token))
          .timeout(defaultTimeout);
    }

    if (accessToken != null && accessToken.isNotEmpty) {
      final response = await validateToken(accessToken);

      _ensureSession(generation);

      if (response.statusCode != 401) {
        _decode(response);

        _sessionTokens.add(accessToken);

        return accessToken;
      }
    }

    try {
      accessToken = await refreshAccessToken();
    } on SessionExpiredException {
      if (generation != _sessionGeneration &&
          !_sessionClosing &&
          _sessionTokens.isEmpty) {
        return null;
      }

      rethrow;
    }

    _ensureSession(generation);

    if (accessToken == null || accessToken.isEmpty) {
      _resetSession();
      await AuthStorage.clearTokens();

      return null;
    }

    final response = await validateToken(accessToken);

    _ensureSession(generation);

    if (response.statusCode == 401) {
      _resetSession();
      await AuthStorage.clearTokens();

      return null;
    }

    _decode(response);

    _sessionTokens.add(accessToken);

    return accessToken;
  }
  // =====================================
  // DELETE ACCOUNT
  // =====================================

  static Future<void> deleteAccount(String token) async {
    final generation = _sessionGeneration;

    _ensureSession(generation);

    final response = await _authorizedRequest(
      token,
      (activeToken) => _client
          .delete(Uri.parse('$baseUrl/me'), headers: _headers(activeToken))
          .timeout(uploadTimeout),
    );

    _ensureSession(generation);

    _decode(response);

    _sessionClosing = true;
    _resetSession();

    try {
      try {
        await _refreshInProgress;
      } catch (_) {
        // Continue cleanup after successful deletion.
      }

      await AuthStorage.clearTokens();
    } finally {
      _resetSession();
      _sessionClosing = false;
    }
  }
  // =====================================
  // LOGOUT
  // =====================================

  static Future<void> logout() async {
    if (_sessionClosing) {
      throw const SessionExpiredException();
    }

    _sessionClosing = true;
    _resetSession();

    try {
      try {
        await _refreshInProgress;
      } catch (_) {
        // Continue logout even if refresh failed.
      }

      final refreshToken = await AuthStorage.getRefreshToken();

      if (refreshToken != null && refreshToken.isNotEmpty) {
        await _client
            .post(
              Uri.parse('$baseUrl/logout'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'refresh_token': refreshToken}),
            )
            .timeout(defaultTimeout);
      }
    } finally {
      try {
        await AuthStorage.clearTokens();
      } finally {
        _resetSession();
        _sessionClosing = false;
      }
    }
  }
  // =====================================
  // PROJECTS
  // =====================================

  static Future<List<dynamic>> getProjects(
    String token, {
    bool forceRefresh = false,
  }) async {
    final generation = _sessionGeneration;

    _ensureSession(generation);

    if (!_sessionTokens.contains(token)) {
      throw const SessionExpiredException();
    }

    final cache = ProjectCache.instance;
    final scope = 'session:$generation';

    if (!forceRefresh) {
      final cached = await getCachedProjects(token);

      _ensureSession(generation);

      if (cached != null) {
        return cached;
      }
    }

    cache.setSession(scope);

    final revision = cache.revision;

    final result = await _getList('/projects', token, forceRefresh: true);

    _ensureSession(generation);

    final activeToken = await AuthStorage.getToken();

    _ensureSession(generation);

    if (activeToken == null || !_sessionTokens.contains(activeToken)) {
      throw const SessionExpiredException();
    }

    if (cache.revision == revision && cache.belongsToSession(scope)) {
      cache.set(ProjectCache.projectsKey, jsonDecode(jsonEncode(result)));
    }

    return result;
  }

  static Future<dynamic> createProject(
    String token,
    String title, [
    String description = '',
  ]) async {
    final response = await _post(
      '/projects',
      token,
      body: {'title': title, 'description': description},
    );

    final result = _decode(response);

    ProjectCache.instance.invalidate(ProjectCache.projectsKey);

    return result;
  }

  static Future<dynamic> updateProject(
    String token,
    int projectId,
    String title,
    String description,
  ) async {
    final response = await _patch(
      '/projects/$projectId',
      token,
      body: {'title': title, 'description': description},
    );

    final result = _decode(response);

    ProjectCache.instance.invalidate(ProjectCache.projectsKey);

    ProjectCache.instance.invalidateProject(projectId);

    return result;
  }

  static Future<dynamic> deleteProject(String token, int projectId) async {
    final response = await _delete('/projects/$projectId', token);

    final result = _decode(response);

    ProjectCache.instance.invalidate(ProjectCache.projectsKey);

    ProjectCache.instance.invalidateProject(projectId);

    return result;
  }

  // =====================================
  // PROJECT FILES
  // =====================================

  static const String requirementsRole = 'requirements';
  static const String submissionRole = 'submission';
  static const String unclassifiedRole = 'unclassified';

  static const Set<String> assignableFileRoles = {
    requirementsRole,
    submissionRole,
  };

  static String getFileRole(dynamic file) {
    if (file is Map) {
      final role = file['file_role'];

      if (role == requirementsRole || role == submissionRole) {
        return role as String;
      }
    }

    return unclassifiedRole;
  }

  static Future<List<dynamic>> getProjectFiles(
    String token,
    int projectId, {
    bool forceRefresh = false,
  }) async {
    final files = await _getCachedList(
      token: token,
      path: '/projects/$projectId/files',
      cacheKey: ProjectCache.filesKey(projectId),
      forceRefresh: forceRefresh,
    );

    return files.map((file) {
      if (file is! Map) {
        throw const FormatException('Invalid project file response');
      }

      return {
        ...Map<String, dynamic>.from(file),
        'file_role': getFileRole(file),
      };
    }).toList();
  }

  // =====================================
  // UPLOAD PDF WITH FILE ROLE
  // =====================================

  static Future<dynamic> uploadPdf(
    String token,
    int projectId,
    picker.PlatformFile file, {
    String? fileRole,
  }) async {
    if (!file.name.toLowerCase().endsWith('.pdf')) {
      throw Exception('Please select a PDF file');
    }

    if (fileRole != null && !assignableFileRoles.contains(fileRole)) {
      throw ArgumentError('Invalid file role');
    }

    final bytes = await file.readAsBytes();

    Future<http.Response> sendUpload(String activeToken) async {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/projects/$projectId/files'),
      );

      request.headers['Authorization'] = 'Bearer $activeToken';

      // Send the selected file role.
      if (fileRole != null) {
        request.fields['file_role'] = fileRole;
      }

      request.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: file.name),
      );

      final client = http.Client();

      try {
        final streamedResponse = await client
            .send(request)
            .timeout(uploadTimeout);

        return await http.Response.fromStream(
          streamedResponse,
        ).timeout(uploadTimeout);
      } finally {
        client.close();
      }
    }

    final response = await _authorizedRequest(token, sendUpload);

    final result = _decode(response);

    ProjectCache.instance.invalidateProject(projectId);

    return result;
  }
  // =====================================
  // UPDATE FILE ROLE
  // =====================================

  static Future<dynamic> updateFileRole(
    String token,
    int projectId,
    int fileId,
    String fileRole,
  ) async {
    if (!assignableFileRoles.contains(fileRole)) {
      throw ArgumentError('Invalid file role');
    }

    final response = await _patch(
      '/projects/$projectId/files/$fileId/role',
      token,
      body: {'file_role': fileRole},
    );

    final result = _decode(response);

    ProjectCache.instance.invalidateProject(projectId);

    return result;
  }

  // =====================================
  // FILE TEXT
  // =====================================

  static Future<dynamic> getFileText(
    String token,
    int projectId,
    int fileId,
  ) async {
    final response = await _get(
      '/projects/$projectId/files/$fileId/text',
      token,
    );

    return _decode(response);
  }

  // =====================================
  // EXTRACT REQUIREMENTS
  // =====================================

  static Future<dynamic> extractRequirements(
    String token,
    int projectId,
    int fileId,
  ) async {
    final response = await _get(
      '/projects/$projectId/files/$fileId/requirements',
      token,
      timeout: aiTimeout,
    );

    final result = _decode(response);

    ProjectCache.instance.invalidateProject(projectId);

    return result;
  }

  // =====================================
  // ANALYZE FILE WITH AI
  // =====================================

  static Future<dynamic> analyzeFile(
    String token,
    int projectId,
    int fileId,
  ) async {
    final response = await _post(
      '/projects/$projectId/files/$fileId/analyze',
      token,
      timeout: aiTimeout,
    );

    final result = _decode(response);

    ProjectCache.instance.invalidateProject(projectId);

    return result;
  }

  // =====================================
  // GET REQUIREMENTS
  // =====================================

  static Future<List<dynamic>> getRequirements(
    String token,
    int projectId, {
    bool forceRefresh = false,
  }) {
    return _getCachedList(
      token: token,
      path: '/projects/$projectId/requirements',
      cacheKey: ProjectCache.requirementsKey(projectId),
      forceRefresh: forceRefresh,
    );
  }

  // =====================================
  // GENERATE CHECKLIST
  // =====================================

  static Future<List<dynamic>> generateChecklist(
    String token,
    int projectId,
  ) async {
    final response = await _post(
      '/projects/$projectId/checklist/generate',
      token,
      timeout: aiTimeout,
    );

    final result = _asList(_decode(response));

    ProjectCache.instance.invalidate(ProjectCache.checklistKey(projectId));

    return result;
  }

  // =====================================
  // GET CHECKLIST
  // =====================================

  static Future<List<dynamic>> getChecklist(
    String token,
    int projectId, {
    bool forceRefresh = false,
  }) {
    return _getCachedList(
      token: token,
      path: '/projects/$projectId/checklist',
      cacheKey: ProjectCache.checklistKey(projectId),
      forceRefresh: forceRefresh,
    );
  }

  // =====================================
  // UPDATE CHECKLIST ITEM
  // =====================================

  static Future<dynamic> updateChecklistItem(
    String token,
    int itemId,
    bool completed,
  ) async {
    final response = await _patch(
      '/checklist/$itemId',
      token,
      body: {'completed': completed},
    );

    final result = _decode(response);

    ProjectCache.instance.clearEntries();
    return result;
  }

  // =====================================
  // CHECK SUBMISSION
  // =====================================

  static Future<dynamic> checkSubmission(
    String token,
    int projectId,
    int fileId,
  ) async {
    final response = await _post(
      '/projects/$projectId/submission/$fileId/check',
      token,
      timeout: submissionTimeout,
    );

    final result = _decode(response);

    ProjectCache.instance.invalidateProject(projectId);

    return result;
  }

  // =====================================
  // SUBMISSION RESULTS
  // =====================================

  static Future<List<dynamic>> getSubmissionResults(
    String token,
    int projectId, {
    bool forceRefresh = false,
  }) {
    return _getCachedList(
      token: token,
      path: '/projects/$projectId/submission-results',
      cacheKey: ProjectCache.submissionResultsKey(projectId),
      forceRefresh: forceRefresh,
    );
  }
  // =====================================
  // FINAL REPORT
  // =====================================

  static Future<dynamic> getSubmissionReport(
    String token,
    int projectId,
    int fileId, {
    bool forceRefresh = false,
  }) async {
    final generation = _sessionGeneration;

    _ensureSession(generation);

    if (!_sessionTokens.contains(token)) {
      throw const SessionExpiredException();
    }

    final pendingRefresh = _refreshInProgress;

    if (pendingRefresh != null) {
      await pendingRefresh;
      _ensureSession(generation);
    }

    final activeToken = await AuthStorage.getToken();

    _ensureSession(generation);

    if (activeToken == null || !_sessionTokens.contains(activeToken)) {
      throw const SessionExpiredException();
    }

    final cache = ProjectCache.instance;

    final scope = 'session:$generation';

    final cacheKey = ProjectCache.reportKey(projectId, fileId);

    cache.setSession(scope);

    if (!forceRefresh) {
      final cached = cache.get<Map<String, dynamic>>(cacheKey);

      if (cached != null) {
        return jsonDecode(jsonEncode(cached));
      }
    }

    final revision = cache.revision;

    final response = await _get(
      '/projects/$projectId/submission/$fileId/report',
      token,
      timeout: aiTimeout,
    );

    _ensureSession(generation);

    final result = _decode(response);

    if (result is! Map<String, dynamic>) {
      throw const FormatException('Invalid submission report response');
    }

    if (cache.revision == revision && cache.belongsToSession(scope)) {
      cache.set(cacheKey, jsonDecode(jsonEncode(result)));
    }

    return result;
  }

  // =====================================
  // AI TRANSLATION
  // =====================================

  static Future<List<String>> translateContent({
    required String token,
    required int projectId,
    required String language,
    required List<String> texts,
  }) async {
    if (!['en', 'de', 'ar'].contains(language)) {
      throw ArgumentError('Unsupported language: $language');
    }

    if (texts.isEmpty) {
      return [];
    }

    final translations = <String>[];
    var start = 0;

    while (start < texts.length) {
      final batch = <String>[];
      var characters = 0;

      while (start < texts.length && batch.length < 30) {
        final value = texts[start];

        if (value.length > 4000) {
          throw ArgumentError('Text exceeds 4000 characters');
        }

        if (batch.isNotEmpty && characters + value.length > 30000) {
          break;
        }

        batch.add(value);
        characters += value.length;
        start++;
      }

      final response = await _post(
        '/projects/$projectId/translate',
        token,
        body: {'target_language': language, 'texts': batch},
        timeout: aiTimeout,
      );

      final data = _decode(response);

      if (data is! Map) {
        throw Exception('Invalid translation response');
      }

      final rawTranslations = data['translations'];

      if (rawTranslations is! List) {
        throw Exception('Translations list is missing');
      }

      final translatedBatch = rawTranslations
          .map((value) => value.toString())
          .toList();

      if (translatedBatch.length != batch.length) {
        throw Exception('Translation count mismatch');
      }

      translations.addAll(translatedBatch);
    }

    return translations;
  }
}
