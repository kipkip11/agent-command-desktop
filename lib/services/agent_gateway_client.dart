import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/agent_models.dart';

class AgentGatewayException implements Exception {
  const AgentGatewayException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class AgentGatewayClient {
  AgentGatewayClient({
    required String baseUrl,
    required String token,
    http.Client? httpClient,
  })  : _baseUrl = AgentPairingPayload.normalizeBaseUrl(baseUrl),
        _token = token.trim(),
        _http = httpClient ?? http.Client();

  String _baseUrl;
  String _token;
  final http.Client _http;

  String get baseUrl => _baseUrl;
  String get token => _token;

  void updateCredentials({required String baseUrl, required String token}) {
    _baseUrl = AgentPairingPayload.normalizeBaseUrl(baseUrl);
    _token = token.trim();
  }

  Map<String, String> _headers({bool jsonBody = false}) => {
        if (_token.isNotEmpty) 'Authorization': 'Bearer $_token',
        if (jsonBody) 'Content-Type': 'application/json',
        'Accept-Encoding': 'gzip',
      };

  Uri _buildUri(String path, [Map<String, String>? query]) {
    if (_baseUrl.isEmpty) {
      throw const AgentGatewayException('Chưa cấu hình URL Gateway.');
    }
    final parsed = Uri.tryParse('$_baseUrl$path');
    if (parsed == null || !parsed.hasScheme) {
      throw const AgentGatewayException('URL Gateway không hợp lệ.');
    }
    return query == null || query.isEmpty
        ? parsed
        : parsed.replace(queryParameters: query);
  }

  Future<bool> healthCheck() async {
    try {
      final resp = await _http
          .get(_buildUri('/health'))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return false;
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      return data is Map<String, dynamic> && data['ok'] == true;
    } on SocketException catch (e) {
      throw AgentGatewayException(_formatSocketError(e));
    } on http.ClientException catch (e) {
      throw AgentGatewayException(_formatClientError(e));
    } on TimeoutException {
      throw AgentGatewayException('Kết nối tới $_baseUrl bị quá thời gian (timeout).');
    }
  }

  Future<AgentHostInfo?> fetchHostInfo() async {
    try {
      final data = await _getJson('/v1/host');
      return AgentHostInfo.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  /// Resolves root Hub URL when currently pointing at `/relay/m/<id>` so discovery still works.
  static String hubRootFromUrl(String url) {
    final normalized = AgentPairingPayload.normalizeBaseUrl(url);
    final idx = normalized.indexOf('/relay/m/');
    return idx >= 0 ? normalized.substring(0, idx) : normalized;
  }

  /// Extracts `<id>` from a relay URL (`.../relay/m/<id>`), or returns null for direct hosts.
  static String? relayMachineIdFromUrl(String url) {
    final normalized = AgentPairingPayload.normalizeBaseUrl(url);
    const marker = '/relay/m/';
    final idx = normalized.indexOf(marker);
    if (idx < 0) return null;
    final rest = normalized.substring(idx + marker.length);
    final slash = rest.indexOf('/');
    final id = (slash >= 0 ? rest.substring(0, slash) : rest).trim();
    return id.isEmpty ? null : id;
  }

  Future<bool> renameHostAtUrl({
    required String targetUrl,
    required String token,
    required String name,
  }) async {
    final normalized = AgentPairingPayload.normalizeBaseUrl(targetUrl);
    if (normalized.isEmpty) return false;
    final relayId = relayMachineIdFromUrl(normalized);
    final endpoint = relayId != null
        ? '${hubRootFromUrl(normalized)}/v1/relay/machines/$relayId/name'
        : '$normalized/v1/host/name';
    final uri = Uri.tryParse(endpoint);
    if (uri == null || !uri.hasScheme) return false;
    final trimmedTok = token.trim();
    try {
      final resp = await _http
          .put(
            uri,
            headers: {
              if (trimmedTok.isNotEmpty) 'Authorization': 'Bearer $trimmedTok',
              'Content-Type': 'application/json',
              'Accept-Encoding': 'gzip',
            },
            body: jsonEncode({'name': name.trim()}),
          )
          .timeout(const Duration(seconds: 10));
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<bool> renameRelayMachine({
    required String machineId,
    required String name,
  }) async {
    final hubRoot = hubRootFromUrl(_baseUrl);
    final mid = machineId.trim();
    if (hubRoot.isEmpty || mid.isEmpty) return false;
    final uri = Uri.tryParse('$hubRoot/v1/relay/machines/$mid/name');
    if (uri == null || !uri.hasScheme) return false;
    try {
      final resp = await _http
          .put(
            uri,
            headers: _headers(jsonBody: true),
            body: jsonEncode({'name': name.trim()}),
          )
          .timeout(const Duration(seconds: 10));
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<List<AgentRelayMachine>> fetchRelayMachines() async {
    try {
      final hubRoot = hubRootFromUrl(_baseUrl);
      if (hubRoot.isEmpty) return const [];
      final resp = await _http
          .get(Uri.parse('$hubRoot/v1/relay/machines'), headers: _headers())
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return const [];
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      if (data is! Map<String, dynamic>) return const [];
      final raw = (data['machines'] as List?) ?? const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AgentRelayMachine.fromJson)
          .where((m) => m.machineId.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<AgentEngineStatus>> fetchEngines() async {
    final data = await _getJson('/v1/engines');
    final raw = (data['engines'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AgentEngineStatus.fromJson)
        .toList();
  }

  Future<AgentBootstrapPayload?> fetchBootstrap({int limit = 80}) async {
    try {
      final data = await _getJson('/v1/bootstrap', query: {'limit': '$limit'});
      if (data['ok'] != true || data['engines'] is! List) return null;
      return AgentBootstrapPayload.fromJson(data);
    } on AgentGatewayException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 405) return null;
      rethrow;
    }
  }

  Future<List<AgentEngineQuota>> fetchQuotas({
    AgentEngineId? engine,
    String? sessionId,
    String? profile,
    bool refresh = false,
  }) async {
    try {
      final query = <String, String>{
        if (engine != null) 'engine': engine.value,
        if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
        if (profile != null && profile.isNotEmpty) 'profile': profile,
        if (refresh) 'refresh': 'true',
      };
      final data = await _getJson('/v1/quota', query: query);
      final raw = (data['quotas'] as List?) ?? const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AgentEngineQuota.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<AgentSessionTelemetry?> fetchSessionMetrics({
    required AgentEngineId engine,
    required String sessionId,
    String? model,
  }) async {
    try {
      final data = await _getJson(
        '/v1/sessions/${engine.value}/${Uri.encodeComponent(sessionId)}/metrics',
        query: {if (model != null && model.isNotEmpty) 'model': model},
      );
      final raw = data['metrics'];
      if (raw is Map<String, dynamic>) {
        return AgentSessionTelemetry.fromJson(raw);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<double> fetchSystemAvgTps() async {
    try {
      final data = await _getJson('/v1/telemetry/system');
      return (data['system_avg_tps'] as num?)?.toDouble() ?? 0.0;
    } catch (_) {
      return 0.0;
    }
  }

  Future<Map<String, dynamic>?> fetchSharedMemoryState({
    String sessionId = '',
    String workspaceCwd = '',
  }) async {
    try {
      return await _getJson(
        '/v1/memory/state',
        query: {
          if (sessionId.isNotEmpty) 'session_id': sessionId,
          if (workspaceCwd.isNotEmpty) 'workspace_cwd': workspaceCwd,
        },
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> recallSharedMemoryFacts({
    String query = '',
    String? scope,
    String workspaceCwd = '',
    String sessionId = '',
    int limit = 12,
  }) async {
    try {
      final data = await _getJson(
        '/v1/memory/facts',
        query: {
          if (query.isNotEmpty) 'query': query,
          if (scope != null && scope.isNotEmpty) 'scope': scope,
          if (workspaceCwd.isNotEmpty) 'workspace_cwd': workspaceCwd,
          if (sessionId.isNotEmpty) 'session_id': sessionId,
          'limit': '$limit',
        },
      );
      return ((data['facts'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>?> saveSharedMemoryFact({
    required String topic,
    required String fact,
    String scope = 'workspace',
    String workspaceCwd = '',
    String sessionId = '',
  }) async {
    try {
      return await _postJson(
        '/v1/memory/facts',
        body: {
          'topic': topic,
          'fact': fact,
          'scope': scope,
          'workspace_cwd': workspaceCwd,
          'session_id': sessionId,
          'author_engine': 'studio',
        },
      );
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> fetchBrowserStatus() async {
    try {
      return await _getJson('/v1/browser/status');
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> navigateBrowser({
    String action = 'goto',
    String url = '',
    String? tabId,
    bool headless = true,
  }) async {
    try {
      return await _postJson(
        '/v1/browser/navigate',
        body: {
          'action': action,
          'url': url,
          if (tabId != null) 'tab_id': tabId,
          'headless': headless,
        },
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> sendBrowserInput(Map<String, dynamic> payload) async {
    try {
      final res = await _postJson('/v1/browser/input', body: payload);
      return res['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Uri? browserScreencastWsUri({String? tabId, int quality = 72}) {
    final base = Uri.tryParse(baseUrl);
    if (base == null) return null;
    final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
    final prefix = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(
      scheme: wsScheme,
      path: '$prefix/v1/ws/browser/screencast',
      queryParameters: {
        'token': token,
        'quality': '$quality',
        if (tabId != null && tabId.isNotEmpty) 'tab_id': tabId,
      },
    );
  }

  // --- Studio Vault (Skills, Plugins, Skill->Plugin, GitHub Repos) ---

  Future<List<Map<String, dynamic>>> fetchVaultSkills() async {
    try {
      final d = await _getJson('/v1/vault/skills');
      return ((d['skills'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>> saveVaultSkill(Map<String, dynamic> body) =>
      _postJson('/v1/vault/skills', body: body);

  Future<Map<String, dynamic>> setSkillAgents(String slug, List<String> agents) =>
      _putJson('/v1/vault/skills/${Uri.encodeComponent(slug)}/agents', body: {'agents': agents});

  Future<Map<String, dynamic>> compileSkillToPlugin(
    String slug, {
    List<String>? assignedAgents,
    bool exportHarness = true,
  }) =>
      _postJson(
        '/v1/vault/skills/${Uri.encodeComponent(slug)}/compile-plugin',
        body: {
          if (assignedAgents != null) 'assigned_agents': assignedAgents,
          'export_harness': exportHarness,
        },
      );

  Future<List<Map<String, dynamic>>> fetchVaultPlugins() async {
    try {
      final d = await _getJson('/v1/vault/plugins');
      return ((d['plugins'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>> setPluginAgents(String pluginId, List<String> agents) =>
      _putJson('/v1/vault/plugins/${Uri.encodeComponent(pluginId)}/agents', body: {'agents': agents});

  Future<(List<Map<String, dynamic>>, List<String>)> fetchVaultRepos({String? category}) async {
    try {
      final d = await _getJson(
        '/v1/vault/repos',
        query: {if (category != null && category.isNotEmpty && category != 'all') 'category': category},
      );
      final repos = ((d['repos'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();
      final cats = ((d['categories'] as List?) ?? const []).map((e) => e.toString()).toList();
      return (repos, cats);
    } catch (_) {
      return (const <Map<String, dynamic>>[], const <String>[]);
    }
  }

  Future<Map<String, dynamic>> addVaultRepo({
    required String url,
    String category = '',
    List<String>? assignedAgents,
  }) =>
      _postJson(
        '/v1/vault/repos',
        body: {
          'url': url,
          if (category.isNotEmpty) 'category': category,
          if (assignedAgents != null) 'assigned_agents': assignedAgents,
        },
      );

  Future<Map<String, dynamic>> setRepoAgents(String slug, List<String> agents) =>
      _putJson('/v1/vault/repos/${Uri.encodeComponent(slug)}/agents', body: {'agents': agents});

  Future<void> deleteVaultRepo(String slug) async {
    await _deleteJson('/v1/vault/repos/${Uri.encodeComponent(slug)}');
  }

  Future<Map<String, dynamic>?> fetchRepoAutoscan() async {
    try {
      return await _getJson('/v1/vault/repos/autoscan');
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> saveRepoAutoscan(Map<String, dynamic> body) =>
      _putJson('/v1/vault/repos/autoscan', body: body);

  Future<List<Map<String, dynamic>>> discoverVaultRepos({
    List<String>? categories,
    int? minStars,
    int? maxSizeMb,
    int limit = 20,
    String query = '',
  }) async {
    final d = await _postJson(
      '/v1/vault/repos/discover',
      body: {
        if (categories != null && categories.isNotEmpty) 'categories': categories,
        if (minStars != null) 'min_stars': minStars,
        if (maxSizeMb != null) 'max_size_mb': maxSizeMb,
        'limit': limit,
        if (query.trim().isNotEmpty) 'query': query.trim(),
      },
      timeout: const Duration(seconds: 45),
    );
    return ((d['candidates'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<String, dynamic>> runRepoAutoscan({
    List<String>? categories,
    int? maxNew,
    List<String>? assignedAgents,
    String query = '',
  }) =>
      _postJson(
        '/v1/vault/repos/autoscan/run',
        body: {
          if (categories != null && categories.isNotEmpty) 'categories': categories,
          if (maxNew != null) 'max_new': maxNew,
          if (assignedAgents != null) 'assigned_agents': assignedAgents,
          if (query.trim().isNotEmpty) 'query': query.trim(),
        },
        timeout: const Duration(seconds: 180),
      );

  // --- Studio Agents, Multi-Agent Groups, Connections, Routines ---

  Future<List<Map<String, dynamic>>> fetchStudioAgents() async {
    try {
      final d = await _getJson('/v1/studio/agents');
      return ((d['agents'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, Map<String, dynamic>>> fetchStudioAgentsHealth({bool force = false}) async {
    try {
      final d = await _getJson('/v1/studio/agents/health${force ? '?force=true' : ''}');
      final raw = d['health'];
      if (raw is Map) {
        return raw.map(
          (k, v) => MapEntry(k.toString(), Map<String, dynamic>.from(v as Map)),
        );
      }
      return const {};
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, dynamic>> createStudioAgent(Map<String, dynamic> body) =>
      _postJson('/v1/studio/agents', body: body);

  Future<List<Map<String, dynamic>>> fetchAgentGroups() async {
    try {
      final d = await _getJson('/v1/studio/agent-groups');
      return ((d['groups'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>> saveAgentGroup(Map<String, dynamic> body) =>
      _postJson('/v1/studio/agent-groups', body: body);

  Future<Map<String, dynamic>?> fetchAgentGroupDetail(String groupId) async {
    try {
      final d = await _getJson('/v1/studio/agent-groups/${Uri.encodeComponent(groupId)}');
      return d['group'] as Map<String, dynamic>?;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> sendAgentGroupMessage(String groupId, String text) =>
      _postJson(
        '/v1/studio/agent-groups/${Uri.encodeComponent(groupId)}/messages',
        body: {'text': text},
      );

  Future<void> stopAgentGroup(String groupId) async {
    await _postJson('/v1/studio/agent-groups/${Uri.encodeComponent(groupId)}/stop');
  }

  Future<void> retryAgentGroupMember(String groupId, String agentId) async {
    await _postJson(
      '/v1/studio/agent-groups/${Uri.encodeComponent(groupId)}/retry/${Uri.encodeComponent(agentId)}',
    );
  }

  Future<Map<String, dynamic>> fetchAgentGroupMemberLogs(String groupId, String agentId) async {
    try {
      return await _getJson(
        '/v1/studio/agent-groups/${Uri.encodeComponent(groupId)}/logs/${Uri.encodeComponent(agentId)}',
      );
    } catch (_) {
      return const {'events': []};
    }
  }

  Future<void> deleteAgentGroup(String groupId) async {
    await _deleteJson('/v1/studio/agent-groups/${Uri.encodeComponent(groupId)}');
  }

  Future<Map<String, dynamic>> importLegacyGroupRoom(String roomId) =>
      _postJson('/v1/studio/agent-groups/import-room/${Uri.encodeComponent(roomId)}');

  Future<Map<String, dynamic>> approveAgentGroupPlan(
    String groupId, {
    List<Map<String, dynamic>>? assignments,
  }) =>
      _postJson(
        '/v1/studio/agent-groups/${Uri.encodeComponent(groupId)}/plan/approve',
        body: {
          if (assignments != null) 'assignments': assignments,
        },
      );

  Future<Map<String, dynamic>> rejectAgentGroupPlan(
    String groupId, {
    String reason = '',
  }) =>
      _postJson(
        '/v1/studio/agent-groups/${Uri.encodeComponent(groupId)}/plan/reject',
        body: {'reason': reason},
      );

  Future<List<Map<String, dynamic>>> fetchStudioConnections() async {
    try {
      final d = await _getJson('/v1/studio/connections');
      return ((d['connections'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>> saveStudioConnection(Map<String, dynamic> body) =>
      _postJson('/v1/studio/connections', body: body);

  Future<List<Map<String, dynamic>>> fetchStudioRoutines() async {
    try {
      final d = await _getJson('/v1/studio/routines');
      return ((d['routines'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>> saveStudioRoutine(Map<String, dynamic> body) =>
      _postJson('/v1/studio/routines', body: body);

  Future<Map<String, dynamic>?> fetchStudioFlowSnapshot() async {
    try {
      return await _getJson('/v1/studio/flow/snapshot');
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteStudioRoutine(String routineId, {String source = 'hq'}) async {
    await _deleteJson('/v1/studio/routines/${Uri.encodeComponent(routineId)}?source=$source');
  }

  Future<AgentEngineStatus?> reconnectEngine(AgentEngineId engine) async {
    final data = await _postJson('/v1/engines/${engine.value}/reconnect');
    final raw = data['engine'];
    if (raw is Map<String, dynamic>) {
      return AgentEngineStatus.fromJson(raw);
    }
    return null;
  }

  Future<(String, List<AntigravityProfileInfo>)?> fetchAntigravityProfiles() async {
    try {
      final data = await _getJson('/v1/antigravity/profiles');
      if (data['profiles'] is! List) return null;
      final activeId = (data['active_profile_id'] ?? 'default').toString();
      final list = ((data['profiles'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AntigravityProfileInfo.fromJson)
          .toList();
      return (activeId, list);
    } on AgentGatewayException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 405) return null;
      rethrow;
    }
  }

  Future<(AntigravityProfileInfo?, String, List<AntigravityProfileInfo>)>
      createAntigravityProfile(String name) async {
    final data = await _postJson(
      '/v1/antigravity/profiles',
      body: {'name': name.trim()},
    );
    final created = data['profile'] is Map<String, dynamic>
        ? AntigravityProfileInfo.fromJson(data['profile'] as Map<String, dynamic>)
        : null;
    final activeId = (data['active_profile_id'] ?? 'default').toString();
    final list = ((data['profiles'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AntigravityProfileInfo.fromJson)
        .toList();
    return (created, activeId, list);
  }

  Future<(AgentEngineStatus?, String, List<AntigravityProfileInfo>)>
      activateAntigravityProfile(String profileId) async {
    final data = await _postJson('/v1/antigravity/profiles/$profileId/activate');
    final eng = data['engine'] is Map<String, dynamic>
        ? AgentEngineStatus.fromJson(data['engine'] as Map<String, dynamic>)
        : null;
    final activeId = (data['active_profile_id'] ?? profileId).toString();
    final list = ((data['profiles'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AntigravityProfileInfo.fromJson)
        .toList();
    return (eng, activeId, list);
  }

  Future<(AgentEngineStatus?, String, List<AntigravityProfileInfo>)>
      deleteAntigravityProfile(String profileId) async {
    final data = await _deleteJson('/v1/antigravity/profiles/$profileId');
    final eng = data['engine'] is Map<String, dynamic>
        ? AgentEngineStatus.fromJson(data['engine'] as Map<String, dynamic>)
        : null;
    final activeId = (data['active_profile_id'] ?? 'default').toString();
    final list = ((data['profiles'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AntigravityProfileInfo.fromJson)
        .toList();
    return (eng, activeId, list);
  }

  Future<AntigravityLoginFlow> startNewAntigravityLogin() async {
    final data = await _postJson(
      '/v1/antigravity/profiles/login/start',
      timeout: const Duration(seconds: 45),
    );
    return AntigravityLoginFlow.fromJson(data);
  }

  Future<(AntigravityProfileInfo?, AgentEngineStatus?, String, List<AntigravityProfileInfo>)>
      completeNewAntigravityLogin({
    required String flowId,
    required String code,
  }) async {
    final data = await _postJson(
      '/v1/antigravity/profiles/login/complete',
      body: {'flow_id': flowId, 'code': code.trim()},
      timeout: const Duration(seconds: 65),
    );
    final prof = data['profile'] is Map<String, dynamic>
        ? AntigravityProfileInfo.fromJson(data['profile'] as Map<String, dynamic>)
        : null;
    final eng = data['engine'] is Map<String, dynamic>
        ? AgentEngineStatus.fromJson(data['engine'] as Map<String, dynamic>)
        : null;
    final activeId = (data['active_profile_id'] ?? prof?.id ?? 'default').toString();
    final list = ((data['profiles'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AntigravityProfileInfo.fromJson)
        .toList();
    return (prof, eng, activeId, list);
  }

  Future<(AntigravityProfileInfo?, AgentEngineStatus?, String, List<AntigravityProfileInfo>)>
      renameAntigravityProfile(String profileId, String name) async {
    final data = await _patchJson(
      '/v1/antigravity/profiles/$profileId',
      body: {'name': name.trim()},
    );
    final prof = data['profile'] is Map<String, dynamic>
        ? AntigravityProfileInfo.fromJson(data['profile'] as Map<String, dynamic>)
        : null;
    final eng = data['engine'] is Map<String, dynamic>
        ? AgentEngineStatus.fromJson(data['engine'] as Map<String, dynamic>)
        : null;
    final activeId = (data['active_profile_id'] ?? 'default').toString();
    final list = ((data['profiles'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AntigravityProfileInfo.fromJson)
        .toList();
    return (prof, eng, activeId, list);
  }

  Future<AntigravityLoginFlow> startAntigravityLogin(String profileId) async {
    final data = await _postJson(
      '/v1/antigravity/profiles/$profileId/login/start',
      timeout: const Duration(seconds: 45),
    );
    return AntigravityLoginFlow.fromJson(data);
  }

  Future<(AgentEngineStatus?, String, List<AntigravityProfileInfo>)>
      completeAntigravityLogin({
    required String profileId,
    required String flowId,
    required String code,
  }) async {
    final data = await _postJson(
      '/v1/antigravity/profiles/$profileId/login/complete',
      body: {'flow_id': flowId, 'code': code.trim()},
      timeout: const Duration(seconds: 65),
    );
    final eng = data['engine'] is Map<String, dynamic>
        ? AgentEngineStatus.fromJson(data['engine'] as Map<String, dynamic>)
        : null;
    final activeId = (data['active_profile_id'] ?? profileId).toString();
    final list = ((data['profiles'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AntigravityProfileInfo.fromJson)
        .toList();
    return (eng, activeId, list);
  }

  Future<void> cancelAntigravityLogin(String flowId) async {
    try {
      await _postJson(
        '/v1/antigravity/profiles/login/cancel',
        body: {'flow_id': flowId},
      );
    } catch (_) {}
  }

  Future<(AgentEngineStatus?, String, List<AntigravityProfileInfo>)>
      logoutAntigravityProfile(String profileId) async {
    final data = await _postJson('/v1/antigravity/profiles/$profileId/logout');
    final eng = data['engine'] is Map<String, dynamic>
        ? AgentEngineStatus.fromJson(data['engine'] as Map<String, dynamic>)
        : null;
    final activeId = (data['active_profile_id'] ?? 'default').toString();
    final list = ((data['profiles'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AntigravityProfileInfo.fromJson)
        .toList();
    return (eng, activeId, list);
  }

  Future<List<AgentWorkspaceInfo>> fetchWorkspaces() async {
    final data = await _getJson('/v1/workspaces');
    final raw = (data['workspaces'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AgentWorkspaceInfo.fromJson)
        .toList();
  }

  Future<AgentGitStatus?> fetchGitStatus(String cwd) async {
    if (cwd.trim().isEmpty) return null;
    try {
      final data = await _getJson('/v1/workspaces/git', query: {'cwd': cwd});
      return AgentGitStatus.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  Future<List<AgentSessionSummary>> fetchSessions({
    AgentEngineId? engine,
    String? profile,
    String? cwd,
    int limit = 150,
  }) async {
    final query = <String, String>{'limit': '$limit'};
    if (engine != null) query['engine'] = engine.value;
    if (profile != null && profile.isNotEmpty) query['profile'] = profile;
    if (cwd != null && cwd.isNotEmpty) query['cwd'] = cwd;

    final data = await _getJson('/v1/sessions', query: query);
    final raw = (data['sessions'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AgentSessionSummary.fromJson)
        .toList();
  }

  Future<List<AgentSessionSummary>> syncAllSessions({String? cwd}) async {
    final query = <String, String>{};
    if (cwd != null && cwd.isNotEmpty) query['cwd'] = cwd;
    final data = await _postJson('/v1/sync', query: query);
    final raw = (data['sessions'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AgentSessionSummary.fromJson)
        .toList();
  }

  Future<void> deleteSession({
    required AgentEngineId engine,
    required String sessionId,
  }) async {
    await _deleteJson('/v1/sessions/${engine.value}/$sessionId');
  }

  Future<(AgentSessionSummary, List<AgentModelOption>)> createSession({
    required AgentEngineId engine,
    String? cwd,
    String? title,
    String? profile,
    String? model,
  }) async {
    final body = <String, dynamic>{
      'engine': engine.value,
      if (cwd != null && cwd.isNotEmpty) 'cwd': cwd,
      if (title != null && title.isNotEmpty) 'title': title,
      if (profile != null && profile.isNotEmpty) 'profile': profile,
      if (model != null && model.isNotEmpty) 'model': model,
    };
    final data = await _postJson('/v1/sessions', body: body);
    final session = AgentSessionSummary.fromJson(
      (data['session'] as Map<String, dynamic>?) ?? const {},
    );
    final models = ((data['models'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AgentModelOption.fromJson)
        .toList();
    return (session, models);
  }

  Future<(AgentSessionSummary, List<AgentModelOption>, Map<String, dynamic>)>
      handoffSession({
    required AgentEngineId sourceEngine,
    required String sourceSessionId,
    required AgentEngineId targetEngine,
    String? cwd,
    String? sourceProfile,
    String? targetProfile,
    String? targetModel,
    String reason = 'manual',
    bool autoContinue = true,
    String? initialPrompt,
  }) async {
    final body = <String, dynamic>{
      'target_engine': targetEngine.value,
      'reason': reason,
      'auto_continue': autoContinue,
      if (cwd != null && cwd.isNotEmpty) 'cwd': cwd,
      if (sourceProfile != null && sourceProfile.isNotEmpty)
        'source_profile': sourceProfile,
      if (targetProfile != null && targetProfile.isNotEmpty)
        'target_profile': targetProfile,
      if (targetModel != null && targetModel.isNotEmpty)
        'target_model': targetModel,
      if (initialPrompt != null && initialPrompt.trim().isNotEmpty)
        'initial_prompt': initialPrompt.trim(),
    };
    final data = await _postJson(
      '/v1/sessions/${sourceEngine.value}/$sourceSessionId/handoff',
      body: body,
      timeout: const Duration(seconds: 45),
    );
    final session = AgentSessionSummary.fromJson(
      (data['session'] as Map<String, dynamic>?) ?? const {},
    );
    final models = ((data['models'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AgentModelOption.fromJson)
        .toList();
    return (session, models, data);
  }

  Future<(List<Map<String, dynamic>>, List<AgentStreamEvent>, int)> fetchMessages({
    required AgentEngineId engine,
    required String sessionId,
    String? profile,
    int afterSeq = 0,
    bool includeHistory = true,
  }) async {
    final query = <String, String>{
      'after_seq': '$afterSeq',
      if (!includeHistory) 'include_history': 'false',
    };
    if (profile != null && profile.isNotEmpty) query['profile'] = profile;
    final data = await _getJson(
      '/v1/sessions/${engine.value}/$sessionId/messages',
      query: query,
    );
    final history = ((data['history'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final events = ((data['events'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AgentStreamEvent.fromJson)
        .toList();
    final latestSeq = (data['latest_seq'] as num?)?.toInt() ??
        (events.isNotEmpty ? events.last.seq : 0);
    return (history, events, latestSeq);
  }

  Future<AgentAttachment> uploadAttachment({
    required AgentEngineId engine,
    required String sessionId,
    required String filePath,
    required String filename,
    String? cwd,
  }) async {
    final query = <String, String>{};
    if (cwd != null && cwd.isNotEmpty) query['cwd'] = cwd;
    final uri = _buildUri(
      '/v1/sessions/${engine.value}/$sessionId/attachments',
      query,
    );
    final req = http.MultipartRequest('POST', uri);
    req.headers.addAll(_headers());
    req.files.add(
      await http.MultipartFile.fromPath('file', filePath, filename: filename),
    );
    try {
      final streamed = await _http.send(req).timeout(const Duration(seconds: 60));
      final resp = await http.Response.fromStream(streamed);
      final data = _decodeResponse(resp);
      final raw = (data['attachment'] as Map<String, dynamic>?) ?? const {};
      return AgentAttachment.fromJson(raw, localPathOverride: filePath);
    } on SocketException catch (e) {
      throw AgentGatewayException(_formatSocketError(e));
    } on http.ClientException catch (e) {
      throw AgentGatewayException(_formatClientError(e));
    } on TimeoutException {
      throw AgentGatewayException('Tải lên tệp $filename bị quá thời gian.');
    }
  }

  Future<void> sendPrompt({
    required AgentEngineId engine,
    required String sessionId,
    required String prompt,
    String? cwd,
    String? profile,
    String? model,
    List<AgentAttachment> attachments = const [],
  }) async {
    final query = <String, String>{};
    if (cwd != null && cwd.isNotEmpty) query['cwd'] = cwd;
    if (profile != null && profile.isNotEmpty) query['profile'] = profile;

    await _postJson(
      '/v1/sessions/${engine.value}/$sessionId/prompt',
      query: query,
      body: {
        'prompt': prompt,
        if (model != null && model.isNotEmpty) 'model': model,
        if (attachments.isNotEmpty)
          'attachments': attachments.map((a) => a.toJson()).toList(),
      },
    );
  }

  Future<void> steer({
    required AgentEngineId engine,
    required String sessionId,
    required String text,
  }) async {
    await _postJson(
      '/v1/sessions/${engine.value}/$sessionId/steer',
      body: {'text': text},
    );
  }

  Future<void> stop({
    required AgentEngineId engine,
    required String sessionId,
  }) async {
    await _postJson('/v1/sessions/${engine.value}/$sessionId/stop');
  }

  Future<List<AgentPendingApproval>> fetchApprovals() async {
    final data = await _getJson('/v1/approvals');
    final raw = (data['approvals'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AgentPendingApproval.fromJson)
        .toList();
  }

  Future<void> respondApproval({
    required String requestId,
    required String choice,
  }) async {
    await _postJson(
      '/v1/approvals/$requestId/respond',
      body: {'request_id': requestId, 'choice': choice},
    );
  }

  Future<String?> fetchApprovalMode() async {
    try {
      final data = await _getJson('/v1/settings/approval');
      final mode = data['mode']?.toString();
      return (mode != null && mode.isNotEmpty) ? mode : null;
    } catch (_) {
      return null;
    }
  }

  Future<String> setApprovalMode(String mode) async {
    try {
      final data = await _putJson(
        '/v1/settings/approval',
        body: {'mode': mode},
      );
      return (data['mode'] ?? mode).toString();
    } on AgentGatewayException catch (e) {
      // Older Gateway versions (< 1.3.0) don't expose /v1/settings/approval yet;
      // allow iOS client-side fallback cleanly.
      if (e.statusCode == 404 || e.statusCode == 405) return mode;
      rethrow;
    }
  }

  /// Fetches available expressive TTS voices from Gateway (`VieNeu-TTS v3 Turbo` + `Edge Neural`).
  Future<List<Map<String, dynamic>>> fetchTtsVoices() async {
    try {
      final data = await _getJson('/v1/tts/voices');
      final raw = data['voices'];
      if (raw is List) {
        return raw.whereType<Map<String, dynamic>>().toList();
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  /// Synthesizes expressive speech audio (MP3/WAV bytes) via Gateway `POST /v1/tts`.
  /// Returns `null` if the Gateway does not support `/v1/tts` or fails, allowing native fallback.
  Future<Uint8List?> synthesizeSpeech({
    required String text,
    String? voice,
    String locale = 'vi-VN',
    double temperature = 0.82,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    try {
      final resp = await _http
          .post(
            _buildUri('/v1/tts'),
            headers: _headers(jsonBody: true),
            body: jsonEncode(<String, dynamic>{
              'text': trimmed,
              if (voice != null && voice.trim().isNotEmpty) 'voice': voice.trim(),
              'locale': locale,
              'temperature': temperature,
            }),
          )
          .timeout(const Duration(seconds: 25));
      if (resp.statusCode >= 200 &&
          resp.statusCode < 300 &&
          resp.bodyBytes.isNotEmpty) {
        final contentType = (resp.headers['content-type'] ?? '').toLowerCase();
        if (contentType.contains('audio/') ||
            contentType.contains('application/octet-stream')) {
          return resp.bodyBytes;
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<WebSocket> connectGlobalEventsWebSocket() async {
    final base = _buildUri('/ws/events', {'token': _token});
    final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
    final wsUri = base.replace(scheme: wsScheme);
    return WebSocket.connect(
      wsUri.toString(),
      headers: _headers(),
    ).timeout(const Duration(seconds: 10));
  }

  /// Connects directly to the root Hub's `/ws/events` even when the user is
  /// currently controlling a `/relay/m/<id>` machine, keeping machines & account sync live.
  Future<WebSocket> connectHubEventsWebSocket({String? overrideHubUrl}) async {
    final hubUri = _buildHubUri('/ws/events', overrideHubUrl: overrideHubUrl)
        .replace(queryParameters: {'token': _token});
    final wsScheme = hubUri.scheme == 'https' ? 'wss' : 'ws';
    final wsUri = hubUri.replace(scheme: wsScheme);
    return WebSocket.connect(
      wsUri.toString(),
      headers: _headers(),
    ).timeout(const Duration(seconds: 10));
  }

  Future<WebSocket> connectWebSocket({
    required String sessionId,
    required int afterSeq,
  }) async {
    final base = _buildUri('/ws/sessions/$sessionId', {
      'after_seq': '$afterSeq',
      'token': _token,
    });
    final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
    final wsUri = base.replace(scheme: wsScheme);
    return WebSocket.connect(
      wsUri.toString(),
      headers: _headers(),
    ).timeout(const Duration(seconds: 12));
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, String>? query,
  }) async {
    try {
      final resp = await _http
          .get(_buildUri(path, query), headers: _headers())
          .timeout(const Duration(seconds: 20));
      return _decodeResponse(resp);
    } on SocketException catch (e) {
      throw AgentGatewayException(_formatSocketError(e));
    } on http.ClientException catch (e) {
      throw AgentGatewayException(_formatClientError(e));
    } on TimeoutException {
      throw AgentGatewayException('Yêu cầu tới $_baseUrl bị quá thời gian.');
    }
  }

  Future<Map<String, dynamic>> _postJson(
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    try {
      final resp = await _http
          .post(
            _buildUri(path, query),
            headers: _headers(jsonBody: body != null),
            body: body == null ? null : jsonEncode(body),
          )
          .timeout(timeout);
      return _decodeResponse(resp);
    } on SocketException catch (e) {
      throw AgentGatewayException(_formatSocketError(e));
    } on http.ClientException catch (e) {
      throw AgentGatewayException(_formatClientError(e));
    } on TimeoutException {
      throw AgentGatewayException('Yêu cầu tới $_baseUrl bị quá thời gian.');
    }
  }

  Future<Map<String, dynamic>> _putJson(
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    try {
      final resp = await _http
          .put(
            _buildUri(path, query),
            headers: _headers(jsonBody: body != null),
            body: body == null ? null : jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
      return _decodeResponse(resp);
    } on SocketException catch (e) {
      throw AgentGatewayException(_formatSocketError(e));
    } on http.ClientException catch (e) {
      throw AgentGatewayException(_formatClientError(e));
    } on TimeoutException {
      throw AgentGatewayException('Yêu cầu tới $_baseUrl bị quá thời gian.');
    }
  }

  Future<Map<String, dynamic>> _patchJson(
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    try {
      final resp = await _http
          .patch(
            _buildUri(path, query),
            headers: _headers(jsonBody: body != null),
            body: body == null ? null : jsonEncode(body),
          )
          .timeout(timeout);
      return _decodeResponse(resp);
    } on SocketException catch (e) {
      throw AgentGatewayException(_formatSocketError(e));
    } on http.ClientException catch (e) {
      throw AgentGatewayException(_formatClientError(e));
    } on TimeoutException {
      throw AgentGatewayException('Yêu cầu tới $_baseUrl bị quá thời gian.');
    }
  }

  Future<Map<String, dynamic>> _deleteJson(String path) async {
    try {
      final resp = await _http
          .delete(_buildUri(path), headers: _headers())
          .timeout(const Duration(seconds: 15));
      return _decodeResponse(resp);
    } on SocketException catch (e) {
      throw AgentGatewayException(_formatSocketError(e));
    } on http.ClientException catch (e) {
      throw AgentGatewayException(_formatClientError(e));
    } on TimeoutException {
      throw AgentGatewayException('Yêu cầu tới $_baseUrl bị quá thời gian.');
    }
  }

  String _formatSocketError(SocketException e) {
    final isLoopback = _baseUrl.contains('127.0.0.1') || _baseUrl.contains('localhost');
    if (isLoopback) {
      return 'Gateway cục bộ ($baseUrl) chưa chạy. Hãy khởi động Bộ cài 1-Click hoặc đổi sang https://agent.hoangquoc.click trong Cài đặt.';
    }
    return 'Không kết nối được tới $_baseUrl (${e.message}). Kiểm tra mạng hoặc Gateway máy đích.';
  }

  String _formatClientError(http.ClientException e) {
    final isLoopback = _baseUrl.contains('127.0.0.1') || _baseUrl.contains('localhost');
    if (isLoopback) {
      return 'Gateway cục bộ ($baseUrl) chưa chạy. Hãy khởi động Bộ cài 1-Click hoặc đổi sang https://agent.hoangquoc.click trong Cài đặt.';
    }
    return 'Lỗi kết nối tới $_baseUrl: ${e.message}';
  }

  Map<String, dynamic> _decodeResponse(http.Response resp) {
    if (resp.statusCode == 401) {
      throw const AgentGatewayException(
        'Token không hợp lệ hoặc đã hết hạn. Vui lòng quét lại QR Code.',
        statusCode: 401,
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final text = utf8.decode(resp.bodyBytes);
      var cleanMsg = text;
      try {
        final parsed = jsonDecode(text);
        if (parsed is Map<String, dynamic> && parsed['detail'] != null) {
          cleanMsg = parsed['detail'].toString();
        }
      } catch (_) {}
      final relayId = relayMachineIdFromUrl(_baseUrl);
      if (resp.statusCode == 503 && relayId != null && relayId.isNotEmpty) {
        throw AgentGatewayException(
          'Máy từ xa "$relayId" đang offline hoặc mất kết nối Relay. '
          'Hãy kiểm tra lại Connector trên máy đó hoặc chuyển về Hub.',
          statusCode: 503,
        );
      }
      throw AgentGatewayException(
        'Lỗi Gateway (${resp.statusCode}): $cleanMsg',
        statusCode: resp.statusCode,
      );
    }
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is Map<String, dynamic>) return decoded;
    return const {};
  }

  // =========================================================================
  // Multi-User Authentication, Cross-Device Sync & Admin User Management
  // =========================================================================

  Uri _buildHubUri(String path, {String? overrideHubUrl}) {
    final root = overrideHubUrl != null && overrideHubUrl.trim().isNotEmpty
        ? hubRootFromUrl(overrideHubUrl)
        : hubRootFromUrl(_baseUrl);
    if (root.isEmpty) {
      throw const AgentGatewayException('Chưa cấu hình URL Hub.');
    }
    final parsed = Uri.tryParse('$root$path');
    if (parsed == null || !parsed.hasScheme) {
      throw const AgentGatewayException('URL Hub không hợp lệ.');
    }
    return parsed;
  }

  Future<AgentAuthStatus?> fetchAuthStatus({String? hubUrl}) async {
    try {
      final resp = await _http
          .get(_buildHubUri('/v1/auth/status', overrideHubUrl: hubUrl))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return null;
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      if (data is Map<String, dynamic>) {
        return AgentAuthStatus.fromJson(data);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<AgentAuthSessionResult> registerAccount({
    required String hubUrl,
    required String username,
    required String password,
    String displayName = '',
    String deviceName = '',
    String platform = 'desktop',
  }) async {
    try {
      final resp = await _http
          .post(
            _buildHubUri('/v1/auth/register', overrideHubUrl: hubUrl),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': username.trim(),
              'password': password,
              'display_name': displayName.trim(),
              'device_name': deviceName.trim(),
              'platform': platform,
            }),
          )
          .timeout(const Duration(seconds: 15));
      final data = _decodeResponse(resp);
      return AgentAuthSessionResult.fromJson(data);
    } on SocketException catch (e) {
      throw AgentGatewayException(_formatSocketError(e));
    } on http.ClientException catch (e) {
      throw AgentGatewayException(_formatClientError(e));
    } on TimeoutException {
      throw const AgentGatewayException('Kết nối tới Hub bị quá thời gian.');
    }
  }

  Future<AgentAuthSessionResult> loginAccount({
    required String hubUrl,
    required String username,
    required String password,
    String deviceName = '',
    String platform = 'desktop',
  }) async {
    try {
      final resp = await _http
          .post(
            _buildHubUri('/v1/auth/login', overrideHubUrl: hubUrl),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': username.trim(),
              'password': password,
              'device_name': deviceName.trim(),
              'platform': platform,
            }),
          )
          .timeout(const Duration(seconds: 15));
      final data = _decodeResponse(resp);
      return AgentAuthSessionResult.fromJson(data);
    } on SocketException catch (e) {
      throw AgentGatewayException(_formatSocketError(e));
    } on http.ClientException catch (e) {
      throw AgentGatewayException(_formatClientError(e));
    } on TimeoutException {
      throw const AgentGatewayException('Kết nối tới Hub bị quá thời gian.');
    }
  }

  Future<({
    AgentUserAccount user,
    bool allowSelfRegister,
    AgentSyncProfile syncProfile,
    List<AgentRelayMachine> machines,
  })?> fetchAccountMe() async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final resp = await _http
            .get(_buildHubUri('/v1/auth/me'), headers: _headers())
            .timeout(const Duration(seconds: 15));
        if (resp.statusCode == 502 || resp.statusCode == 503 || resp.statusCode == 504) {
          if (attempt == 0) {
            await Future<void>.delayed(const Duration(milliseconds: 600));
            continue;
          }
          return null;
        }
        if (resp.statusCode != 200) return null;
        final data = jsonDecode(utf8.decode(resp.bodyBytes));
        if (data is! Map<String, dynamic> || data['ok'] != true) return null;
        final rawMachines = (data['machines'] as List?) ?? const [];
        return (
          user: AgentUserAccount.fromJson(
            (data['user'] as Map?)?.cast<String, dynamic>() ?? const {},
          ),
          allowSelfRegister: data['allow_self_register'] != false,
          syncProfile: AgentSyncProfile.fromJson(
            (data['sync_profile'] as Map?)?.cast<String, dynamic>() ?? const {},
          ),
          machines: rawMachines
              .whereType<Map<String, dynamic>>()
              .map(AgentRelayMachine.fromJson)
              .where((m) => m.machineId.isNotEmpty)
              .toList(),
        );
      } catch (_) {
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 600));
          continue;
        }
        return null;
      }
    }
    return null;
  }

  Future<void> logoutAccount() async {
    try {
      await _http
          .post(_buildHubUri('/v1/auth/logout'), headers: _headers())
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  Future<void> changeAccountPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final resp = await _http
        .post(
          _buildHubUri('/v1/auth/change-password'),
          headers: _headers(jsonBody: true),
          body: jsonEncode({
            'current_password': currentPassword,
            'new_password': newPassword,
          }),
        )
        .timeout(const Duration(seconds: 15));
    _decodeResponse(resp);
  }

  Future<AgentSyncProfile?> saveSyncProfile(Map<String, dynamic> updates) async {
    try {
      final resp = await _http
          .put(
            _buildHubUri('/v1/sync/profile'),
            headers: _headers(jsonBody: true),
            body: jsonEncode(updates),
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      if (data is Map<String, dynamic> && data['sync_profile'] is Map) {
        return AgentSyncProfile.fromJson(
          (data['sync_profile'] as Map).cast<String, dynamic>(),
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> pullVaultSync({String? since}) async {
    try {
      final base = _buildHubUri('/v1/vault/sync/pull');
      final uri = (since != null && since.trim().isNotEmpty)
          ? base.replace(queryParameters: {'since': since.trim()})
          : base;
      final resp = await _http
          .get(uri, headers: _headers())
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      return data is Map<String, dynamic> ? data : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> pushVaultSync(
    Map<String, dynamic> payload,
  ) async {
    try {
      final resp = await _http
          .post(
            _buildHubUri('/v1/vault/sync/push'),
            headers: _headers(jsonBody: true),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      return data is Map<String, dynamic> ? data : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<AgentRelayMachine>> deleteRelayMachine(String machineId) async {
    final mid = machineId.trim();
    final resp = await _http
        .delete(
          _buildHubUri('/v1/relay/machines/${Uri.encodeComponent(mid)}'),
          headers: _headers(),
        )
        .timeout(const Duration(seconds: 15));
    final data = _decodeResponse(resp);
    final raw = (data['machines'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AgentRelayMachine.fromJson)
        .where((m) => m.machineId.isNotEmpty)
        .toList();
  }

  Future<({bool allowSelfRegister, List<AgentUserAccount> users})>
      fetchAdminUsers() async {
    final resp = await _http
        .get(_buildHubUri('/v1/admin/users'), headers: _headers())
        .timeout(const Duration(seconds: 12));
    final data = _decodeResponse(resp);
    final raw = (data['users'] as List?) ?? const [];
    return (
      allowSelfRegister: data['allow_self_register'] != false,
      users: raw
          .whereType<Map<String, dynamic>>()
          .map(AgentUserAccount.fromJson)
          .toList(),
    );
  }

  Future<List<AgentUserAccount>> createAdminUser({
    required String username,
    required String password,
    String displayName = '',
    String role = 'user',
  }) async {
    final resp = await _http
        .post(
          _buildHubUri('/v1/admin/users'),
          headers: _headers(jsonBody: true),
          body: jsonEncode({
            'username': username.trim(),
            'password': password,
            'display_name': displayName.trim(),
            'role': role,
          }),
        )
        .timeout(const Duration(seconds: 15));
    final data = _decodeResponse(resp);
    final raw = (data['users'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AgentUserAccount.fromJson)
        .toList();
  }

  Future<List<AgentUserAccount>> updateAdminUser(
    String userId, {
    String? displayName,
    String? role,
    bool? isActive,
    String? newPassword,
  }) async {
    final payload = <String, dynamic>{
      if (displayName != null) 'display_name': displayName.trim(),
      if (role != null) 'role': role,
      if (isActive != null) 'is_active': isActive,
      if (newPassword != null && newPassword.isNotEmpty)
        'new_password': newPassword,
    };
    final resp = await _http
        .patch(
          _buildHubUri('/v1/admin/users/${Uri.encodeComponent(userId)}'),
          headers: _headers(jsonBody: true),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 15));
    final data = _decodeResponse(resp);
    final raw = (data['users'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AgentUserAccount.fromJson)
        .toList();
  }

  Future<List<AgentUserAccount>> deleteAdminUser(String userId) async {
    final resp = await _http
        .delete(
          _buildHubUri('/v1/admin/users/${Uri.encodeComponent(userId)}'),
          headers: _headers(),
        )
        .timeout(const Duration(seconds: 15));
    final data = _decodeResponse(resp);
    final raw = (data['users'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AgentUserAccount.fromJson)
        .toList();
  }

  Future<bool> setAllowSelfRegister(bool enabled) async {
    final resp = await _http
        .put(
          _buildHubUri('/v1/admin/auth-settings'),
          headers: _headers(jsonBody: true),
          body: jsonEncode({'allow_self_register': enabled}),
        )
        .timeout(const Duration(seconds: 12));
    final data = _decodeResponse(resp);
    return data['allow_self_register'] != false;
  }

  // --- Fleet Collaboration Policies & Clusters ---

  Future<AgentFleetOverview> fetchFleetOverview() async {
    final resp = await _http
        .get(_buildHubUri('/v1/fleet/overview'), headers: _headers())
        .timeout(const Duration(seconds: 15));
    return AgentFleetOverview.fromJson(_decodeResponse(resp));
  }

  Future<void> updateMachineFleetPolicy(
    String machineId, {
    String? collabMode,
    bool? allowIncoming,
    bool? allowOutgoing,
    List<String>? peerMachineIds,
    String? notes,
  }) async {
    final payload = <String, dynamic>{
      if (collabMode != null) 'collab_mode': collabMode,
      if (allowIncoming != null) 'allow_incoming': allowIncoming,
      if (allowOutgoing != null) 'allow_outgoing': allowOutgoing,
      if (peerMachineIds != null) 'peer_machine_ids': peerMachineIds,
      if (notes != null) 'notes': notes,
    };
    final resp = await _http
        .put(
          _buildHubUri('/v1/fleet/machines/${Uri.encodeComponent(machineId)}/policy'),
          headers: _headers(jsonBody: true),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 15));
    _decodeResponse(resp);
  }

  Future<AgentMachineCluster> createFleetCluster({
    required String name,
    String description = '',
    required List<String> memberMachineIds,
  }) async {
    final resp = await _http
        .post(
          _buildHubUri('/v1/fleet/clusters'),
          headers: _headers(jsonBody: true),
          body: jsonEncode({
            'name': name.trim(),
            'description': description.trim(),
            'member_machine_ids': memberMachineIds,
          }),
        )
        .timeout(const Duration(seconds: 15));
    final data = _decodeResponse(resp);
    return AgentMachineCluster.fromJson(
      (data['cluster'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  Future<AgentMachineCluster> updateFleetCluster(
    String clusterId, {
    String? name,
    String? description,
    List<String>? memberMachineIds,
  }) async {
    final payload = <String, dynamic>{
      if (name != null) 'name': name.trim(),
      if (description != null) 'description': description.trim(),
      if (memberMachineIds != null) 'member_machine_ids': memberMachineIds,
    };
    final resp = await _http
        .put(
          _buildHubUri('/v1/fleet/clusters/${Uri.encodeComponent(clusterId)}'),
          headers: _headers(jsonBody: true),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 15));
    final data = _decodeResponse(resp);
    return AgentMachineCluster.fromJson(
      (data['cluster'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  Future<void> deleteFleetCluster(String clusterId) async {
    final resp = await _http
        .delete(
          _buildHubUri('/v1/fleet/clusters/${Uri.encodeComponent(clusterId)}'),
          headers: _headers(),
        )
        .timeout(const Duration(seconds: 15));
    _decodeResponse(resp);
  }

  // --- Multi-Machine Group War Room ---

  Future<List<AgentGroupRoom>> fetchGroupRooms() async {
    final resp = await _http
        .get(_buildHubUri('/v1/groups'), headers: _headers())
        .timeout(const Duration(seconds: 15));
    final data = _decodeResponse(resp);
    return ((data['rooms'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AgentGroupRoom.fromJson)
        .where((r) => r.roomId.isNotEmpty)
        .toList();
  }

  Future<AgentGroupRoom> createGroupRoom({
    required String name,
    required List<String> memberMachineIds,
    String leadMachineId = '',
    String clusterId = '',
    String dispatchMode = 'lead_auto',
    String engine = 'antigravity',
  }) async {
    final resp = await _http
        .post(
          _buildHubUri('/v1/groups'),
          headers: _headers(jsonBody: true),
          body: jsonEncode({
            'name': name.trim(),
            'member_machine_ids': memberMachineIds,
            if (leadMachineId.isNotEmpty) 'lead_machine_id': leadMachineId,
            if (clusterId.isNotEmpty) 'cluster_id': clusterId,
            'dispatch_mode': dispatchMode,
            'engine': engine,
          }),
        )
        .timeout(const Duration(seconds: 15));
    final data = _decodeResponse(resp);
    return AgentGroupRoom.fromJson(
      (data['room'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  Future<AgentGroupRoomDetail> fetchGroupRoomDetail(String roomId) async {
    final resp = await _http
        .get(
          _buildHubUri('/v1/groups/${Uri.encodeComponent(roomId)}'),
          headers: _headers(),
        )
        .timeout(const Duration(seconds: 15));
    return AgentGroupRoomDetail.fromJson(_decodeResponse(resp));
  }

  Future<AgentGroupRoom> updateGroupRoom(
    String roomId, {
    String? name,
    List<String>? memberMachineIds,
    String? leadMachineId,
    String? dispatchMode,
    String? engine,
  }) async {
    final resp = await _http
        .put(
          _buildHubUri('/v1/groups/${Uri.encodeComponent(roomId)}'),
          headers: _headers(jsonBody: true),
          body: jsonEncode({
            if (name != null) 'name': name.trim(),
            if (memberMachineIds != null)
              'member_machine_ids': memberMachineIds,
            if (leadMachineId != null) 'lead_machine_id': leadMachineId,
            if (dispatchMode != null) 'dispatch_mode': dispatchMode,
            if (engine != null) 'engine': engine,
          }),
        )
        .timeout(const Duration(seconds: 15));
    final data = _decodeResponse(resp);
    return AgentGroupRoom.fromJson(
      (data['room'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  Future<void> deleteGroupRoom(String roomId) async {
    final resp = await _http
        .delete(
          _buildHubUri('/v1/groups/${Uri.encodeComponent(roomId)}'),
          headers: _headers(),
        )
        .timeout(const Duration(seconds: 15));
    _decodeResponse(resp);
  }

  Future<void> sendGroupMessage(String roomId, String text) async {
    final resp = await _http
        .post(
          _buildHubUri('/v1/groups/${Uri.encodeComponent(roomId)}/messages'),
          headers: _headers(jsonBody: true),
          body: jsonEncode({'text': text.trim()}),
        )
        .timeout(const Duration(seconds: 20));
    _decodeResponse(resp);
  }

  Future<void> stopGroupRoom(String roomId) async {
    final resp = await _http
        .post(
          _buildHubUri('/v1/groups/${Uri.encodeComponent(roomId)}/stop'),
          headers: _headers(),
        )
        .timeout(const Duration(seconds: 15));
    _decodeResponse(resp);
  }

  Future<Map<String, dynamic>> fetchHqAgentConfig() async {
    return _getJson('/v1/hq-agent/config');
  }

  Future<Map<String, dynamic>> saveHqAgentConfig(
    Map<String, dynamic> payload,
  ) async {
    return _putJson('/v1/hq-agent/config', body: payload);
  }

  Future<Map<String, dynamic>> importHqAgentFromHermes() async {
    return _postJson('/v1/hq-agent/import-hermes');
  }

  Future<Map<String, dynamic>> testHqAgentProvider(
    Map<String, dynamic> payload,
  ) async {
    return _postJson(
      '/v1/hq-agent/providers/test',
      body: payload,
      timeout: const Duration(seconds: 25),
    );
  }

  Future<Map<String, dynamic>> fetchHqAgentProviderModels(
    Map<String, dynamic> payload,
  ) async {
    return _postJson(
      '/v1/hq-agent/providers/models',
      body: payload,
      timeout: const Duration(seconds: 25),
    );
  }

  Future<Map<String, dynamic>> fetchHqAgentExtensions() async {
    return _getJson('/v1/hq-agent/extensions');
  }

  Future<Map<String, dynamic>> readHqAgentSkill(String slug) async {
    return _getJson('/v1/hq-agent/skills/${Uri.encodeComponent(slug)}');
  }

  Future<Map<String, dynamic>> saveHqAgentSkill(
    Map<String, dynamic> payload,
  ) async {
    return _postJson('/v1/hq-agent/skills', body: payload);
  }

  Future<Map<String, dynamic>> deleteHqAgentSkill(String slug) async {
    return _deleteJson('/v1/hq-agent/skills/${Uri.encodeComponent(slug)}');
  }

  Future<Map<String, dynamic>> saveHqAgentSoul(String content) async {
    return _putJson('/v1/hq-agent/soul', body: {'content': content});
  }

  Future<Map<String, dynamic>> upsertHqAgentMemory(
    String key,
    String value,
  ) async {
    return _postJson('/v1/hq-agent/memory', body: {'key': key, 'value': value});
  }

  Future<Map<String, dynamic>> deleteHqAgentMemory(String key) async {
    return _deleteJson('/v1/hq-agent/memory/${Uri.encodeComponent(key)}');
  }

  Future<Map<String, dynamic>> saveHqAgentPlugin(
    Map<String, dynamic> payload,
  ) async {
    return _postJson('/v1/hq-agent/plugins', body: payload);
  }

  Future<Map<String, dynamic>> deleteHqAgentPlugin(String pluginId) async {
    return _deleteJson('/v1/hq-agent/plugins/${Uri.encodeComponent(pluginId)}');
  }

  Future<Map<String, dynamic>> saveHqAgentSchedule(
    Map<String, dynamic> payload,
  ) async {
    return _postJson('/v1/hq-agent/schedules', body: payload);
  }

  Future<Map<String, dynamic>> deleteHqAgentSchedule(String jobId) async {
    return _deleteJson('/v1/hq-agent/schedules/${Uri.encodeComponent(jobId)}');
  }

  Future<Map<String, dynamic>> auditHqAgentSecurity() async {
    return _getJson('/v1/hq-agent/security/audit');
  }

  // --- AI-OS PRO Unified Engine & Upgradeable Policy API ---

  Future<Map<String, dynamic>> fetchAiosHealth() async {
    return _getJson('/v1/aios/health');
  }

  Future<Map<String, dynamic>> syncAiosMcpAll() async {
    return _postJson('/v1/aios/sync-mcp', body: const {});
  }

  Future<Map<String, dynamic>> fetchAiosPolicyPresets() async {
    return _getJson('/v1/aios/policies/presets');
  }

  Future<Map<String, dynamic>> fetchAiosEffectivePolicy({
    String projectId = '',
    String groupId = '',
  }) async {
    final qs = <String, String>{};
    if (projectId.isNotEmpty) qs['project_id'] = projectId;
    if (groupId.isNotEmpty) qs['group_id'] = groupId;
    final query = Uri(queryParameters: qs).query;
    return _getJson(
      query.isEmpty
          ? '/v1/aios/policies/effective'
          : '/v1/aios/policies/effective?$query',
    );
  }

  Future<Map<String, dynamic>> fetchAiosPolicies({
    String scope = '',
    String scopeId = '',
  }) async {
    final qs = <String, String>{};
    if (scope.isNotEmpty) qs['scope'] = scope;
    if (scopeId.isNotEmpty) qs['scope_id'] = scopeId;
    final query = Uri(queryParameters: qs).query;
    return _getJson(
      query.isEmpty ? '/v1/aios/policies' : '/v1/aios/policies?$query',
    );
  }

  Future<Map<String, dynamic>> saveAiosPolicyDraft(
    Map<String, dynamic> payload,
  ) async {
    return _postJson('/v1/aios/policies', body: payload);
  }

  Future<Map<String, dynamic>> activateAiosPolicy(
    String policyId, {
    bool confirm = true,
    String actor = 'user',
  }) async {
    return _postJson(
      '/v1/aios/policies/${Uri.encodeComponent(policyId)}/activate',
      body: {'confirm': confirm, 'actor': actor},
    );
  }

  Future<Map<String, dynamic>> rollbackAiosPolicy({
    String scope = 'global',
    String scopeId = '',
    String policyId = '',
  }) async {
    return _postJson(
      '/v1/aios/policies/rollback',
      body: {
        'scope': scope,
        'scope_id': scopeId,
        if (policyId.isNotEmpty) 'policy_id': policyId,
        'confirm': true,
        'actor': 'user',
      },
    );
  }

  Future<Map<String, dynamic>> exportAiosPolicy({
    String projectId = '',
    String groupId = '',
  }) async {
    final qs = <String, String>{};
    if (projectId.isNotEmpty) qs['project_id'] = projectId;
    if (groupId.isNotEmpty) qs['group_id'] = groupId;
    final query = Uri(queryParameters: qs).query;
    return _getJson(
      query.isEmpty
          ? '/v1/aios/policies/export'
          : '/v1/aios/policies/export?$query',
    );
  }

  Future<Map<String, dynamic>> importAiosPolicy(
    Map<String, dynamic> doc, {
    String scope = 'global',
    String scopeId = '',
    String name = '',
  }) async {
    return _postJson(
      '/v1/aios/policies/import',
      body: {
        'policy': doc,
        'scope': scope,
        'scope_id': scopeId,
        if (name.isNotEmpty) 'name': name,
        'created_by': 'user',
      },
    );
  }

  Future<Map<String, dynamic>> fetchAiosTasks({String projectId = ''}) async {
    final path = projectId.isEmpty
        ? '/v1/aios/tasks'
        : '/v1/aios/tasks?project_id=${Uri.encodeComponent(projectId)}';
    return _getJson(path);
  }

  Future<Map<String, dynamic>> createAiosTask(
    Map<String, dynamic> payload,
  ) async {
    return _postJson('/v1/aios/tasks', body: payload);
  }

  Future<Map<String, dynamic>> fetchAiosTaskDetail(String taskId) async {
    return _getJson('/v1/aios/tasks/${Uri.encodeComponent(taskId)}');
  }

  Future<Map<String, dynamic>> transitionAiosTask(
    String taskId, {
    required String toState,
    String actor = 'user',
    String reason = '',
  }) async {
    return _postJson(
      '/v1/aios/tasks/${Uri.encodeComponent(taskId)}/transition',
      body: {'to_state': toState, 'actor': actor, 'reason': reason},
    );
  }

  Future<Map<String, dynamic>> recoverAiosTasks() async {
    return _postJson('/v1/aios/tasks/recover', body: const {});
  }

  Future<Map<String, dynamic>> evaluateAiosQc(
    String taskId, {
    bool checkScope = true,
  }) async {
    return _postJson(
      '/v1/aios/tasks/${Uri.encodeComponent(taskId)}/qc',
      body: {'check_scope': checkScope},
    );
  }

  Future<Map<String, dynamic>> fetchAiosUsage({
    String projectId = '',
    int days = 7,
    String format = 'json',
  }) async {
    final qs = <String, String>{'days': '$days', 'format': format};
    if (projectId.isNotEmpty) qs['project_id'] = projectId;
    return _getJson('/v1/aios/usage?${Uri(queryParameters: qs).query}');
  }

  Future<Map<String, dynamic>> fetchAiosErrors() async {
    return _getJson('/v1/aios/errors');
  }

  Future<Map<String, dynamic>> fetchAiosDlq() async {
    return _getJson('/v1/aios/dlq');
  }

  Future<Map<String, dynamic>> fetchAiosProposals() async {
    return _getJson('/v1/aios/proposals');
  }

  Future<Map<String, dynamic>> testAiosProposal(String proposalId) async {
    return _postJson(
      '/v1/aios/proposals/${Uri.encodeComponent(proposalId)}/test',
      body: const {},
    );
  }

  Future<Map<String, dynamic>> approveAiosProposal(String proposalId) async {
    return _postJson(
      '/v1/aios/proposals/${Uri.encodeComponent(proposalId)}/approve',
      body: const {'confirm': true, 'approved_by': 'user'},
    );
  }

  Future<Map<String, dynamic>> createAiosBackup() async {
    return _postJson('/v1/aios/backups', body: const {});
  }

  // --- Freefall Voice & Screen Controller ---

  Future<Map<String, dynamic>> fetchFreefallStatus({
    bool refresh = true,
  }) async {
    return _getJson('/v1/studio/freefall/status?refresh=$refresh');
  }

  Future<Map<String, dynamic>> observeFreefall() async {
    return _postJson(
      '/v1/studio/freefall/observe',
      body: const {},
      timeout: const Duration(seconds: 25),
    );
  }

  Future<Map<String, dynamic>> setFreefallMode(String mode) async {
    return _postJson(
      '/v1/studio/freefall/mode',
      body: {'mode': mode},
      timeout: const Duration(seconds: 15),
    );
  }

  Future<Map<String, dynamic>> runFreefallTask({
    String text = '',
    List<String>? lines,
    String? mode,
    String? provider,
    String? decider,
    bool replaceActive = false,
    bool fromVoice = false,
  }) async {
    return _postJson(
      '/v1/studio/freefall/run',
      body: {
        if (text.trim().isNotEmpty) 'text': text.trim(),
        if (lines != null && lines.isNotEmpty) 'lines': lines,
        if (mode != null && mode.isNotEmpty) 'mode': mode,
        if (provider != null && provider.isNotEmpty) 'provider': provider,
        if (decider != null && decider.isNotEmpty) 'decider': decider,
        if (replaceActive) 'replace_active': true,
        if (fromVoice) 'from_voice': true,
      },
      timeout: const Duration(seconds: 35),
    );
  }

  Future<Map<String, dynamic>> fetchFreefallMemory() async {
    return _getJson('/v1/studio/freefall/memory');
  }

  Future<Map<String, dynamic>> addFreefallAppNote({
    required String app,
    required String note,
  }) async {
    return _postJson(
      '/v1/studio/freefall/memory/app-note',
      body: {'app': app, 'note': note},
      timeout: const Duration(seconds: 12),
    );
  }

  Future<Map<String, dynamic>> deleteFreefallAppNote({
    required String app,
    required int index,
  }) async {
    final qApp = Uri.encodeQueryComponent(app);
    return _deleteJson('/v1/studio/freefall/memory/app-note?app=$qApp&index=$index');
  }

  Future<Map<String, dynamic>> deleteFreefallEpisode(String episodeId) async {
    final enc = Uri.encodeComponent(episodeId);
    return _deleteJson('/v1/studio/freefall/memory/episode/$enc');
  }

  Future<Map<String, dynamic>> clearFreefallMemory({
    bool includeAppNotes = false,
  }) async {
    return _postJson(
      '/v1/studio/freefall/memory/clear',
      body: {'include_app_notes': includeAppNotes},
      timeout: const Duration(seconds: 12),
    );
  }

  Future<Map<String, dynamic>> stopFreefall({bool force = false}) async {
    return _postJson(
      '/v1/studio/freefall/stop',
      body: {'force': force},
      timeout: const Duration(seconds: 12),
    );
  }

  Future<Map<String, dynamic>> runFreefallDoctor() async {
    return _postJson(
      '/v1/studio/freefall/doctor',
      body: const {},
      timeout: const Duration(seconds: 25),
    );
  }

  Future<Map<String, dynamic>> fetchFreefallConfig() async {
    return _getJson('/v1/studio/freefall/config');
  }

  Future<Map<String, dynamic>> saveFreefallConfig(
    Map<String, dynamic> payload,
  ) async {
    return _putJson('/v1/studio/freefall/config', body: payload);
  }

  Future<Map<String, dynamic>> fetchFreefallModels({
    String baseUrl = '',
    String hqProviderId = '',
    String apiKey = '',
  }) async {
    return _postJson(
      '/v1/studio/freefall/models',
      body: {
        if (baseUrl.trim().isNotEmpty) 'base_url': baseUrl.trim(),
        if (hqProviderId.trim().isNotEmpty) 'hq_provider_id': hqProviderId.trim(),
        if (apiKey.trim().isNotEmpty) 'api_key': apiKey.trim(),
      },
      timeout: const Duration(seconds: 20),
    );
  }

  Future<Map<String, dynamic>> testFreefallProvider(
    Map<String, dynamic> payload,
  ) async {
    return _postJson(
      '/v1/studio/freefall/test-provider',
      body: payload,
      timeout: const Duration(seconds: 50),
    );
  }

  // ── Central Second Brain (Cross-Agent & Multi-Device Wiki) ─────────────

  Future<Map<String, dynamic>> fetchSecondBrainStatus() async {
    return _getJson('/v1/second-brain/status');
  }

  Future<List<Map<String, dynamic>>> fetchSecondBrainNotes({
    String kind = '',
    int limit = 150,
  }) async {
    final query = <String, String>{'limit': '$limit'};
    if (kind.trim().isNotEmpty) query['kind'] = kind.trim();
    final data = await _getJson('/v1/second-brain/notes', query: query);
    final raw = data['notes'];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<List<Map<String, dynamic>>> searchSecondBrain(
    String q, {
    String scope = '',
    int limit = 25,
  }) async {
    final query = <String, String>{
      'q': q.trim(),
      'limit': '$limit',
      if (scope.trim().isNotEmpty) 'scope': scope.trim(),
    };
    final data = await _getJson('/v1/second-brain/search', query: query);
    final raw = data['results'];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> fetchSecondBrainNote(String path) async {
    final encoded = path
        .split('/')
        .where((seg) => seg.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
    return _getJson('/v1/second-brain/notes/$encoded');
  }

  Future<Map<String, dynamic>> captureSecondBrainRaw({
    required String title,
    required String content,
    String project = '',
    String engine = 'studio',
    List<String> tags = const [],
  }) async {
    return _postJson(
      '/v1/second-brain/raw',
      body: {
        'title': title.trim(),
        'content': content.trim(),
        if (project.trim().isNotEmpty) 'project': project.trim(),
        'engine': engine,
        if (tags.isNotEmpty) 'tags': tags,
      },
      timeout: const Duration(seconds: 20),
    );
  }

  Future<Map<String, dynamic>> saveSecondBrainNote({
    required String path,
    required String content,
    String title = '',
    List<String>? tags,
  }) async {
    return _putJson(
      '/v1/second-brain/notes',
      body: {
        'path': path.trim(),
        'content': content,
        if (title.trim().isNotEmpty) 'title': title.trim(),
        if (tags != null) 'tags': tags,
      },
    );
  }

  Future<Map<String, dynamic>> syncSecondBrainNow() async {
    return _postJson(
      '/v1/second-brain/sync-now',
      body: const {},
      timeout: const Duration(seconds: 35),
    );
  }

  Future<Map<String, dynamic>> lintSecondBrain() async {
    return _postJson(
      '/v1/second-brain/lint',
      body: const {},
      timeout: const Duration(seconds: 20),
    );
  }

  Future<Map<String, dynamic>> fetchSecondBrainGithubStatus() async {
    return _getJson('/v1/second-brain/github/status');
  }

  Future<Map<String, dynamic>> saveSecondBrainGithubConfig({
    String? repo,
    String? branch,
    String? token,
    bool? autoSync,
    bool clearToken = false,
  }) async {
    return _putJson(
      '/v1/second-brain/github/config',
      body: {
        if (repo != null) 'repo': repo.trim(),
        if (branch != null) 'branch': branch.trim(),
        if (token != null && token.trim().isNotEmpty) 'token': token.trim(),
        if (autoSync != null) 'auto_sync': autoSync,
        if (clearToken) 'clear_token': true,
      },
    );
  }

  Future<Map<String, dynamic>> syncSecondBrainGithub({
    String mode = 'sync',
    String? repo,
    String? branch,
    String? token,
  }) async {
    return _postJson(
      '/v1/second-brain/github/sync',
      body: {
        'mode': mode,
        if (repo != null && repo.trim().isNotEmpty) 'repo': repo.trim(),
        if (branch != null && branch.trim().isNotEmpty) 'branch': branch.trim(),
        if (token != null && token.trim().isNotEmpty) 'token': token.trim(),
      },
      timeout: const Duration(seconds: 65),
    );
  }

  Future<Map<String, dynamic>> syncSecondBrainMcp() async {
    return _postJson(
      '/v1/second-brain/sync-mcp',
      body: const {},
      timeout: const Duration(seconds: 20),
    );
  }

  void dispose() {
    _http.close();
  }
}
