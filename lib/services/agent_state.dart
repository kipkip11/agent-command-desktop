import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/desktop_notifications.dart';
import '../core/desktop_storage.dart';
import '../core/local_gateway_discovery.dart';
import '../models/agent_models.dart';
import 'agent_gateway_client.dart';
import 'agent_local_store.dart';
import 'desktop_voice_transport.dart';

class AgentState extends ChangeNotifier {
  AgentState({
    AgentGatewayClient? client,
    DesktopTokenStorage? tokenStorage,
  })  : _client = client ?? AgentGatewayClient(baseUrl: defaultPublicUrl, token: ''),
        _localStore = AgentLocalStore(),
        _secureStorage = tokenStorage ?? DesktopTokenStorage();

  static const String defaultPublicUrl = 'https://agent.hoangquoc.click';

  /// Live compact status exposed for Hoàng Quốc Hub's App Menu Sheet (e.g. "2 chờ duyệt", "1 đang chạy").
  static final ValueNotifier<String?> liveStatusSummary = ValueNotifier<String?>(null);
  static const String _prefUrlKey = 'agent_command_base_url';
  static const String _prefHostsKey = 'agent_command_hosts_v1';
  static const String _prefActiveHostKey = 'agent_command_active_host_v1';
  static const String _prefRelayAliasesKey = 'agent_command_relay_aliases_v1';
  static const String _prefTtsVoiceKey = 'agent_command_tts_voice_v1';
  static const String _prefAccountHubUrlKey = 'agent_command_account_hub_url_v1';
  static const String _prefCachedUserKey = 'agent_command_cached_user_v1';
  static const String _prefThemeModeKey = 'agent_desktop_theme_mode_v1';
  static const String _prefSendOnEnterKey = 'agent_desktop_send_on_enter_v1';
  static const String _secureTokenKey = 'agent_command_api_token';
  static const String _secureAccountTokenKey = 'agent_command_account_session_token_v1';
  static const String _secureHostTokenPrefix = 'agent_command_host_token_';
  final DesktopTokenStorage _secureStorage;

  final AgentGatewayClient _client;
  AgentGatewayClient get client => _client;
  final AgentLocalStore _localStore;

  List<AgentHostProfile> _hosts = const [
    AgentHostProfile(
      id: 'host_default',
      name: 'Mac mini',
      url: defaultPublicUrl,
      osLabel: 'macOS',
    ),
  ];
  String _activeHostId = 'host_default';
  String _baseUrl = defaultPublicUrl;
  String _token = '';
  bool _initialized = false;
  bool _isConnected = false;
  bool _isRefreshing = false;
  bool _isRunning = false;
  String? _lastConnectionError;
  String? _activeErrorMessage;
  AgentSessionTelemetry? _activeSessionTelemetry;
  AgentTurnMetrics? _liveTurnMetrics;
  double _systemAvgTps = 0.0;
  Map<String, dynamic>? _activeMemoryState;
  final StreamController<Map<String, dynamic>> _flowEventCtrl =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _agentGroupEventCtrl =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Live operational flow events emitted by Agent Gateway over `/ws/events`.
  Stream<Map<String, dynamic>> get flowEvents => _flowEventCtrl.stream;

  /// Live Multi-Agent Group events (`agent_group.updated` / `agent_group.progress`).
  Stream<Map<String, dynamic>> get agentGroupEvents => _agentGroupEventCtrl.stream;

  AgentSessionTelemetry? get activeSessionTelemetry => _activeSessionTelemetry;
  AgentTurnMetrics? get liveTurnMetrics => _liveTurnMetrics;
  double get systemAvgTps =>
      (_activeSessionTelemetry?.systemAvgTps ?? 0.0) > 0
          ? _activeSessionTelemetry!.systemAvgTps
          : _systemAvgTps;
  Map<String, dynamic>? get activeMemoryState => _activeMemoryState;

  Future<void> refreshSessionTelemetry({AgentSessionSummary? session}) async {
    final s = session ?? _activeSession;
    if (!_isConnected) return;
    if (s == null) {
      final sysTps = await _client.fetchSystemAvgTps();
      if (!_disposed && sysTps != _systemAvgTps) {
        _systemAvgTps = sysTps;
        notifyListeners();
      }
      return;
    }
    final telemetry = await _client.fetchSessionMetrics(
      engine: s.engine,
      sessionId: s.sessionId,
      model: s.model ?? _selectedModelId,
    );
    if (_disposed) return;
    if (telemetry != null && _activeSession?.sessionId == s.sessionId) {
      _activeSessionTelemetry = telemetry;
      if (telemetry.systemAvgTps > 0) {
        _systemAvgTps = telemetry.systemAvgTps;
      }
      notifyListeners();
    }
  }

  Future<void> refreshSharedMemoryState({AgentSessionSummary? session}) async {
    final s = session ?? _activeSession;
    if (!_isConnected || s == null) return;
    final res = await _client.fetchSharedMemoryState(
      sessionId: s.sessionId,
      workspaceCwd: s.cwd,
    );
    if (_disposed || _activeSession?.sessionId != s.sessionId) return;
    _activeMemoryState = res;
    notifyListeners();
  }

  AgentUserAccount? _currentUser;
  String _accountHubUrl = '';
  String _accountSessionToken = '';
  bool _allowSelfRegister = true;
  List<AgentUserAccount> _adminUsers = const [];
  bool _isSyncingAccount = false;
  String? _lastAccountSyncAt;
  Timer? _syncPushTimer;
  DateTime? _lastResumeSyncAt;
  final Set<String> _clearedHostAliasKeys = <String>{};
  String? _syncedThemeMode;
  bool? _syncedSendOnEnter;

  String? get syncedThemeMode => _syncedThemeMode;
  bool? get syncedSendOnEnter => _syncedSendOnEnter;
  void Function(String? themeMode, bool? sendOnEnter)? onSyncPreferencesChanged;

  WebSocket? _hubWs;
  StreamSubscription<dynamic>? _hubWsSub;
  Timer? _hubPingTimer;
  Timer? _hubReconnectTimer;
  String? _hubConnectedUrl;
  int _hubReconnectAttempt = 0;
  DateTime? _hubLastInboundAt;

  List<AgentEngineStatus> _engines = [];
  List<AgentWorkspaceInfo> _workspaces = [];
  List<AgentSessionSummary> _sessions = [];
  List<AgentRelayMachine> _relayMachines = [];
  Map<String, String> _relayAliases = {};
  AgentFleetOverview? _fleetOverview;
  bool _isLoadingFleet = false;
  List<AgentGroupRoom> _groupRooms = const [];
  AgentGroupRoomDetail? _activeGroupDetail;
  bool _isLoadingGroups = false;
  AgentHostInfo? _activeHostInfo;
  final Map<AgentEngineId, AgentEngineQuota> _quotasByEngine = {};
  bool _isRefreshingQuota = false;
  bool _isReconnectingEngine = false;
  List<AntigravityProfileInfo> _antigravityProfiles = const [];
  String _activeAntigravityProfileId = 'default';
  bool _supportsAntigravityProfiles = false;
  bool _isManagingAntigravityProfile = false;
  final Map<String, List<AgentTimelineItem>> _timelineCache = {};
  final Map<String, int> _lastSeqBySession = {};
  final Map<String, AgentGitStatus> _gitByCwd = {};
  List<AgentPendingApproval> _pendingApprovals = [];
  String _approvalMode = 'auto';
  bool _isUpdatingApprovalMode = false;
  String _selectedTtsVoiceId = 'vieneu:Trúc Ly';
  final List<AgentPendingAttachment> _pendingAttachments = [];
  bool _isUploadingAttachments = false;

  AgentEngineId _selectedEngine = AgentEngineId.antigravity;
  bool _userPinnedEngine = false;
  DateTime? _lastUserEnginePickAt;
  AgentEngineId? _threadEngineFilter;
  String _selectedHermesProfile = 'default';
  AgentWorkspaceInfo? _selectedWorkspace;
  String? _selectedModelId;
  AgentSessionSummary? _activeSession;

  List<AgentTimelineItem> _timeline = [];
  int _lastSeq = 0;
  int _activeTabIndex = 0;
  String? _liveStatusMessage;

  /// Lightweight per-stream notifier coalesced every ~75ms so streaming tokens
  /// only repaint the active assistant bubble instead of the entire app tree.
  final ValueNotifier<int> streamTick = ValueNotifier<int>(0);
  /// Separate notifier for live token-rate/context metrics so `metrics.delta`
  /// never triggers full ThreadScreen / ListView rebuilds.
  final ValueNotifier<int> metricsTick = ValueNotifier<int>(0);
  Timer? _streamTickTimer;
  int _lastStreamContentFp = 0;
  Timer? _wsNotifyTimer;
  Timer? _saveDiskTimer;
  DateTime? _lastGlobalSessionsRefreshAt;

  /// FIFO prompt queue keyed by sessionId so follow-up user requests wait
  /// cleanly until the active run completes.
  final Map<String, List<QueuedPrompt>> _promptQueuesBySession = {};
  bool _queuePausedByStop = false;
  Timer? _queueDispatchTimer;

  WebSocket? _ws;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  Timer? _pollTimer;
  int _wsReconnectAttempt = 0;
  DateTime? _wsLastInboundAt;
  DateTime? _lastRunEventAt;
  bool _reconcilingRun = false;

  WebSocket? _globalWs;
  StreamSubscription<dynamic>? _globalWsSub;
  Timer? _globalPingTimer;
  Timer? _globalReconnectTimer;
  Timer? _globalSessionsDebounce;
  String? _globalConnectedUrl;
  int _globalReconnectAttempt = 0;
  DateTime? _globalLastInboundAt;

  Timer? _offlineRetryTimer;
  int _offlineRetryAttempt = 0;
  final math.Random _rng = math.Random();

  String _cachedFlatKey = '';
  List<AgentSessionSummary>? _cachedFlatSource;
  List<AgentSessionSummary> _cachedFlatSessions = const [];

  bool _disposed = false;

  List<AgentHostProfile> get hosts => _hosts;
  String get activeHostId => _activeHostId;
  AgentUserAccount? get currentUser => _currentUser;
  bool get isUserLoggedIn => _currentUser != null && _currentUser!.isUserSession;
  bool get isAccountAdmin => _currentUser?.isAdmin ?? (_isConnected && !_token.startsWith('usr_'));
  bool get allowSelfRegister => _allowSelfRegister;
  List<AgentUserAccount> get adminUsers => _adminUsers;
  bool get isSyncingAccount => _isSyncingAccount;
  String? get lastAccountSyncAt => _lastAccountSyncAt;
  AgentHostProfile? get activeHost =>
      _hosts.where((h) => h.id == _activeHostId).firstOrNull ?? _hosts.firstOrNull;
  String get baseUrl => _baseUrl;
  String get token => _token;
  bool get initialized => _initialized;
  bool get isConnected => _isConnected;
  bool get isRefreshing => _isRefreshing;
  bool get isRunning => _isRunning;
  String? get lastConnectionError => _lastConnectionError;
  String? get activeErrorMessage => _activeErrorMessage;
  List<AgentEngineStatus> get engines => _engines;
  List<AgentWorkspaceInfo> get workspaces => _workspaces;
  List<AgentSessionSummary> get sessions => _sessions;
  List<AgentRelayMachine> get relayMachines => _relayMachines;
  AgentHostInfo? get activeHostInfo => _activeHostInfo;
  Map<AgentEngineId, AgentEngineQuota> get quotasByEngine => Map.unmodifiable(_quotasByEngine);
  bool get isRefreshingQuota => _isRefreshingQuota;
  bool get isReconnectingEngine => _isReconnectingEngine;
  List<AntigravityProfileInfo> get antigravityProfiles => _antigravityProfiles;
  String get activeAntigravityProfileId => _activeAntigravityProfileId;
  bool get supportsAntigravityProfiles => _supportsAntigravityProfiles;
  bool get isManagingAntigravityProfile => _isManagingAntigravityProfile;
  AntigravityProfileInfo? get activeAntigravityProfile =>
      _antigravityProfiles.where((p) => p.id == _activeAntigravityProfileId).firstOrNull ??
      _antigravityProfiles.where((p) => p.isActive).firstOrNull ??
      _antigravityProfiles.firstOrNull;
  AgentEngineQuota? quotaFor(AgentEngineId engine) => _quotasByEngine[engine];

  String? get compactQuotaBadgeLabel {
    final q = _quotasByEngine[_selectedEngine];
    if (q == null) return null;
    if (_selectedEngine == AgentEngineId.antigravity) {
      final pct = q.lowestPercentForModel(_selectedModelId);
      if (pct != null) return '${pct.round()}%';
    } else {
      final sess = q.tokenUsage['session'];
      if (sess is Map<String, dynamic>) {
        final inp = (sess['input_tokens'] as num?)?.toInt() ?? 0;
        final outp = (sess['output_tokens'] as num?)?.toInt() ?? 0;
        final total = inp + outp;
        if (total > 0) {
          return total >= 1000 ? '${(total / 1000).toStringAsFixed(1)}k' : '${total}t';
        }
      }
    }
    return null;
  }
  List<AgentPendingApproval> get pendingApprovals => _pendingApprovals;
  String get approvalMode => _approvalMode;
  bool get isAutoApproveEnabled => _approvalMode != 'manual';
  bool get isUpdatingApprovalMode => _isUpdatingApprovalMode;
  String get selectedTtsVoiceId => _selectedTtsVoiceId;

  Future<void> selectTtsVoice(String voiceId) async {
    final cleaned = voiceId.trim();
    if (cleaned.isEmpty || cleaned == _selectedTtsVoiceId) return;
    _selectedTtsVoiceId = cleaned;
    if (!_disposed) notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefTtsVoiceKey, cleaned);
    } catch (_) {}
    _schedulePushSyncProfile();
  }

  Future<List<Map<String, dynamic>>> fetchTtsVoices() =>
      _client.fetchTtsVoices();

  Future<Uint8List?> synthesizeSpeech({
    required String text,
    String? voice,
    String locale = 'vi-VN',
  }) =>
      _client.synthesizeSpeech(
        text: text,
        voice: voice ?? _selectedTtsVoiceId,
        locale: locale,
      );
  List<AgentPendingAttachment> get pendingAttachments =>
      List.unmodifiable(_pendingAttachments);
  bool get isUploadingAttachments => _isUploadingAttachments;
  AgentEngineId get selectedEngine => _selectedEngine;
  AgentEngineId? get threadEngineFilter => _threadEngineFilter;
  String get selectedHermesProfile => _selectedHermesProfile;

  /// Human-readable phase description for Apple HIG generative-ai live feedback.
  String get liveActivityLabel {
    if (_isUploadingAttachments) return 'Đang tải tệp đính kèm lên máy chủ…';
    if (!_isRunning) return '';
    final last = _timeline.lastOrNull;
    if (last != null) {
      if (last.role == AgentTimelineRole.tool &&
          last.status != 'completed' &&
          last.status != 'error' &&
          last.status != 'failed') {
        return 'Đang chạy: ${last.title ?? "tool"}…';
      }
      if (last.role == AgentTimelineRole.assistant && last.isStreaming) {
        if (last.thought.isNotEmpty && last.content.isEmpty) {
          return 'Đang suy nghĩ…';
        }
        if (last.content.isNotEmpty) {
          return 'Đang phản hồi…';
        }
      }
    }
    if (_liveStatusMessage != null && _liveStatusMessage!.isNotEmpty) {
      return _liveStatusMessage!;
    }
    return 'Đang xử lý yêu cầu trên ${_selectedEngine.displayName}…';
  }
  AgentWorkspaceInfo? get selectedWorkspace => _selectedWorkspace;
  String? get selectedModelId => _selectedModelId;
  AgentSessionSummary? get activeSession => _activeSession;
  List<AgentTimelineItem> get timeline => _timeline;
  int get activeTabIndex => _activeTabIndex;

  List<AgentSessionSummary> sessionsFor(AgentEngineId engine) =>
      _sessions.where((s) => s.engine == engine).toList();

  AgentGitStatus? gitStatusFor(String cwd) => _gitByCwd[cwd];

  List<AgentSessionSummary> get workingShelfSessions {
    final approvalSessionIds =
        _pendingApprovals.map((a) => a.sessionId).toSet();
    return _sessions
        .where(
          (s) =>
              s.status == 'running' || approvalSessionIds.contains(s.sessionId),
        )
        .toList();
  }

  /// Prioritized list of active/recent threads shown in the quick switcher strip.
  List<AgentSessionSummary> get activeChatSwitcherSessions {
    final result = <AgentSessionSummary>[];
    final seen = <String>{};
    void addUnique(AgentSessionSummary? s) {
      if (s == null || seen.contains(s.sessionId)) return;
      seen.add(s.sessionId);
      result.add(s);
    }

    for (final s in workingShelfSessions) {
      addUnique(s);
    }
    addUnique(_activeSession);
    for (final s in _sessions.take(5)) {
      if (result.length >= 6) break;
      addUnique(s);
    }
    return result;
  }

  Future<void> loadGitStatus(String cwd) async {
    if (cwd.trim().isEmpty) return;
    final status = await _client.fetchGitStatus(cwd);
    if (status != null) {
      _gitByCwd[cwd] = status;
      if (!_disposed) notifyListeners();
    }
  }

  /// Groups sessions by project folder (`cwd`) so Project A and Project B keep separate threads.
  List<AgentProjectGroup> groupedSessions({
    String query = '',
    AgentEngineId? engineFilter,
  }) {
    final activeFilter = engineFilter ?? _threadEngineFilter;
    final q = query.trim().toLowerCase();
    final filtered = _sessions.where((s) {
      if (activeFilter != null && s.engine != activeFilter) return false;
      if (q.isEmpty) return true;
      return s.title.toLowerCase().contains(q) ||
          s.projectLabel.toLowerCase().contains(q) ||
          s.cwd.toLowerCase().contains(q) ||
          s.engine.displayName.toLowerCase().contains(q);
    }).toList();

    final map = <String, List<AgentSessionSummary>>{};
    for (final s in filtered) {
      map.putIfAbsent(s.projectKey, () => []).add(s);
    }

    final groups = <AgentProjectGroup>[];
    for (final entry in map.entries) {
      final list = entry.value;
      final first = list.first;
      groups.add(
        AgentProjectGroup(
          projectKey: entry.key,
          projectName: first.projectLabel,
          cwd: first.cwd,
          sessions: list,
        ),
      );
    }
    return groups;
  }

  /// Flat timeline-sorted session list (running first, then newest updatedAt)
  /// used by the uncluttered default Threads view.
  List<AgentSessionSummary> flatFilteredSessions({
    String query = '',
    AgentEngineId? engineFilter,
    String? projectKey,
  }) {
    final activeFilter = engineFilter ?? _threadEngineFilter;
    final q = query.trim().toLowerCase();
    final cacheKey = '${activeFilter?.value ?? ''}|${projectKey ?? ''}|$q';
    if (identical(_cachedFlatSource, _sessions) && cacheKey == _cachedFlatKey) {
      return _cachedFlatSessions;
    }
    final filtered = _sessions.where((s) {
      if (activeFilter != null && s.engine != activeFilter) return false;
      if (projectKey != null && projectKey.isNotEmpty && s.projectKey != projectKey) {
        return false;
      }
      if (q.isEmpty) return true;
      return s.title.toLowerCase().contains(q) ||
          s.projectLabel.toLowerCase().contains(q) ||
          s.cwd.toLowerCase().contains(q) ||
          s.engine.displayName.toLowerCase().contains(q);
    }).toList();

    filtered.sort((a, b) {
      final aRun = a.status == 'running' ? 0 : 1;
      final bRun = b.status == 'running' ? 0 : 1;
      if (aRun != bRun) return aRun - bRun;
      final aDt = DateTime.tryParse(a.updatedAt ?? '')?.millisecondsSinceEpoch ?? 0;
      final bDt = DateTime.tryParse(b.updatedAt ?? '')?.millisecondsSinceEpoch ?? 0;
      return bDt.compareTo(aDt);
    });
    _cachedFlatSource = _sessions;
    _cachedFlatKey = cacheKey;
    _cachedFlatSessions = filtered;
    return filtered;
  }

  void setThreadEngineFilter(AgentEngineId? engine) {
    if (_threadEngineFilter == engine) return;
    _threadEngineFilter = engine;
    notifyListeners();
  }

  Future<void> syncAllEngines() => refreshAll(useSync: true);

  AgentEngineStatus? get activeEngineStatus {
    for (final eng in _engines) {
      if (eng.id == _selectedEngine) return eng;
    }
    return null;
  }

  List<AgentModelOption> get availableModelsForSelection =>
      activeEngineStatus?.models ?? const [];

  void setTabIndex(int index) {
    if (_activeTabIndex == index) return;
    _activeTabIndex = index;
    notifyListeners();
  }

  void dismissActiveError() {
    _activeErrorMessage = null;
    notifyListeners();
  }

  bool _isHandingOff = false;
  bool get isHandingOff => _isHandingOff;

  bool get activeErrorLooksLikeQuota {
    final low = (_activeErrorMessage ?? '').toLowerCase();
    if (low.isEmpty) return false;
    return low.contains('quota') ||
        low.contains('429') ||
        low.contains('rate limit') ||
        low.contains('hết token') ||
        low.contains('hết quota') ||
        low.contains('credit balance') ||
        low.contains('out of tokens');
  }

  Future<bool> handoffActiveSession(
    AgentEngineId targetEngine, {
    String? targetProfile,
    String reason = 'manual',
    bool autoContinue = true,
    String? initialPrompt,
  }) async {
    final src = _activeSession;
    final sameTarget = src != null &&
        src.engine == targetEngine &&
        ((targetProfile ?? '').isEmpty || targetProfile == src.profile);
    if (src == null || sameTarget || _isHandingOff) {
      return false;
    }
    _isHandingOff = true;
    _activeErrorMessage = null;
    _liveStatusMessage =
        'Đang bàn giao ngữ cảnh dự án sang ${targetEngine.shortLabel}…';
    notifyListeners();
    try {
      final (newSession, models, meta) = await _client.handoffSession(
        sourceEngine: src.engine,
        sourceSessionId: src.sessionId,
        targetEngine: targetEngine,
        cwd: src.cwd.isNotEmpty ? src.cwd : _selectedWorkspace?.path,
        sourceProfile: src.profile,
        targetProfile: targetProfile ??
            (targetEngine == AgentEngineId.hermes
                ? _selectedHermesProfile
                : null),
        reason: reason,
        autoContinue: autoContinue,
        initialPrompt: initialPrompt,
      );
      if (models.isNotEmpty) {
        _engines = _engines
            .map((e) => e.id == targetEngine ? e.copyWith(models: models) : e)
            .toList();
      }
      _sessions.removeWhere((s) => s.sessionId == newSession.sessionId);
      _sessions.insert(0, newSession);
      _isHandingOff = false;
      await openSession(newSession);
      if (meta['auto_started'] == true) {
        _isRunning = true;
        _liveStatusMessage =
            '${targetEngine.shortLabel} đã nhận bàn giao và đang tiếp tục…';
        _startRunPolling(newSession);
        notifyListeners();
      }
      return true;
    } catch (e) {
      _isHandingOff = false;
      _liveStatusMessage = null;
      _activeErrorMessage =
          'Bàn giao sang ${targetEngine.shortLabel} thất bại: $e';
      notifyListeners();
      return false;
    }
  }

  void selectEngine(AgentEngineId engine) {
    final switchingFromSession =
        _activeSession != null && _activeSession!.engine != engine;
    _selectedEngine = engine;
    _userPinnedEngine = true;
    _lastUserEnginePickAt = DateTime.now();
    _selectedModelId = null;
    if (switchingFromSession) {
      _stopRunPolling();
      unawaited(_saveCurrentTimelineToDisk());
      unawaited(_disconnectStream());
      _activeSession = null;
      _timeline = [];
      _lastSeq = 0;
      _isRunning = false;
      _activeErrorMessage = null;
    }
    notifyListeners();
    _schedulePushSyncProfile();
  }

  void selectHermesProfile(String profile) {
    final switchingFromSession = _activeSession != null &&
        _activeSession!.engine == AgentEngineId.hermes &&
        (_activeSession!.profile ?? 'default') != profile;
    _selectedHermesProfile = profile;
    if (switchingFromSession) {
      _stopRunPolling();
      unawaited(_saveCurrentTimelineToDisk());
      unawaited(_disconnectStream());
      _activeSession = null;
      _timeline = [];
      _lastSeq = 0;
      _isRunning = false;
      _activeErrorMessage = null;
    }
    notifyListeners();
  }

  void selectWorkspace(AgentWorkspaceInfo? ws) {
    _selectedWorkspace = ws;
    notifyListeners();
  }

  void selectModel(String? modelId) {
    _selectedModelId = modelId;
    notifyListeners();
  }

  void addPendingAttachment(AgentPendingAttachment attachment) {
    if (_pendingAttachments.any((a) => a.localPath == attachment.localPath)) {
      return;
    }
    _pendingAttachments.add(attachment);
    notifyListeners();
  }

  void removePendingAttachment(String id) {
    _pendingAttachments.removeWhere((a) => a.id == id);
    notifyListeners();
  }

  void clearPendingAttachments() {
    if (_pendingAttachments.isEmpty) return;
    _pendingAttachments.clear();
    notifyListeners();
  }

  Future<void> init() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedMode = prefs.getString('agent_approval_mode');
      if (savedMode == 'auto' ||
          savedMode == 'auto_safe' ||
          savedMode == 'manual') {
        _approvalMode = savedMode!;
      }
      final savedVoice = prefs.getString(_prefTtsVoiceKey);
      if (savedVoice != null && savedVoice.trim().isNotEmpty) {
        _selectedTtsVoiceId = savedVoice.trim();
      }
      final rawHosts = prefs.getString(_prefHostsKey);
      if (rawHosts != null && rawHosts.isNotEmpty) {
        final decoded = jsonDecode(rawHosts);
        if (decoded is List) {
          final parsed = decoded
              .whereType<Map<String, dynamic>>()
              .map(AgentHostProfile.fromJson)
              .where((h) => h.id.isNotEmpty && h.url.isNotEmpty)
              .toList();
          if (parsed.isNotEmpty) {
            _hosts = parsed;
          }
        }
      } else {
        var migratedUrl = defaultPublicUrl;
        final savedUrl = prefs.getString(_prefUrlKey);
        if (savedUrl != null && savedUrl.trim().isNotEmpty) {
          final normalized = AgentPairingPayload.normalizeBaseUrl(savedUrl);
          final isLegacyOrLoopback = normalized.contains('agent.coudfast.com') ||
              normalized.contains('127.0.0.1') ||
              normalized.contains('localhost');
          migratedUrl = isLegacyOrLoopback ? defaultPublicUrl : normalized;
        }
        _hosts = [
          AgentHostProfile(
            id: 'host_default',
            name: 'Mac mini',
            url: migratedUrl,
            osLabel: 'macOS',
          ),
        ];
        final legacyToken = await _secureStorage.read(key: _secureTokenKey);
        if (legacyToken != null && legacyToken.trim().isNotEmpty) {
          await _secureStorage.write(
            key: '${_secureHostTokenPrefix}host_default',
            value: legacyToken.trim(),
          );
        }
        await _persistHosts();
      }

      final rawAliases = prefs.getString(_prefRelayAliasesKey);
      if (rawAliases != null && rawAliases.isNotEmpty) {
        final decoded = jsonDecode(rawAliases);
        if (decoded is Map) {
          _relayAliases = {
            for (final entry in decoded.entries)
              if (entry.key.toString().trim().isNotEmpty &&
                  entry.value != null &&
                  entry.value.toString().trim().isNotEmpty)
                entry.key.toString().trim(): entry.value.toString().trim(),
          };
        }
      }

      final savedActive = prefs.getString(_prefActiveHostKey);
      if (savedActive != null && _hosts.any((h) => h.id == savedActive)) {
        _activeHostId = savedActive;
      } else {
        _activeHostId = _hosts.first.id;
      }

      _accountHubUrl = (prefs.getString(_prefAccountHubUrlKey) ?? '').trim();
      _accountSessionToken =
          (await _secureStorage.read(key: _secureAccountTokenKey))?.trim() ?? '';
      if (_accountSessionToken.startsWith('usr_')) {
        final cachedUserRaw = prefs.getString(_prefCachedUserKey);
        if (cachedUserRaw != null && cachedUserRaw.isNotEmpty) {
          try {
            final decoded = jsonDecode(cachedUserRaw);
            if (decoded is Map<String, dynamic>) {
              _currentUser = AgentUserAccount.fromJson(decoded);
            }
          } catch (_) {}
        }
      }

      await _loadActiveHostCredentials();

      // Auto-discover local Gateway config (~/.agent-command/gateway.env) on first launch
      // when no token is saved yet, so macOS/Windows users connect seamlessly out of the box.
      if (_token.isEmpty) {
        final discovered = await LocalGatewayDiscovery.discover();
        if (discovered != null) {
          final targetUrl = discovered.preferredUrl;
          final hostName = discovered.hostName ??
              (Platform.isWindows
                  ? 'Windows PC'
                  : (Platform.isLinux ? 'Ubuntu / Linux' : 'Mac'));
          final osLabel = Platform.isWindows
              ? 'Windows'
              : (Platform.isLinux ? 'Ubuntu/Linux' : 'macOS');
          if (_hosts.length == 1 && _hosts.first.id == 'host_default') {
            _hosts = [
              AgentHostProfile(
                id: 'host_default',
                name: hostName,
                url: targetUrl,
                osLabel: osLabel,
              ),
            ];
            _activeHostId = 'host_default';
            _baseUrl = targetUrl;
            _token = discovered.token;
            await _persistHosts();
            if (_token.isNotEmpty) {
              await _secureStorage.write(
                key: '${_secureHostTokenPrefix}host_default',
                value: _token,
              );
            }
          }
        }
      }

      _sessions = await _localStore.loadSessions(_activeHostId);
    } catch (_) {}

    _client.updateCredentials(baseUrl: _baseUrl, token: _token);
    DesktopNotificationService.instance.updateGatewayCredentials(baseUrl: _baseUrl, token: _token);
    _syncDesktopVoiceCredentials();
    _initialized = true;
    notifyListeners();

    await refreshAll();
  }

  Future<void> _loadActiveHostCredentials() async {
    final host = activeHost;
    if (host == null) return;
    _baseUrl = host.url;
    final tok = await _secureStorage.read(key: '$_secureHostTokenPrefix${host.id}');
    final trimmed = tok?.trim() ?? '';
    final hostHubRoot = AgentGatewayClient.hubRootFromUrl(host.url);
    if (_accountSessionToken.startsWith('usr_') &&
        _accountHubUrl.isNotEmpty &&
        hostHubRoot == _accountHubUrl) {
      _token = _accountSessionToken;
      return;
    }
    _token = trimmed;
  }

  Future<void> _persistHosts() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefHostsKey,
      jsonEncode(_hosts.map((h) => h.toJson()).toList()),
    );
    await prefs.setString(_prefActiveHostKey, _activeHostId);
    await prefs.setString(_prefUrlKey, _baseUrl);
  }

  Future<void> _persistRelayAliases() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefRelayAliasesKey, jsonEncode(_relayAliases));
  }

  AgentHostProfile? _savedHostForRelayMachine(String machineId) {
    for (final h in _hosts) {
      if (AgentGatewayClient.relayMachineIdFromUrl(h.url) == machineId) {
        return h;
      }
    }
    return null;
  }

  /// Resolves the best display name for a Relay Hub machine, prioritizing
  /// synced/local aliases and server custom names over stale local `_hosts`.
  String displayNameForRelayMachine(AgentRelayMachine machine) {
    final alias = (_relayAliases[machine.machineId] ??
            _relayAliases['relay_${machine.machineId}'])
        ?.trim();
    if (alias != null && alias.isNotEmpty) {
      return alias;
    }
    if (machine.isCustomName && machine.name.trim().isNotEmpty) {
      return machine.name.trim();
    }
    final saved = _savedHostForRelayMachine(machine.machineId);
    if (saved != null && saved.name.trim().isNotEmpty) {
      return saved.name.trim();
    }
    return machine.name;
  }

  bool isRelayMachineCustomNamed(AgentRelayMachine machine) {
    final localAlias = (_relayAliases[machine.machineId] ??
            _relayAliases['relay_${machine.machineId}'])
        ?.trim();
    if (localAlias != null && localAlias.isNotEmpty) return true;
    if (machine.isCustomName) return true;
    final saved = _savedHostForRelayMachine(machine.machineId);
    if (saved != null && saved.isCustomName) return true;
    return false;
  }

  String originalNameForHost(AgentHostProfile host) {
    final relayId = AgentGatewayClient.relayMachineIdFromUrl(host.url);
    if (relayId != null) {
      final relay = _relayMachines.where((m) => m.machineId == relayId).firstOrNull;
      if (relay != null && relay.fallbackName.isNotEmpty) {
        return relay.fallbackName;
      }
    }
    return host.hostname.trim();
  }

  Future<void> renameHost(
    String hostId,
    String newName, {
    bool resetToOriginal = false,
    bool awaitRemote = true,
  }) async {
    final existing = _hosts.where((h) => h.id == hostId).firstOrNull;
    if (existing == null) return;

    final trimmed = resetToOriginal ? '' : newName.trim();
    if (!resetToOriginal && trimmed.isEmpty) return;

    final original = originalNameForHost(existing);
    final fallback = original.isNotEmpty
        ? original
        : (existing.id == 'host_default'
            ? 'Mac mini'
            : _deriveHostName(existing.url));
    final resolvedName = resetToOriginal ? fallback : trimmed;
    final relayId = AgentGatewayClient.relayMachineIdFromUrl(existing.url);

    _hosts = _hosts.map((h) {
      if (h.id != hostId) return h;
      return h.copyWith(
        name: resolvedName,
        isCustomName: !resetToOriginal,
      );
    }).toList();

    if (relayId != null) {
      if (resetToOriginal) {
        _relayAliases.remove(relayId);
        _clearedHostAliasKeys.add(relayId);
      } else {
        _relayAliases[relayId] = resolvedName;
        _clearedHostAliasKeys.remove(relayId);
      }
      _relayMachines = _relayMachines.map((m) {
        if (m.machineId != relayId) return m;
        return m.copyWith(
          name: resetToOriginal ? m.fallbackName : resolvedName,
          isCustomName: !resetToOriginal,
        );
      }).toList();
    } else if (hostId == 'host_hub') {
      if (resetToOriginal) {
        _relayAliases.remove('host_hub');
        _clearedHostAliasKeys.add('host_hub');
      } else {
        _relayAliases['host_hub'] = resolvedName;
        _clearedHostAliasKeys.remove('host_hub');
      }
    }

    notifyListeners();

    try {
      await _persistHosts();
      if (relayId != null || hostId == 'host_hub') {
        await _persistRelayAliases();
      }
    } catch (_) {}

    Future<void> syncRemote() async {
      var targetToken = hostId == _activeHostId ? _token : '';
      if (targetToken.isEmpty && hostId != _activeHostId) {
        try {
          final stored =
              await _secureStorage.read(key: '$_secureHostTokenPrefix$hostId');
          targetToken = stored?.trim() ?? '';
        } catch (_) {}
      }
      if (targetToken.isEmpty && relayId != null) {
        targetToken = _token;
      }
      if (targetToken.isEmpty) return;
      await _client.renameHostAtUrl(
        targetUrl: existing.url,
        token: targetToken,
        name: resetToOriginal ? '' : resolvedName,
      );
    }

    if (awaitRemote) {
      await syncRemote();
    } else {
      unawaited(syncRemote());
    }
    if (relayId != null || hostId == 'host_hub') {
      _schedulePushSyncProfile();
    }
  }

  Future<void> renameRelayMachine(
    AgentRelayMachine machine,
    String newName, {
    bool resetToOriginal = false,
    bool awaitRemote = true,
  }) async {
    final trimmed = resetToOriginal ? '' : newName.trim();
    if (!resetToOriginal && trimmed.isEmpty) return;

    final mid = machine.machineId;
    final resolvedName = resetToOriginal ? machine.fallbackName : trimmed;

    if (resetToOriginal) {
      _relayAliases.remove(mid);
      _clearedHostAliasKeys.add(mid);
    } else {
      _relayAliases[mid] = resolvedName;
      _clearedHostAliasKeys.remove(mid);
    }

    _relayMachines = _relayMachines.map((m) {
      if (m.machineId != mid) return m;
      return m.copyWith(
        name: resolvedName,
        isCustomName: !resetToOriginal,
      );
    }).toList();

    var hostsUpdated = false;
    _hosts = _hosts.map((h) {
      if (AgentGatewayClient.relayMachineIdFromUrl(h.url) != mid) return h;
      hostsUpdated = true;
      return h.copyWith(
        name: resolvedName,
        isCustomName: !resetToOriginal,
      );
    }).toList();

    notifyListeners();

    try {
      await _persistRelayAliases();
      if (hostsUpdated) {
        await _persistHosts();
      }
    } catch (_) {}

    final remoteFuture = _client.renameRelayMachine(
      machineId: mid,
      name: resetToOriginal ? '' : resolvedName,
    );
    if (awaitRemote) {
      await remoteFuture;
    } else {
      unawaited(remoteFuture);
    }
    _schedulePushSyncProfile();
  }

  void _applyRelayMachines(List<AgentRelayMachine> incoming) {
    _relayMachines = incoming;
    var hostsChanged = false;
    final hubRoot = _accountHubUrl.isNotEmpty
        ? _accountHubUrl
        : AgentGatewayClient.hubRootFromUrl(_baseUrl);

    for (final m in incoming) {
      final saved = _savedHostForRelayMachine(m.machineId);
      if (saved != null) {
        final desiredName = m.name.trim();
        if (desiredName.isNotEmpty &&
            ((m.isCustomName && saved.name != desiredName) ||
                (!saved.isCustomName && saved.name != desiredName))) {
          _hosts = _hosts.map((h) {
            if (h.id != saved.id) return h;
            return h.copyWith(name: desiredName, isCustomName: m.isCustomName);
          }).toList();
          hostsChanged = true;
        }
      } else if (_accountSessionToken.startsWith('usr_') && hubRoot.isNotEmpty) {
        final path = m.relayPath.startsWith('/') ? m.relayPath : '/${m.relayPath}';
        final newId = 'relay_${m.machineId}';
        _hosts = [
          ..._hosts,
          AgentHostProfile(
            id: newId,
            name: displayNameForRelayMachine(m),
            url: '$hubRoot$path',
            osLabel: m.os,
            hostname: m.hostname,
            isCustomName: m.isCustomName,
          ),
        ];
        unawaited(
          _secureStorage.write(
            key: '$_secureHostTokenPrefix$newId',
            value: _accountSessionToken,
          ),
        );
        hostsChanged = true;
      }
    }
    if (hostsChanged) {
      unawaited(_persistHosts());
    }
  }

  Future<void> switchHost(String hostId) async {
    if (_activeHostId == hostId && _isConnected) return;
    if (!_hosts.any((h) => h.id == hostId)) return;

    await _saveCurrentTimelineToDisk();
    await _disconnectStream();
    _activeHostId = hostId;
    _activeSession = null;
    _selectedWorkspace = null;
    _selectedModelId = null;
    _timeline = [];
    _timelineCache.clear();
    _lastSeqBySession.clear();
    _engines = [];
    _workspaces = [];
    _pendingApprovals = [];
    _quotasByEngine.clear();
    _antigravityProfiles = const [];
    _activeAntigravityProfileId = 'default';
    _supportsAntigravityProfiles = false;
    _activeHostInfo = null;
    _isRunning = false;
    _lastSeq = 0;
    _activeErrorMessage = null;

    await _loadActiveHostCredentials();
    _sessions = await _localStore.loadSessions(_activeHostId);
    _client.updateCredentials(baseUrl: _baseUrl, token: _token);
    DesktopNotificationService.instance.updateGatewayCredentials(baseUrl: _baseUrl, token: _token);
    _syncDesktopVoiceCredentials();
    await _persistHosts();
    notifyListeners();
    _schedulePushSyncProfile();

    await refreshAll();
  }

  Future<void> saveCredentials({
    required String url,
    required String token,
    String? name,
    bool createNewHost = false,
  }) async {
    final normalizedUrl = AgentPairingPayload.normalizeBaseUrl(url);
    final trimmedToken = token.trim();
    final trimmedName = name?.trim();

    final prevUrl = _baseUrl;
    final urlChanged = prevUrl != normalizedUrl;
    if (createNewHost || urlChanged) {
      _selectedWorkspace = null;
      _selectedModelId = null;
      _quotasByEngine.clear();
      _activeHostInfo = null;
    }

    if (createNewHost) {
      final newId = 'host_${DateTime.now().millisecondsSinceEpoch}';
      final hasExplicitName = trimmedName != null && trimmedName.isNotEmpty;
      final hostName = hasExplicitName
          ? trimmedName
          : _deriveHostName(normalizedUrl);
      _hosts = [
        ..._hosts,
        AgentHostProfile(
          id: newId,
          name: hostName,
          url: normalizedUrl,
          isCustomName: hasExplicitName,
        ),
      ];
      _activeHostId = newId;
      _activeSession = null;
      _timeline = [];
      _sessions = [];
      _timelineCache.clear();
      _lastSeqBySession.clear();
      _lastSeq = 0;
    } else {
      _hosts = _hosts.map((h) {
        if (h.id != _activeHostId) return h;
        final nameUpdated = trimmedName != null &&
            trimmedName.isNotEmpty &&
            trimmedName != h.name;
        return h.copyWith(
          name: (trimmedName != null && trimmedName.isNotEmpty) ? trimmedName : h.name,
          url: normalizedUrl,
          isCustomName: nameUpdated ? true : h.isCustomName,
        );
      }).toList();
      if (urlChanged) {
        _activeSession = null;
        _timeline = [];
        _timelineCache.clear();
        _lastSeqBySession.clear();
        _lastSeq = 0;
      }
    }

    _baseUrl = normalizedUrl;
    _token = trimmedToken;
    _client.updateCredentials(baseUrl: _baseUrl, token: _token);
    DesktopNotificationService.instance.updateGatewayCredentials(baseUrl: _baseUrl, token: _token);
    _syncDesktopVoiceCredentials();
    notifyListeners();

    try {
      await _persistHosts();
      if (_token.isEmpty) {
        await _secureStorage.delete(key: '$_secureHostTokenPrefix$_activeHostId');
      } else {
        await _secureStorage.write(
          key: '$_secureHostTokenPrefix$_activeHostId',
          value: _token,
        );
      }
    } catch (_) {}

    await refreshAll();
  }

  /// Probes the local machine (`~/.agent-command/gateway.env` & `127.0.0.1:8765`)
  /// and saves/connects if found. Returns a user-friendly status message.
  Future<(bool, String)> discoverAndApplyLocalGateway({
    bool preferLoopback = false,
  }) async {
    final discovered = await LocalGatewayDiscovery.discover();
    if (discovered == null) {
      return (
        false,
        'Không tìm thấy Gateway cục bộ (chưa có ~/.agent-command/gateway.env và cổng 8765 không phản hồi).',
      );
    }
    final targetUrl =
        preferLoopback ? discovered.localUrl : discovered.preferredUrl;
    final hostName = discovered.hostName ??
        (Platform.isWindows
            ? 'Windows PC (Local)'
            : (Platform.isLinux ? 'Ubuntu / Linux (Local)' : 'Mac (Local)'));
    await saveCredentials(
      url: targetUrl,
      token: discovered.token,
      name: hostName,
      createNewHost: false,
    );
    return (
      _isConnected,
      _isConnected
          ? 'Đã kết nối Gateway tại $targetUrl.'
          : 'Đã nạp cấu hình từ máy này ($targetUrl), nhưng chưa kết nối được.',
    );
  }

  Future<void> connectRelayMachine(AgentRelayMachine machine) async {
    final hubRoot = AgentGatewayClient.hubRootFromUrl(_baseUrl);
    if (hubRoot.isEmpty) return;
    final path = machine.relayPath.startsWith('/')
        ? machine.relayPath
        : '/${machine.relayPath}';
    final targetUrl = '$hubRoot$path';

    final existing = _hosts.where((h) => h.url == targetUrl).firstOrNull;
    if (existing != null) {
      await switchHost(existing.id);
      return;
    }

    await _saveCurrentTimelineToDisk();
    await _disconnectStream();
    final newId = 'relay_${machine.machineId}';
    final currentHubToken =
        _accountSessionToken.startsWith('usr_') ? _accountSessionToken : _token;

    _hosts = [
      ..._hosts,
      AgentHostProfile(
        id: newId,
        name: displayNameForRelayMachine(machine),
        url: targetUrl,
        osLabel: machine.os,
        hostname: machine.hostname,
        isCustomName: isRelayMachineCustomNamed(machine),
      ),
    ];
    _activeHostId = newId;
    _baseUrl = targetUrl;
    _token = currentHubToken;
    _activeSession = null;
    _selectedWorkspace = null;
    _selectedModelId = null;
    _timeline = [];
    _timelineCache.clear();
    _lastSeqBySession.clear();
    _engines = [];
    _workspaces = [];
    _pendingApprovals = [];
    _quotasByEngine.clear();
    _antigravityProfiles = const [];
    _activeAntigravityProfileId = 'default';
    _supportsAntigravityProfiles = false;
    _activeHostInfo = null;
    _isRunning = false;
    _lastSeq = 0;
    _activeErrorMessage = null;
    _sessions = await _localStore.loadSessions(_activeHostId);
    _client.updateCredentials(baseUrl: _baseUrl, token: _token);
    _syncDesktopVoiceCredentials();

    try {
      await _persistHosts();
      if (_token.isNotEmpty) {
        await _secureStorage.write(
          key: '$_secureHostTokenPrefix$_activeHostId',
          value: _token,
        );
      }
    } catch (_) {}

    notifyListeners();
    _schedulePushSyncProfile();
    await refreshAll();
  }

  Future<void> deleteHost(String hostId) async {
    if (_hosts.length <= 1) return;
    _hosts = _hosts.where((h) => h.id != hostId).toList();
    try {
      await _secureStorage.delete(key: '$_secureHostTokenPrefix$hostId');
    } catch (_) {}
    if (_activeHostId == hostId) {
      await switchHost(_hosts.first.id);
    } else {
      await _persistHosts();
      notifyListeners();
    }
  }

  String _deriveHostName(String url) {
    final host = Uri.tryParse(url)?.host ?? url;
    if (host.isEmpty) return 'Máy mới';
    return host.split('.').first;
  }

  Future<void> applyPairing(AgentPairingPayload payload) async {
    HapticFeedback.mediumImpact();
    final existing = _hosts.where((h) => h.url == payload.url).firstOrNull;
    if (existing != null) {
      await _disconnectStream();
      _activeHostId = existing.id;
      await saveCredentials(
        url: payload.url,
        token: payload.token,
        name: existing.isCustomName ? null : payload.name,
        createNewHost: false,
      );
      return;
    }

    final shouldOverwriteEmptyDefault =
        _hosts.length == 1 && _token.isEmpty && _hosts.first.id == 'host_default';
    await _disconnectStream();
    await saveCredentials(
      url: payload.url,
      token: payload.token,
      name: payload.name,
      createNewHost: !shouldOverwriteEmptyDefault,
    );
  }

  Future<void> refreshAll({bool useSync = false}) async {
    if (_baseUrl.isEmpty) return;
    _isRefreshing = true;
    notifyListeners();

    try {
      if (_token.isEmpty) {
        final ok = await _client.healthCheck();
        if (!ok) {
          throw const AgentGatewayException('Gateway không phản hồi /health.');
        }
        _isConnected = false;
        _lastConnectionError =
            'Gateway $_baseUrl đang online. Hãy quét QR Code hoặc dán Bearer Token để xác thực.';
        return;
      }

      AgentHostInfo? hostInfo;
      late List<AgentSessionSummary> remoteSessions;

      final boot = !useSync ? await _client.fetchBootstrap(limit: 40) : null;
      if (boot != null) {
        _engines = boot.engines;
        _workspaces = boot.workspaces;
        _pendingApprovals = boot.approvals;
        _syncLiveStatusBadge();
        hostInfo = boot.host;
        if (boot.approvalMode != null) {
          _approvalMode = boot.approvalMode!;
        }
        remoteSessions = boot.sessions;
        _applyRelayMachines(boot.relayMachines);
        for (final q in boot.quotas) {
          _quotasByEngine[q.engine] = q;
        }
        if (boot.antigravityProfiles != null) {
          _antigravityProfiles = boot.antigravityProfiles!;
          _activeAntigravityProfileId =
              boot.activeAntigravityProfileId ?? _activeAntigravityProfileId;
          _supportsAntigravityProfiles = true;
        } else {
          unawaited(refreshAntigravityProfiles());
        }
      } else {
        final ok = await _client.healthCheck();
        if (!ok) {
          throw const AgentGatewayException('Gateway không phản hồi /health.');
        }
        final results = await Future.wait<dynamic>([
          _client.fetchEngines(),
          _client.fetchWorkspaces(),
          _client.fetchApprovals(),
          _client.fetchHostInfo(),
          useSync
              ? _client.syncAllSessions().catchError((_) => _client.fetchSessions())
              : _client.fetchSessions(limit: 80),
          _client.fetchRelayMachines(),
        ]);
        _engines = results[0] as List<AgentEngineStatus>;
        _workspaces = results[1] as List<AgentWorkspaceInfo>;
        _pendingApprovals = results[2] as List<AgentPendingApproval>;
        hostInfo = results[3] as AgentHostInfo?;
        remoteSessions = results[4] as List<AgentSessionSummary>;
        _applyRelayMachines(results[5] as List<AgentRelayMachine>);
        unawaited(refreshAntigravityProfiles());
      }

      if (hostInfo != null &&
          (hostInfo.os.isNotEmpty ||
              hostInfo.hostname.isNotEmpty ||
              (hostInfo.displayName?.isNotEmpty ?? false))) {
        _activeHostInfo = hostInfo;
        if (hostInfo.approvalMode != null) {
          _approvalMode = hostInfo.approvalMode!;
        }
        final remoteDisplayName = hostInfo.displayName?.trim() ?? '';
        _hosts = _hosts.map((h) {
          if (h.id != _activeHostId) return h;
          final shouldAdoptRemoteName =
              remoteDisplayName.isNotEmpty && !h.isCustomName;
          return h.copyWith(
            name: shouldAdoptRemoteName ? remoteDisplayName : h.name,
            isCustomName: shouldAdoptRemoteName ? true : h.isCustomName,
            osLabel: hostInfo!.os.isNotEmpty ? hostInfo.os : h.osLabel,
            hostname:
                hostInfo.hostname.isNotEmpty ? hostInfo.hostname : h.hostname,
          );
        }).toList();
        unawaited(_persistHosts());
      }

      _mergeRemoteSessions(remoteSessions);
      if (!_userPinnedEngine) {
        _ensureSelectedEngineAvailable();
      }
      _selectedWorkspace ??= _workspaces.where((w) => w.hasGit).firstOrNull ??
          _workspaces.firstOrNull;
      _isConnected = true;
      _lastConnectionError = null;
      _offlineRetryAttempt = 0;
      _offlineRetryTimer?.cancel();
      _offlineRetryTimer = null;
      unawaited(_ensureGlobalSyncConnected());
      unawaited(_ensureHubSyncConnected());
      unawaited(syncAccountFromHub(applyRemotePrefs: isUserLoggedIn));

      final agyQuota = _quotasByEngine[AgentEngineId.antigravity];
      if (agyQuota == null || agyQuota.groups.isEmpty) {
        Future<void>.delayed(const Duration(seconds: 4), () {
          if (!_disposed && _isConnected) {
            unawaited(refreshQuota());
          }
        });
      }

      if (_activeSession == null && !_userPinnedEngine && _sessions.isNotEmpty) {
        final candidate = workingShelfSessions
                .where((s) => isEngineAvailable(s.engine))
                .firstOrNull ??
            _sessions.where((s) => isEngineAvailable(s.engine)).firstOrNull;
        if (candidate != null) {
          unawaited(openSession(candidate));
        }
      }
    } catch (e) {
      _isConnected = false;
      _lastConnectionError = e.toString();
      if (_token.isNotEmpty) {
        _scheduleOfflineRetry();
      }
    } finally {
      _isRefreshing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> refreshQuota({
    bool force = false,
    AgentEngineId? engine,
    String? sessionId,
  }) async {
    if (!_isConnected && _token.isEmpty) return;
    _isRefreshingQuota = true;
    if (!_disposed) notifyListeners();
    try {
      final list = await _client.fetchQuotas(
        engine: engine,
        sessionId: sessionId ?? _activeSession?.sessionId,
        profile: _selectedEngine == AgentEngineId.hermes ? _selectedHermesProfile : null,
        refresh: force,
      );
      for (final item in list) {
        _quotasByEngine[item.engine] = item;
      }
    } finally {
      _isRefreshingQuota = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> reconnectEngine(AgentEngineId engine) async {
    _isReconnectingEngine = true;
    _activeErrorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      final updated = await _client.reconnectEngine(engine);
      if (updated != null) {
        _engines = _engines.map((e) => e.id == engine ? updated : e).toList();
      }
      unawaited(refreshQuota(force: true, engine: engine));
      return true;
    } catch (e) {
      _activeErrorMessage = e.toString();
      return false;
    } finally {
      _isReconnectingEngine = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> refreshAntigravityProfiles() async {
    if (_token.isEmpty) return;
    try {
      final res = await _client.fetchAntigravityProfiles();
      if (res != null) {
        _activeAntigravityProfileId = res.$1;
        _antigravityProfiles = res.$2;
        _supportsAntigravityProfiles = true;
      } else {
        _supportsAntigravityProfiles = false;
      }
      if (!_disposed) notifyListeners();
    } catch (_) {}
  }

  Future<AntigravityProfileInfo?> createAntigravityProfile(String name) async {
    _isManagingAntigravityProfile = true;
    _activeErrorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      final (created, activeId, list) = await _client.createAntigravityProfile(name);
      _activeAntigravityProfileId = activeId;
      _antigravityProfiles = list;
      _supportsAntigravityProfiles = true;
      return created;
    } catch (e) {
      _activeErrorMessage = e.toString();
      rethrow;
    } finally {
      _isManagingAntigravityProfile = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> activateAntigravityProfile(String profileId) async {
    _isManagingAntigravityProfile = true;
    _activeErrorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      final (eng, activeId, list) =
          await _client.activateAntigravityProfile(profileId);
      _activeAntigravityProfileId = activeId;
      _antigravityProfiles = list;
      _supportsAntigravityProfiles = true;
      if (eng != null) {
        _engines = _engines
            .map((e) => e.id == AgentEngineId.antigravity ? eng : e)
            .toList();
      }
      _quotasByEngine.remove(AgentEngineId.antigravity);
      unawaited(refreshQuota(force: true, engine: AgentEngineId.antigravity));
      return true;
    } catch (e) {
      _activeErrorMessage = e.toString();
      return false;
    } finally {
      _isManagingAntigravityProfile = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> deleteAntigravityProfile(String profileId) async {
    _isManagingAntigravityProfile = true;
    _activeErrorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      final (eng, activeId, list) =
          await _client.deleteAntigravityProfile(profileId);
      _activeAntigravityProfileId = activeId;
      _antigravityProfiles = list;
      if (eng != null) {
        _engines = _engines
            .map((e) => e.id == AgentEngineId.antigravity ? eng : e)
            .toList();
      }
      unawaited(refreshQuota(force: true, engine: AgentEngineId.antigravity));
      return true;
    } catch (e) {
      _activeErrorMessage = e.toString();
      return false;
    } finally {
      _isManagingAntigravityProfile = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<AntigravityLoginFlow> startNewAntigravityLogin() async {
    _activeErrorMessage = null;
    return _client.startNewAntigravityLogin();
  }

  Future<AntigravityProfileInfo?> completeNewAntigravityLogin({
    required String flowId,
    required String code,
  }) async {
    _isManagingAntigravityProfile = true;
    _activeErrorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      final (prof, eng, activeId, list) = await _client.completeNewAntigravityLogin(
        flowId: flowId,
        code: code,
      );
      _activeAntigravityProfileId = activeId;
      _antigravityProfiles = list;
      _supportsAntigravityProfiles = true;
      if (eng != null) {
        _engines = _engines
            .map((e) => e.id == AgentEngineId.antigravity ? eng : e)
            .toList();
      }
      unawaited(refreshQuota(force: true, engine: AgentEngineId.antigravity));
      return prof;
    } catch (e) {
      _activeErrorMessage = e.toString();
      rethrow;
    } finally {
      _isManagingAntigravityProfile = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<AntigravityProfileInfo?> renameAntigravityProfile(
    String profileId,
    String name,
  ) async {
    _isManagingAntigravityProfile = true;
    _activeErrorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      final (prof, eng, activeId, list) =
          await _client.renameAntigravityProfile(profileId, name);
      _activeAntigravityProfileId = activeId;
      _antigravityProfiles = list;
      if (eng != null) {
        _engines = _engines
            .map((e) => e.id == AgentEngineId.antigravity ? eng : e)
            .toList();
      }
      return prof;
    } catch (e) {
      _activeErrorMessage = e.toString();
      rethrow;
    } finally {
      _isManagingAntigravityProfile = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<AntigravityLoginFlow> startAntigravityLogin(String profileId) async {
    _activeErrorMessage = null;
    return _client.startAntigravityLogin(profileId);
  }

  Future<bool> completeAntigravityLogin({
    required String profileId,
    required String flowId,
    required String code,
  }) async {
    _isManagingAntigravityProfile = true;
    _activeErrorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      final (eng, activeId, list) = await _client.completeAntigravityLogin(
        profileId: profileId,
        flowId: flowId,
        code: code,
      );
      _activeAntigravityProfileId = activeId;
      _antigravityProfiles = list;
      _supportsAntigravityProfiles = true;
      if (eng != null) {
        _engines = _engines
            .map((e) => e.id == AgentEngineId.antigravity ? eng : e)
            .toList();
      }
      _quotasByEngine.remove(AgentEngineId.antigravity);
      unawaited(refreshQuota(force: true, engine: AgentEngineId.antigravity));
      return true;
    } catch (e) {
      _activeErrorMessage = e.toString();
      rethrow;
    } finally {
      _isManagingAntigravityProfile = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> cancelAntigravityLogin(String flowId) async {
    await _client.cancelAntigravityLogin(flowId);
  }

  Future<bool> logoutAntigravityProfile(String profileId) async {
    _isManagingAntigravityProfile = true;
    _activeErrorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      final (eng, activeId, list) =
          await _client.logoutAntigravityProfile(profileId);
      _activeAntigravityProfileId = activeId;
      _antigravityProfiles = list;
      if (eng != null) {
        _engines = _engines
            .map((e) => e.id == AgentEngineId.antigravity ? eng : e)
            .toList();
      }
      if (profileId == activeId) {
        _quotasByEngine.remove(AgentEngineId.antigravity);
      }
      return true;
    } catch (e) {
      _activeErrorMessage = e.toString();
      return false;
    } finally {
      _isManagingAntigravityProfile = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _mergeRemoteSessions(List<AgentSessionSummary> remote) {
    final byId = <String, AgentSessionSummary>{};
    for (final s in _sessions) {
      byId[s.sessionId] = s;
    }
    for (final r in remote) {
      final local = byId[r.sessionId];
      if (local != null) {
        byId[r.sessionId] = r.copyWith(
          cwd: r.cwd.isNotEmpty ? r.cwd : local.cwd,
          title: (r.title.isNotEmpty && !r.title.startsWith(r.sessionId))
              ? r.title
              : local.title,
          lastMessagePreview: local.lastMessagePreview ?? r.lastMessagePreview,
        );
      } else {
        byId[r.sessionId] = r;
      }
    }
    final merged = byId.values.toList()
      ..sort((a, b) => (b.updatedAt ?? '').compareTo(a.updatedAt ?? ''));
    _sessions = merged.take(100).toList();
    unawaited(_localStore.saveSessions(_activeHostId, _sessions));
  }

  Future<void> loadSessions({AgentEngineId? engine}) async {
    try {
      final profile =
          engine == AgentEngineId.hermes ? _selectedHermesProfile : null;
      final list = await _client.fetchSessions(engine: engine, profile: profile);
      _mergeRemoteSessions(list);
      _lastConnectionError = null;
    } catch (e) {
      _lastConnectionError = e.toString();
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> startNewSession({
    AgentEngineId? engine,
    AgentWorkspaceInfo? workspace,
    String? title,
    String? model,
    String? hermesProfile,
  }) async {
    final targetEngine = engine ?? _selectedEngine;
    final targetWs = workspace ?? _selectedWorkspace;
    if (workspace != null) _selectedWorkspace = workspace;
    if (model != null) _selectedModelId = model;
    if (hermesProfile != null) _selectedHermesProfile = hermesProfile;
    _selectedEngine = targetEngine;
    _activeErrorMessage = null;
    notifyListeners();

    try {
      final profile =
          targetEngine == AgentEngineId.hermes ? _selectedHermesProfile : null;
      final (session, models) = await _client.createSession(
        engine: targetEngine,
        cwd: targetWs?.path,
        title: (title != null && title.trim().isNotEmpty) ? title.trim() : null,
        profile: profile,
        model: _selectedModelId,
      );
      if (models.isNotEmpty) {
        _engines = _engines
            .map((e) => e.id == targetEngine ? e.copyWith(models: models) : e)
            .toList();
      }
      final enriched = session.copyWith(
        cwd: session.cwd.isNotEmpty ? session.cwd : (targetWs?.path ?? ''),
        updatedAt: session.updatedAt ?? DateTime.now().toUtc().toIso8601String(),
      );
      _sessions = [
        enriched,
        ..._sessions.where((s) => s.sessionId != enriched.sessionId),
      ];
      unawaited(_localStore.saveSessions(_activeHostId, _sessions));

      await openSession(enriched);
    } catch (e) {
      _activeErrorMessage = e.toString();
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> openSessionById(String sessionId) async {
    final targetId = sessionId.trim();
    if (targetId.isEmpty) return;
    var match = _sessions.where((s) => s.sessionId == targetId).firstOrNull;
    if (match == null && _isConnected) {
      await refreshAll();
      match = _sessions.where((s) => s.sessionId == targetId).firstOrNull;
    }
    if (match != null) {
      await openSession(match);
      setTabIndex(1);
    }
  }

  void _syncLiveStatusBadge() {
    final approvals = _pendingApprovals.length;
    final running = _sessions.where((s) => s.status == 'running').length;
    if (approvals > 0) {
      liveStatusSummary.value = '$approvals chờ duyệt';
    } else if (running > 0) {
      liveStatusSummary.value = '$running đang chạy';
    } else {
      liveStatusSummary.value = null;
    }
  }

  void _notifyApprovalNeeded(AgentPendingApproval apr) {
    HapticFeedback.heavyImpact();
    final cmdText = apr.command.trim().isNotEmpty
        ? apr.command.trim()
        : apr.description.trim();
    final body = cmdText.isNotEmpty
        ? '${apr.engine.displayName}: ${apr.title} — ${cmdText.length > 120 ? '${cmdText.substring(0, 120)}…' : cmdText}'
        : '${apr.engine.displayName}: ${apr.title}';
    unawaited(
      DesktopNotificationService.instance.showNotification(
        eventKey: 'agent_approval_${apr.requestId}',
        title: 'AI Agent cần bạn đồng ý',
        body: body,
        subtitle: apr.engine.displayName,
        sessionId: apr.sessionId,
        isTimeSensitive: true,
      ),
    );
  }

  void _notifySessionFinished({
    required String sessionId,
    required AgentEngineId engine,
    required String stopReason,
    required String eventKey,
    String preview = '',
    String sessionTitle = '',
  }) {
    final reason = stopReason.trim().toLowerCase();
    if (reason == 'cancelled') return;
    final isEmptyTurn = reason == 'empty_turn';
    final isInterrupted = reason == 'interrupted';
    final isError = reason == 'error' || isEmptyTurn || isInterrupted;
    HapticFeedback.mediumImpact();
    final title = isEmptyTurn
        ? 'AI Agent dừng giữa chừng (${engine.displayName})'
        : (isInterrupted
            ? 'AI Agent bị gián đoạn (${engine.displayName})'
            : (isError
                ? 'AI Agent gặp lỗi (${engine.displayName})'
                : 'AI Agent đã hoàn thành (${engine.displayName})'));
    final cleanPreview = preview.trim();
    final body = cleanPreview.isNotEmpty
        ? (cleanPreview.length > 150
            ? '${cleanPreview.substring(0, 150)}…'
            : cleanPreview)
        : (isEmptyTurn
            ? 'AI dừng trước khi xuất phản hồi. Mở phiên và gửi "tiếp tục" để chạy nốt.'
            : (isInterrupted
                ? 'Gateway vừa khởi động lại trong lúc phiên đang chạy. Chạm để xem trạng thái.'
                : (sessionTitle.trim().isNotEmpty
                    ? 'Phiên "${sessionTitle.trim()}" đã làm xong. Chạm để xem kết quả.'
                    : 'Tác vụ đã hoàn tất. Chạm để xem kết quả.')));
    unawaited(
      DesktopNotificationService.instance.showNotification(
        eventKey: eventKey,
        title: title,
        body: body,
        subtitle: engine.displayName,
        sessionId: sessionId,
        isTimeSensitive: isError,
      ),
    );
  }

  Future<void> openSession(AgentSessionSummary session) async {
    _stopRunPolling();
    await _saveCurrentTimelineToDisk();
    await _disconnectStream();

    _activeSession = session;
    _selectedEngine = session.engine;
    _userPinnedEngine = false;
    if (session.profile != null && session.profile!.isNotEmpty) {
      _selectedHermesProfile = session.profile!;
    }
    if (session.cwd.isNotEmpty) {
      final matchingWs = _workspaces.where((w) => w.path == session.cwd).firstOrNull;
      if (matchingWs != null) {
        _selectedWorkspace = matchingWs;
      }
      final isAllowedCwd = _workspaces.any(
        (w) =>
            session.cwd == w.path ||
            session.cwd.startsWith('${w.path}/') ||
            session.cwd.startsWith('${w.path}\\'),
      );
      if (isAllowedCwd) {
        unawaited(loadGitStatus(session.cwd));
      }
    }

    // Load cached timeline immediately so Project A <-> Project B switch is instant
    final cached = _timelineCache[session.sessionId] ??
        await _localStore.loadTimeline(_activeHostId, session.sessionId);
    _timeline = List<AgentTimelineItem>.from(cached);
    _timelineCache[session.sessionId] = _timeline;
    final cachedSeq = _lastSeqBySession[session.sessionId] ??
        (_timeline.isNotEmpty
            ? await _localStore.loadLastSeq(_activeHostId, session.sessionId)
            : 0);
    // If local cache has only tool calls with no assistant text yet, re-fetch full history
    // from seq 0 so stale/broken caches self-heal automatically.
    final cacheHasAssistantText = _timeline.any(
      (item) =>
          item.role == AgentTimelineRole.assistant &&
          item.content.trim().isNotEmpty,
    );
    _lastSeq = (_timeline.isEmpty || !cacheHasAssistantText) ? 0 : cachedSeq;
    _isRunning = session.status == 'running';
    _liveStatusMessage = null;
    _activeErrorMessage = null;
    _liveTurnMetrics = null;
    _activeSessionTelemetry = null;
    _activeMemoryState = null;
    unawaited(refreshSessionTelemetry(session: session));
    unawaited(refreshSharedMemoryState(session: session));
    notifyListeners();

    try {
      final requestedAfterSeq = _lastSeq;
      var (history, events, latestSeq) = await _client.fetchMessages(
        engine: session.engine,
        sessionId: session.sessionId,
        profile: session.profile,
        afterSeq: requestedAfterSeq,
      );
      if (requestedAfterSeq > 0 && (latestSeq < requestedAfterSeq || (events.isEmpty && history.isEmpty && latestSeq > 0))) {
        _lastSeq = 0;
        _lastSeqBySession[session.sessionId] = 0;
        final full = await _client.fetchMessages(
          engine: session.engine,
          sessionId: session.sessionId,
          profile: session.profile,
          afterSeq: 0,
          includeHistory: true,
        );
        history = full.$1;
        events = full.$2;
        latestSeq = full.$3;
      }
      if (history.isNotEmpty && (_lastSeq == 0 || requestedAfterSeq == 0)) {
        final historyTextCount = history
            .where((m) =>
                (m['role'] == 'user' || m['role'] == 'assistant') &&
                (m['content'] ?? '').toString().trim().isNotEmpty)
            .length;
        final localTextCount = _timeline
            .where((item) =>
                (item.role == AgentTimelineRole.user ||
                    item.role == AgentTimelineRole.assistant) &&
                item.content.trim().isNotEmpty)
            .length;
        final canReplaceHistory = _timeline.isEmpty ||
            _timeline.every((item) => item.id.startsWith('hist-')) ||
            !cacheHasAssistantText ||
            historyTextCount > localTextCount ||
            (_timeline.isNotEmpty &&
                _timeline.last.role == AgentTimelineRole.tool &&
                history.last['role'] == 'assistant');
        if (canReplaceHistory) {
          _timeline
            ..clear()
            ..addAll([
              for (var i = 0; i < history.length; i++)
                AgentTimelineItem(
                  id: 'hist-$i',
                  role: switch ((history[i]['role'] ?? 'assistant').toString()) {
                    'user' => AgentTimelineRole.user,
                    'tool' => AgentTimelineRole.tool,
                    'system' => AgentTimelineRole.system,
                    _ => AgentTimelineRole.assistant,
                  },
                  title: history[i]['title']?.toString(),
                  status: history[i]['status']?.toString(),
                  content: (history[i]['content'] ?? '').toString(),
                  thought: (history[i]['thought'] ?? '').toString(),
                ),
            ]);
        }
      }
      for (final ev in events) {
        _applyEvent(ev, isReplay: true);
      }
      // Advance `_lastSeq` to `latestSeq` only when we didn't leave an unloaded gap
      // (i.e. history covered all completed turns with no extra events, or events reached latestSeq).
      if (events.isEmpty && latestSeq > _lastSeq) {
        _lastSeq = latestSeq;
        _lastSeqBySession[session.sessionId] = latestSeq;
      } else if (events.isNotEmpty && events.last.seq >= latestSeq && latestSeq > _lastSeq) {
        _lastSeq = latestSeq;
        _lastSeqBySession[session.sessionId] = latestSeq;
      }
      await _saveCurrentTimelineToDisk();
      if (session.engine != AgentEngineId.antigravity) {
        unawaited(refreshQuota(engine: session.engine, sessionId: session.sessionId));
      }
    } catch (e) {
      if (_timeline.isEmpty) {
        _activeErrorMessage = e.toString();
      }
    }
    if (_disposed || _activeSession?.sessionId != session.sessionId) return;
    notifyListeners();

    // Open WebSocket starting strictly from up-to-date `_lastSeq` so we never
    // double-replay hundreds of historical events over both HTTP and WS.
    unawaited(_connectStream(session.sessionId));
    _schedulePushSyncProfile();
    if (_isRunning && _ws == null) {
      _startRunPolling(session);
    }
  }

  Future<void> deleteSession(AgentSessionSummary session) async {
    try {
      await _client.deleteSession(
        engine: session.engine,
        sessionId: session.sessionId,
      );
    } catch (_) {}
    _sessions = _sessions.where((s) => s.sessionId != session.sessionId).toList();
    _timelineCache.remove(session.sessionId);
    _lastSeqBySession.remove(session.sessionId);
    await _localStore.saveSessions(_activeHostId, _sessions);
    await _localStore.deleteTimeline(_activeHostId, session.sessionId);

    if (_activeSession?.sessionId == session.sessionId) {
      await _disconnectStream();
      _activeSession = null;
      _timeline = [];
      _lastSeq = 0;
      _isRunning = false;
    }
    if (!_disposed) notifyListeners();
  }

  bool isEngineAvailable(AgentEngineId id) {
    if (_engines.isEmpty) return true;
    final match = _engines.where((e) => e.id == id).firstOrNull;
    return match?.available ?? false;
  }

  AgentEngineId? _pickBestAvailableEngine() {
    for (final pref in const [
      AgentEngineId.antigravity,
      AgentEngineId.harness,
      AgentEngineId.hermes,
      AgentEngineId.hq,
      AgentEngineId.muse,
    ]) {
      if (isEngineAvailable(pref)) return pref;
    }
    return null;
  }

  void _ensureSelectedEngineAvailable() {
    if (_engines.isEmpty) return;
    if (isEngineAvailable(_selectedEngine)) return;
    final fallback = _pickBestAvailableEngine();
    if (fallback != null) {
      _selectedEngine = fallback;
      _selectedModelId = null;
    }
  }

  List<QueuedPrompt> get activeQueuedPrompts {
    final sid = _activeSession?.sessionId;
    if (sid == null) return const [];
    return List.unmodifiable(_promptQueuesBySession[sid] ?? const []);
  }

  List<QueuedPrompt> queuedPromptsFor(String sessionId) =>
      List.unmodifiable(_promptQueuesBySession[sessionId] ?? const []);

  bool get isPromptQueuePaused => _queuePausedByStop;

  void removeQueuedPrompt(String id, {String? sessionId}) {
    final sid = sessionId ?? _activeSession?.sessionId;
    if (sid == null) return;
    final q = _promptQueuesBySession[sid];
    if (q == null) return;
    q.removeWhere((p) => p.id == id);
    if (q.isEmpty) _promptQueuesBySession.remove(sid);
    if (!_disposed) notifyListeners();
  }

  void clearQueuedPrompts({String? sessionId}) {
    final sid = sessionId ?? _activeSession?.sessionId;
    if (sid == null) return;
    if (_promptQueuesBySession.remove(sid) != null && !_disposed) {
      notifyListeners();
    }
  }

  void resumePromptQueue() {
    _queuePausedByStop = false;
    final sid = _activeSession?.sessionId;
    if (sid != null && !_isRunning) {
      _scheduleNextQueuedPrompt(sid);
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> sendQueuedPromptNow(String id) async {
    final sid = _activeSession?.sessionId;
    if (sid == null || _isRunning) return;
    final q = _promptQueuesBySession[sid];
    if (q == null) return;
    final idx = q.indexWhere((p) => p.id == id);
    if (idx < 0) return;
    final item = q.removeAt(idx);
    if (q.isEmpty) _promptQueuesBySession.remove(sid);
    _queuePausedByStop = false;
    notifyListeners();
    await _dispatchPromptNow(
      text: item.text,
      attachmentsToUpload: item.attachments,
      targetSession: _activeSession!,
    );
  }

  void _enqueuePrompt({
    required String sessionId,
    required String text,
    required List<AgentPendingAttachment> attachments,
  }) {
    final list = _promptQueuesBySession.putIfAbsent(sessionId, () => []);
    list.add(
      QueuedPrompt(
        id: 'q-${DateTime.now().microsecondsSinceEpoch}-${list.length}',
        sessionId: sessionId,
        text: text,
        attachments: attachments,
        createdAt: DateTime.now(),
      ),
    );
  }

  void _scheduleNextQueuedPrompt(String sessionId) {
    if (_disposed || _queuePausedByStop) return;
    final q = _promptQueuesBySession[sessionId];
    if (q == null || q.isEmpty) return;
    _queueDispatchTimer?.cancel();
    _queueDispatchTimer = Timer(const Duration(milliseconds: 350), () {
      if (_disposed || _queuePausedByStop || _isRunning) return;
      if (_activeSession?.sessionId != sessionId) return;
      final curQ = _promptQueuesBySession[sessionId];
      if (curQ == null || curQ.isEmpty) return;
      final next = curQ.removeAt(0);
      if (curQ.isEmpty) _promptQueuesBySession.remove(sessionId);
      notifyListeners();
      unawaited(
        _dispatchPromptNow(
          text: next.text,
          attachmentsToUpload: next.attachments,
          targetSession: _activeSession!,
        ),
      );
    });
  }

  Future<void> sendPrompt(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty && _pendingAttachments.isEmpty) return;
    _activeErrorMessage = null;
    _queuePausedByStop = false;

    if (!_isConnected) {
      await refreshAll();
      if (!_isConnected) {
        _activeErrorMessage = _lastConnectionError ??
            'Chưa kết nối tới ${activeHost?.name ?? _baseUrl}. Kiểm tra Gateway hoặc tab Máy chủ.';
        if (!_disposed) notifyListeners();
        return;
      }
    }

    // Respect the user's explicit engine choice! Never silently jump back to Antigravity
    // when the user selected Hermes or DeepSeek Harness — surface a clear actionable error instead.
    if (_engines.isNotEmpty && !isEngineAvailable(_selectedEngine)) {
      if (_userPinnedEngine) {
        final st = _engines.where((e) => e.id == _selectedEngine).firstOrNull;
        final reason = (st?.details ?? '').trim();
        _activeErrorMessage =
            '${_selectedEngine.displayName} hiện chưa sẵn sàng trên máy ${activeHost?.name ?? 'này'}'
            '${reason.isNotEmpty ? ' ($reason)' : ''}. Hãy bấm "Kết nối lại" trong mục chọn Engine hoặc cập nhật HQ Node Link trên máy đích.';
        if (!_disposed) notifyListeners();
        return;
      }
      final fallback = _pickBestAvailableEngine();
      if (fallback == null) {
        _activeErrorMessage =
            'Máy ${activeHost?.name ?? ''} chưa có AI Engine nào sẵn sàng (Antigravity / Hermes / Harness đều đang offline).';
        if (!_disposed) notifyListeners();
        return;
      }
      _selectedEngine = fallback;
      _selectedModelId = null;
    }

    if (_activeSession == null ||
        _activeSession!.engine != _selectedEngine ||
        (_engines.isNotEmpty && !isEngineAvailable(_activeSession!.engine))) {
      await startNewSession(engine: _selectedEngine);
    }
    final session = _activeSession;
    if (session == null) {
      _activeErrorMessage ??=
          'Không tạo được phiên làm việc mới trên ${_selectedEngine.displayName}.';
      if (!_disposed) notifyListeners();
      return;
    }

    HapticFeedback.lightImpact();

    // FIFO Queue: if agent is currently executing, queue follow-up requests
    // instead of hitting AcpSessionBusyError or interrupting the active task.
    if (_isRunning) {
      final snapAtt = List<AgentPendingAttachment>.from(_pendingAttachments);
      _pendingAttachments.clear();
      _enqueuePrompt(
        sessionId: session.sessionId,
        text: text,
        attachments: snapAtt,
      );
      if (!_disposed) notifyListeners();
      return;
    }

    final snapAtt = List<AgentPendingAttachment>.from(_pendingAttachments);
    _pendingAttachments.clear();
    await _dispatchPromptNow(
      text: text,
      attachmentsToUpload: snapAtt,
      targetSession: session,
    );
  }

  Future<void> _dispatchPromptNow({
    required String text,
    required List<AgentPendingAttachment> attachmentsToUpload,
    required AgentSessionSummary targetSession,
  }) async {
    final session = targetSession;
    String? rawCwd = session.cwd.isNotEmpty ? session.cwd : _selectedWorkspace?.path;
    final hostOs = (activeHost?.osLabel ?? _activeHostInfo?.os ?? '').toLowerCase();
    if (rawCwd != null && rawCwd.isNotEmpty) {
      final isWindowsHost = hostOs.contains('win');
      final looksPosixMac = rawCwd.startsWith('/Users/') || rawCwd.startsWith('/home/');
      final looksWinPath = rawCwd.length >= 2 && rawCwd[1] == ':';
      if ((isWindowsHost && looksPosixMac) || (!isWindowsHost && hostOs.isNotEmpty && looksWinPath)) {
        rawCwd = _selectedWorkspace?.path;
      }
    }
    final targetCwd = rawCwd;
    final uploaded = <AgentAttachment>[];
    if (attachmentsToUpload.isNotEmpty) {
      _isUploadingAttachments = true;
      notifyListeners();
      try {
        for (final item in attachmentsToUpload) {
          final att = await _client.uploadAttachment(
            engine: session.engine,
            sessionId: session.sessionId,
            filePath: item.localPath,
            filename: item.filename,
            cwd: targetCwd,
          );
          uploaded.add(att);
        }
      } catch (e) {
        _isUploadingAttachments = false;
        _activeErrorMessage = 'Lỗi tải tệp lên: $e';
        if (!_disposed) notifyListeners();
        return;
      }
      _isUploadingAttachments = false;
    }

    final displayText = text.isNotEmpty
        ? text
        : 'Đã gửi ${uploaded.length} tệp đính kèm';

    _timeline.add(
      AgentTimelineItem(
        id: 'local-user-${DateTime.now().microsecondsSinceEpoch}',
        role: AgentTimelineRole.user,
        content: displayText,
        attachments: uploaded,
      ),
    );
    _isRunning = true;
    _liveStatusMessage = 'Đang gửi yêu cầu…';
    _updateSessionMeta(
      session.sessionId,
      preview: displayText,
      status: 'running',
    );
    notifyListeners();

    try {
      await _client.sendPrompt(
        engine: session.engine,
        sessionId: session.sessionId,
        prompt: text,
        cwd: targetCwd,
        profile: session.profile ??
            (session.engine == AgentEngineId.hermes
                ? _selectedHermesProfile
                : null),
        model: _selectedModelId,
        attachments: uploaded,
      );
      unawaited(_saveCurrentTimelineToDisk());
      _startRunPolling(session);
      if (_ws == null) {
        unawaited(_connectStream(session.sessionId));
      }
    } catch (e) {
      _isRunning = false;
      _stopRunPolling();
      _updateSessionMeta(session.sessionId, status: 'idle');
      _activeErrorMessage = e.toString();
    }
    if (!_disposed) notifyListeners();
  }

  void _updateSessionMeta(
    String sessionId, {
    String? preview,
    String? status,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _sessions = _sessions.map((s) {
      if (s.sessionId != sessionId) return s;
      return s.copyWith(
        lastMessagePreview: preview ?? s.lastMessagePreview,
        status: status ?? s.status,
        updatedAt: now,
      );
    }).toList()
      ..sort((a, b) => (b.updatedAt ?? '').compareTo(a.updatedAt ?? ''));

    if (_activeSession?.sessionId == sessionId) {
      _activeSession = _sessions.where((s) => s.sessionId == sessionId).firstOrNull;
    }
    unawaited(_localStore.saveSessions(_activeHostId, _sessions));
  }

  Future<void> _saveCurrentTimelineToDisk() async {
    final sid = _activeSession?.sessionId;
    if (sid == null) return;
    _timelineCache[sid] = List<AgentTimelineItem>.from(_timeline);
    _lastSeqBySession[sid] = _lastSeq;
    await _localStore.saveTimeline(_activeHostId, sid, _timeline);
    await _localStore.saveLastSeq(_activeHostId, sid, _lastSeq);
  }

  Future<void> stopActiveRun() async {
    final session = _activeSession;
    if (session == null) return;
    _queuePausedByStop = true;
    _queueDispatchTimer?.cancel();
    _queueDispatchTimer = null;
    try {
      await _client.stop(
        engine: session.engine,
        sessionId: session.sessionId,
      );
    } catch (e) {
      _activeErrorMessage = e.toString();
    } finally {
      _isRunning = false;
      _liveStatusMessage = null;
      _stopRunPolling();
      if (_timeline.isNotEmpty &&
          _timeline.last.role == AgentTimelineRole.assistant) {
        _timeline.last.isStreaming = false;
      }
      _updateSessionMeta(session.sessionId, status: 'idle');
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        if (!_disposed && _activeSession?.sessionId == session.sessionId) {
          unawaited(_refreshActiveSessionDelta());
        }
      });
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> refreshApprovals() async {
    try {
      _pendingApprovals = await _client.fetchApprovals();
    } catch (e) {
      _lastConnectionError = e.toString();
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> setApprovalMode(String mode) async {
    if (mode != 'auto' && mode != 'auto_safe' && mode != 'manual') return;
    _approvalMode = mode;
    _isUpdatingApprovalMode = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('agent_approval_mode', mode);
      if (_isConnected && _token.isNotEmpty) {
        final confirmed = await _client.setApprovalMode(mode);
        _approvalMode = confirmed;
        if (_approvalMode == 'auto' && _pendingApprovals.isNotEmpty) {
          final toResolve = List<AgentPendingApproval>.from(_pendingApprovals);
          for (final item in toResolve) {
            await respondApproval(item, 'always');
          }
        } else {
          await refreshApprovals();
        }
      }
    } catch (e) {
      _activeErrorMessage = e.toString();
    } finally {
      _isUpdatingApprovalMode = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> respondApproval(
    AgentPendingApproval approval,
    String choice,
  ) async {
    // Optimistically remove card immediately so stale taps can never lock the UI.
    _pendingApprovals = _pendingApprovals
        .where((a) => a.requestId != approval.requestId)
        .toList();
    if (!_disposed) notifyListeners();

    try {
      await _client.respondApproval(
        requestId: approval.requestId,
        choice: choice,
      );
      HapticFeedback.mediumImpact();
    } on AgentGatewayException catch (e) {
      final msgLower = e.message.toLowerCase();
      final isStale = e.statusCode == 404 ||
          e.statusCode == 409 ||
          msgLower.contains('not found') ||
          msgLower.contains('already resolved') ||
          msgLower.contains('no longer active');
      if (isStale) {
        // Already resolved or expired on Gateway — do not show noisy 404 error banner.
        unawaited(refreshApprovals());
      } else {
        _activeErrorMessage = e.toString();
      }
    } catch (e) {
      _activeErrorMessage = e.toString();
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _connectStream(String sessionId, {bool isReconnect = false}) async {
    await _disconnectStream();
    try {
      final ws = await _client.connectWebSocket(
        sessionId: sessionId,
        afterSeq: _lastSeq,
      );
      if (_disposed || _activeSession?.sessionId != sessionId) {
        await ws.close();
        return;
      }
      _ws = ws;
      _wsReconnectAttempt = 0;
      _wsLastInboundAt = DateTime.now();
      _lastRunEventAt = DateTime.now();
      // Stop HTTP fallback polling once live WebSocket stream is active (eliminates after_seq=0 spam).
      _stopRunPolling();
      if (isReconnect) {
        if (_liveStatusMessage?.contains('kết nối lại Gateway') ?? false) {
          _liveStatusMessage = null;
          if (!_disposed) notifyListeners();
        }
        unawaited(_refreshActiveSessionDelta());
      }
      _wsSub = ws.listen(
        (raw) {
          _wsLastInboundAt = DateTime.now();
          if (raw is! String) return;
          try {
            final decoded = jsonDecode(raw);
            if (decoded is Map<String, dynamic> && decoded.containsKey('seq')) {
              _lastRunEventAt = DateTime.now();
              final ev = AgentStreamEvent.fromJson(decoded);
              final isDeltaOnly = ev.type == 'message.delta' || ev.type == 'thought.delta';
              final isMetricsDelta = ev.type == 'metrics.delta';
              final hadStreamingBubble = _timeline.isNotEmpty &&
                  _timeline.last.role == AgentTimelineRole.assistant &&
                  _timeline.last.isStreaming;
              _applyEvent(ev);
              if (_disposed) return;
              if (isMetricsDelta) {
                metricsTick.value++;
              } else if (isDeltaOnly && hadStreamingBubble) {
                _scheduleStreamTick();
              } else if (ev.type == 'done' ||
                  ev.type == 'error' ||
                  ev.type == 'approval.request') {
                _flushStreamTickNow();
                _wsNotifyTimer?.cancel();
                _wsNotifyTimer = null;
                notifyListeners();
              } else {
                _flushStreamTickNow();
                _scheduleCoalescedNotify();
              }
            }
          } catch (_) {}
        },
        onError: (_) => _scheduleReconnect(sessionId),
        onDone: () => _scheduleReconnect(sessionId),
      );
      _pingTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        final now = DateTime.now();
        final last = _wsLastInboundAt;
        if (last != null &&
            now.difference(last) > const Duration(seconds: 45)) {
          unawaited(_ws?.close());
          _scheduleReconnect(sessionId);
          return;
        }
        try {
          _ws?.add(jsonEncode({'type': 'ping'}));
        } catch (_) {
          _scheduleReconnect(sessionId);
          return;
        }
        if (_isRunning) {
          final lastEv = _lastRunEventAt ?? _wsLastInboundAt;
          if (lastEv != null &&
              now.difference(lastEv) >= const Duration(seconds: 20)) {
            unawaited(_reconcileRunningSession(sessionId));
          }
        }
      });
    } catch (_) {
      _scheduleReconnect(sessionId);
    }
  }

  int _backoffMs(int attempt, {int baseMs = 2000, int maxMs = 20000}) {
    final exp = math.min(maxMs, baseMs * (1 << math.min(attempt, 4)));
    final jitter = 0.8 + (_rng.nextDouble() * 0.4);
    return (exp * jitter).round();
  }

  void _scheduleOfflineRetry() {
    if (_disposed || _token.isEmpty || _isConnected) return;
    _offlineRetryTimer?.cancel();
    final delayMs = _backoffMs(_offlineRetryAttempt++, baseMs: 4000, maxMs: 25000);
    _offlineRetryTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!_disposed && !_isConnected && _token.isNotEmpty) {
        unawaited(refreshAll());
      }
    });
  }

  void _scheduleReconnect(String sessionId) {
    _ws = null;
    if (_disposed || _activeSession?.sessionId != sessionId) return;
    if (_isRunning) {
      _liveStatusMessage = '🔄 Mất kết nối tạm thời — đang kết nối lại Gateway…';
      notifyListeners();
      if (_pollTimer == null) {
        _startRunPolling(_activeSession!);
      }
    }
    _reconnectTimer?.cancel();
    final delayMs = _backoffMs(_wsReconnectAttempt++, baseMs: 1500, maxMs: 12000);
    _reconnectTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!_disposed && _activeSession?.sessionId == sessionId) {
        unawaited(_connectStream(sessionId, isReconnect: true));
      }
    });
  }

  void _startRunPolling(AgentSessionSummary session) {
    _stopRunPolling();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_pollActiveRun(session)),
    );
  }

  void _stopRunPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _pollActiveRun(AgentSessionSummary session) async {
    if (_disposed ||
        !_isRunning ||
        _ws != null ||
        _activeSession?.sessionId != session.sessionId) {
      _stopRunPolling();
      return;
    }
    try {
      final (_, events, latestSeq) = await _client.fetchMessages(
        engine: session.engine,
        sessionId: session.sessionId,
        profile: session.profile,
        afterSeq: _lastSeq,
        includeHistory: _timeline.isEmpty,
      );
      if (events.isEmpty) {
        if (latestSeq > _lastSeq) {
          _lastSeq = latestSeq;
          _lastSeqBySession[session.sessionId] = latestSeq;
        }
        return;
      }
      for (final ev in events) {
        _applyEvent(ev, isReplay: true);
      }
      if (!_isRunning) {
        _stopRunPolling();
      }
      if (!_disposed) notifyListeners();
    } on AgentGatewayException catch (e) {
      if (e.statusCode == 503 &&
          AgentGatewayClient.relayMachineIdFromUrl(_baseUrl) != null) {
        _stopRunPolling();
        _liveStatusMessage = e.message;
        _lastConnectionError = e.message;
        _isConnected = false;
        _scheduleOfflineRetry();
        if (!_disposed) notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _disconnectStream() async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    await _wsSub?.cancel();
    _wsSub = null;
    try {
      await _ws?.close();
    } catch (_) {}
    _ws = null;
  }

  void _applyEvent(AgentStreamEvent event, {bool isReplay = false}) {
    if (event.seq <= _lastSeq) return;
    _lastSeq = event.seq;
    _lastSeqBySession[event.sessionId] = event.seq;

    switch (event.type) {
      case 'user.message':
        final text = (event.data['text'] ?? '').toString();
        final rawAtt = (event.data['attachments'] as List?) ?? const [];
        final parsedAtt = rawAtt
            .whereType<Map<String, dynamic>>()
            .map(AgentAttachment.fromJson)
            .toList();
        final optimisticIdx = _timeline.lastIndexWhere(
          (item) => item.id.startsWith('local-user-') && item.content == text,
        );
        if (optimisticIdx >= 0) {
          _timeline[optimisticIdx] = AgentTimelineItem(
            id: 'ev-${event.seq}',
            role: AgentTimelineRole.user,
            content: text,
            attachments: _timeline[optimisticIdx].attachments.isNotEmpty
                ? _timeline[optimisticIdx].attachments
                : parsedAtt,
          );
        } else if (!_timeline.any((item) => item.id == 'ev-${event.seq}')) {
          _timeline.add(
            AgentTimelineItem(
              id: 'ev-${event.seq}',
              role: AgentTimelineRole.user,
              content: text,
              attachments: parsedAtt,
            ),
          );
          if (!isReplay) {
            _isRunning = true;
          }
        }
      case 'thought.delta':
        final delta = (event.data['delta'] ?? '').toString();
        _appendAssistant(delta: '', thoughtDelta: delta, streaming: true);
      case 'message.delta':
        final delta = (event.data['delta'] ?? '').toString();
        _appendAssistant(delta: delta, thoughtDelta: '', streaming: true);
      case 'message.final':
        final text = (event.data['text'] ?? '').toString();
        if (_timeline.isNotEmpty &&
            _timeline.last.role == AgentTimelineRole.assistant) {
          if (_timeline.last.content.isEmpty) {
            _timeline.last.content = text;
          }
          _timeline.last.isStreaming = false;
        } else if (text.isNotEmpty) {
          _timeline.add(
            AgentTimelineItem(
              id: 'ev-${event.seq}',
              role: AgentTimelineRole.assistant,
              content: text,
            ),
          );
        }
      case 'tool.started':
      case 'tool.updated':
      case 'tool.completed':
        final callId = (event.data['tool_call_id'] ?? 'tool-${event.seq}').toString();
        final baseTitle = (event.data['title'] ?? 'Tool').toString();
        final status = (event.data['status'] ?? 'running').toString();
        final preview = (event.data['preview'] ?? '').toString().trim();
        final outPreview = (event.data['output_preview'] ?? '').toString().trim();
        final errLine = (event.data['error'] ?? '').toString().trim();
        final exitCode = event.data['exit_code'];
        final durMs = event.data['duration_ms'];
        final metaParts = <String>[];
        if (durMs is num && durMs >= 0) {
          metaParts.add(durMs >= 1000 ? '${(durMs / 1000).toStringAsFixed(1)}s' : '${durMs.round()}ms');
        }
        if (exitCode != null) {
          metaParts.add('exit $exitCode');
        }
        final title = metaParts.isEmpty ? baseTitle : '$baseTitle · ${metaParts.join(' · ')}';
        final idx = _timeline.indexWhere((item) => item.id == 'tool-$callId');
        final existingHead = idx >= 0 ? _timeline[idx].content.split('\n').first.trim() : '';
        final inputLine = preview.isNotEmpty ? preview : existingHead;
        final lines = <String>[];
        if (inputLine.isNotEmpty) lines.add(inputLine);
        if (errLine.isNotEmpty) {
          lines.add('❌ $errLine');
        } else if (outPreview.isNotEmpty && outPreview != inputLine) {
          lines.add('↳ $outPreview');
        }
        final content = lines.join('\n');
        if (idx >= 0) {
          _timeline[idx].title = title;
          _timeline[idx].status = status;
          if (content.isNotEmpty) _timeline[idx].content = content;
        } else {
          _timeline.add(
            AgentTimelineItem(
              id: 'tool-$callId',
              role: AgentTimelineRole.tool,
              title: title,
              status: status,
              content: content,
            ),
          );
        }
      case 'approval.request':
        if (isReplay) break;
        final apr = AgentPendingApproval.fromJson(event.data);
        if (_approvalMode == 'auto') {
          unawaited(respondApproval(apr, 'always'));
          break;
        }
        if (!_pendingApprovals.any((a) => a.requestId == apr.requestId)) {
          _pendingApprovals = [apr, ..._pendingApprovals];
          _syncLiveStatusBadge();
          _notifyApprovalNeeded(apr);
        }
      case 'approval.resolved':
        final reqId = (event.data['request_id'] ?? '').toString();
        _pendingApprovals =
            _pendingApprovals.where((a) => a.requestId != reqId).toList();
        _syncLiveStatusBadge();
      case 'status':
        final s = event.data['status']?.toString();
        final rawMsg = event.data['message']?.toString().trim();
        final step = event.data['step'];
        final maxSteps = event.data['max_steps'];
        final autoKind = (event.data['autonomy_kind'] ?? '').toString();
        String? statusMsg = rawMsg;
        if (statusMsg != null &&
            statusMsg.isNotEmpty &&
            step != null &&
            maxSteps != null &&
            !statusMsg.startsWith('Bước ') &&
            !statusMsg.startsWith('[Bước ')) {
          statusMsg = '[Bước $step/$maxSteps] $statusMsg';
        }
        if (statusMsg != null && statusMsg.isNotEmpty) {
          _liveStatusMessage = statusMsg;
          const visibleKinds = {
            'no_progress_warning',
            'reflexion_retry',
            'tool_preference_hint',
            'budget_warning',
            'circuit_breaker_open',
            'auto_rollback',
            'reasoning_escalation',
            'self_heal_debugger',
          };
          if (visibleKinds.contains(autoKind) &&
              !_timeline.any((item) => item.id == 'auto-${event.seq}')) {
            _timeline.add(
              AgentTimelineItem(
                id: 'auto-${event.seq}',
                role: AgentTimelineRole.system,
                content: 'ℹ️ $statusMsg',
              ),
            );
          }
        }
        if (s != null) {
          _isRunning = s == 'running';
          if (!_isRunning) _liveStatusMessage = null;
          _updateSessionMeta(event.sessionId, status: s);
          _syncLiveStatusBadge();
        }
      case 'system':
        final text = (event.data['text'] ?? event.data['message'] ?? '').toString().trim();
        if (text.isNotEmpty && !_timeline.any((item) => item.id == 'ev-${event.seq}')) {
          _timeline.add(
            AgentTimelineItem(
              id: 'ev-${event.seq}',
              role: AgentTimelineRole.system,
              content: text,
            ),
          );
          _scheduleSaveTimeline();
        }
      case 'system.handoff':
        final summary =
            (event.data['summary'] ?? 'Đã bàn giao ngữ cảnh dự án sang Agent mới.')
                .toString();
        if (!_timeline.any((item) => item.id == 'ev-${event.seq}')) {
          _timeline.add(
            AgentTimelineItem(
              id: 'ev-${event.seq}',
              role: AgentTimelineRole.system,
              content: summary,
            ),
          );
        }
      case 'metrics.delta':
        if (isReplay) break;
        final live = AgentTurnMetrics.fromJson(event.data);
        _liveTurnMetrics = live;
        if (_timeline.isNotEmpty &&
            _timeline.last.role == AgentTimelineRole.assistant) {
          _timeline.last.metrics = live;
        }
      case 'turn.metrics':
        final summary = AgentSessionTelemetry.fromJson(event.data);
        _activeSessionTelemetry = summary;
        if (summary.systemAvgTps > 0) {
          _systemAvgTps = summary.systemAvgTps;
        }
        _liveTurnMetrics = null;
        if (summary.lastTurn != null) {
          final lastAssistantIdx = _timeline.lastIndexWhere(
            (item) => item.role == AgentTimelineRole.assistant,
          );
          if (lastAssistantIdx >= 0) {
            _timeline[lastAssistantIdx].metrics = summary.lastTurn;
          }
        }
        if (!isReplay) {
          unawaited(refreshSharedMemoryState());
        }
      case 'error':
        _activeErrorMessage =
            (event.data['message'] ?? 'Lỗi không xác định từ Agent').toString();
        _isRunning = false;
        _liveStatusMessage = null;
        _queuePausedByStop = true;
        _stopRunPolling();
        _pendingApprovals = _pendingApprovals
            .where((a) => a.sessionId != event.sessionId)
            .toList();
        _updateSessionMeta(event.sessionId, status: 'idle');
        _syncLiveStatusBadge();
      case 'done':
        _isRunning = false;
        _liveStatusMessage = null;
        _stopRunPolling();
        _pendingApprovals = _pendingApprovals
            .where((a) => a.sessionId != event.sessionId)
            .toList();
        String donePreview = '';
        if (_timeline.isNotEmpty &&
            _timeline.last.role == AgentTimelineRole.assistant) {
          _timeline.last.isStreaming = false;
          final preview = _timeline.last.content.trim();
          donePreview = preview;
          if (preview.isNotEmpty) {
            _updateSessionMeta(
              event.sessionId,
              preview: preview.length > 90 ? '${preview.substring(0, 90)}…' : preview,
              status: 'idle',
            );
          } else {
            _updateSessionMeta(event.sessionId, status: 'idle');
          }
        } else {
          _updateSessionMeta(event.sessionId, status: 'idle');
        }
        _syncLiveStatusBadge();
        if (!isReplay) {
          final stopReason = (event.data['stop_reason'] ?? 'completed').toString();
          final sessTitle = _sessions
                  .where((s) => s.sessionId == event.sessionId)
                  .firstOrNull
                  ?.title ??
              '';
          _notifySessionFinished(
            sessionId: event.sessionId,
            engine: event.engine,
            stopReason: stopReason,
            eventKey: 'agent_done_${event.eventId}',
            preview: donePreview,
            sessionTitle: sessTitle,
          );
          unawaited(_saveCurrentTimelineToDisk());
          if (stopReason != 'cancelled') {
            _scheduleNextQueuedPrompt(event.sessionId);
          }
          Future<void>.delayed(const Duration(milliseconds: 1200), () {
            if (!_disposed && _isConnected) {
              unawaited(refreshQuota(
                force: event.engine == AgentEngineId.antigravity,
                engine: event.engine,
                sessionId: event.sessionId,
              ));
            }
          });
        } else {
          _scheduleSaveTimeline();
        }
      default:
        break;
    }

    if (!isReplay &&
        (event.type == 'user.message' || event.type == 'message.final')) {
      _scheduleSaveTimeline();
    }
  }

  void _appendAssistant({
    required String delta,
    required String thoughtDelta,
    required bool streaming,
  }) {
    if (_timeline.isNotEmpty &&
        _timeline.last.role == AgentTimelineRole.assistant &&
        _timeline.last.isStreaming) {
      _timeline.last.content += delta;
      _timeline.last.thought += thoughtDelta;
      _timeline.last.isStreaming = streaming;
    } else {
      _timeline.add(
        AgentTimelineItem(
          id: 'asst-${DateTime.now().microsecondsSinceEpoch}',
          role: AgentTimelineRole.assistant,
          content: delta,
          thought: thoughtDelta,
          isStreaming: streaming,
        ),
      );
    }
  }

  void _scheduleStreamTick() {
    if (_streamTickTimer != null || _disposed) return;
    _streamTickTimer = Timer(const Duration(milliseconds: 75), () {
      _streamTickTimer = null;
      if (_disposed) return;
      final last = _timeline.lastOrNull;
      final fp = last == null
          ? 0
          : Object.hash(last.id, last.content.length, last.thought.length, last.isStreaming);
      if (fp != _lastStreamContentFp) {
        _lastStreamContentFp = fp;
        streamTick.value++;
      }
    });
  }

  void _scheduleCoalescedNotify() {
    if (_wsNotifyTimer != null || _disposed) return;
    _wsNotifyTimer = Timer(const Duration(milliseconds: 60), () {
      _wsNotifyTimer = null;
      if (!_disposed) {
        notifyListeners();
      }
    });
  }

  void _flushStreamTickNow() {
    _streamTickTimer?.cancel();
    _streamTickTimer = null;
    if (!_disposed) {
      streamTick.value++;
    }
  }

  void _scheduleSaveTimeline() {
    _saveDiskTimer?.cancel();
    _saveDiskTimer = Timer(const Duration(milliseconds: 800), () {
      _saveDiskTimer = null;
      if (!_disposed) {
        unawaited(_saveCurrentTimelineToDisk());
      }
    });
  }

  Future<void> _ensureGlobalSyncConnected() async {
    if (_disposed || !_isConnected || _token.isEmpty) return;
    if (_globalWs != null && _globalConnectedUrl == _baseUrl) return;
    await _disconnectGlobalSync();
    final targetUrl = _baseUrl;
    try {
      final ws = await _client.connectGlobalEventsWebSocket();
      if (_disposed || _baseUrl != targetUrl) {
        await ws.close();
        return;
      }
      _globalWs = ws;
      _globalConnectedUrl = targetUrl;
      _globalReconnectAttempt = 0;
      _globalLastInboundAt = DateTime.now();
      _globalWsSub = ws.listen(
        (raw) {
          _globalLastInboundAt = DateTime.now();
          if (raw is! String || _disposed) return;
          try {
            final decoded = jsonDecode(raw);
            if (decoded is! Map<String, dynamic>) return;
            final type = decoded['type']?.toString() ?? '';
            final data = decoded['data'];
            if (type == 'sessions.updated') {
              _scheduleLightweightSessionsRefresh();
              if (data is Map<String, dynamic>) {
                final updatedSid = (data['session_id'] ?? '').toString();
                if (updatedSid.isNotEmpty &&
                    _activeSession?.sessionId == updatedSid) {
                  unawaited(_refreshActiveSessionDelta());
                }
              }
            } else if (type == 'sync.updated' && data is Map<String, dynamic>) {
              _handleRemoteSyncBroadcast(data);
            } else if (type == 'fleet.updated') {
              unawaited(refreshFleetOverview(silent: true));
            } else if (type == 'flow.activity' && data is Map<String, dynamic>) {
              if (!_flowEventCtrl.isClosed) {
                _flowEventCtrl.add(data);
              }
            } else if ((type == 'agent_group.updated' || type == 'agent_group.progress') &&
                data is Map<String, dynamic>) {
              if (!_agentGroupEventCtrl.isClosed) {
                _agentGroupEventCtrl.add({'type': type, ...data});
              }
            } else if (type == 'group.updated') {
              unawaited(refreshGroupRooms(silent: true));
              final rid = data is Map ? (data['room_id'] ?? '').toString() : '';
              if (_activeGroupDetail != null &&
                  (rid.isEmpty || _activeGroupDetail!.room.roomId == rid)) {
                unawaited(openGroupRoom(_activeGroupDetail!.room.roomId, silent: true));
              }
            } else if (type == 'approval.request' && data is Map<String, dynamic>) {
              final apr = AgentPendingApproval.fromJson(data);
              if (apr.requestId.isNotEmpty) {
                if (_approvalMode == 'auto') {
                  unawaited(respondApproval(apr, 'always'));
                } else if (!_pendingApprovals.any((a) => a.requestId == apr.requestId)) {
                  _pendingApprovals = [apr, ..._pendingApprovals];
                  _syncLiveStatusBadge();
                  _notifyApprovalNeeded(apr);
                  notifyListeners();
                }
              }
            } else if (type == 'approval.resolved' && data is Map<String, dynamic>) {
              final reqId = (data['request_id'] ?? '').toString();
              if (reqId.isNotEmpty) {
                _pendingApprovals =
                    _pendingApprovals.where((a) => a.requestId != reqId).toList();
                _syncLiveStatusBadge();
                notifyListeners();
              }
            } else if (type == 'session.done' && data is Map<String, dynamic>) {
              final sid = (data['session_id'] ?? '').toString();
              final eng = AgentEngineId.fromWire(data['engine']?.toString());
              final stopReason = (data['stop_reason'] ?? 'completed').toString();
              final preview = (data['preview'] ?? '').toString();
              final title = (data['title'] ?? '').toString();
              final evId = (data['event_id'] ?? sid).toString();
              if (sid.isNotEmpty) {
                final isCurrentActive = _activeSession?.sessionId == sid;
                if (isCurrentActive) {
                  _isRunning = false;
                  _liveStatusMessage = null;
                  _stopRunPolling();
                  unawaited(_refreshActiveSessionDelta());
                  if (stopReason != 'cancelled') {
                    _scheduleNextQueuedPrompt(sid);
                  }
                }
                _updateSessionMeta(
                  sid,
                  status: 'idle',
                  preview: preview.isNotEmpty
                      ? (preview.length > 90 ? '${preview.substring(0, 90)}…' : preview)
                      : null,
                );
                _syncLiveStatusBadge();
                _notifySessionFinished(
                  sessionId: sid,
                  engine: eng,
                  stopReason: stopReason,
                  eventKey: 'agent_done_$evId',
                  preview: preview,
                  sessionTitle: title,
                );
                notifyListeners();
              }
            } else if (type == 'machines.updated' && data is Map<String, dynamic>) {
              final rawList = (data['machines'] as List?) ?? const [];
              final parsed = rawList
                  .whereType<Map<String, dynamic>>()
                  .map(AgentRelayMachine.fromJson)
                  .where((m) => m.machineId.isNotEmpty)
                  .toList();
              _applyRelayMachines(parsed);
              notifyListeners();
            } else if (type == 'fleet.updated') {
              unawaited(refreshFleetOverview(silent: true));
            } else if (type == 'flow.activity' && data is Map<String, dynamic>) {
              if (!_flowEventCtrl.isClosed) {
                _flowEventCtrl.add(data);
              }
            } else if ((type == 'agent_group.updated' || type == 'agent_group.progress') &&
                data is Map<String, dynamic>) {
              if (!_agentGroupEventCtrl.isClosed) {
                _agentGroupEventCtrl.add({'type': type, ...data});
              }
            } else if (type == 'group.updated') {
              unawaited(refreshGroupRooms(silent: true));
              final rid = data is Map ? (data['room_id'] ?? '').toString() : '';
              if (_activeGroupDetail != null &&
                  (rid.isEmpty || _activeGroupDetail!.room.roomId == rid)) {
                unawaited(openGroupRoom(_activeGroupDetail!.room.roomId, silent: true));
              }
            }
          } catch (_) {}
        },
        onError: (_) => _scheduleGlobalReconnect(targetUrl),
        onDone: () => _scheduleGlobalReconnect(targetUrl),
      );
      _globalPingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        final last = _globalLastInboundAt;
        if (last != null &&
            DateTime.now().difference(last) > const Duration(seconds: 70)) {
          unawaited(_globalWs?.close());
          _scheduleGlobalReconnect(targetUrl);
          return;
        }
        try {
          _globalWs?.add('{"type":"ping"}');
        } catch (_) {
          _scheduleGlobalReconnect(targetUrl);
        }
      });
    } catch (_) {
      _scheduleGlobalReconnect(targetUrl);
    }
  }

  void _scheduleGlobalReconnect(String targetUrl) {
    if (_disposed || _baseUrl != targetUrl) return;
    _globalWs = null;
    _globalConnectedUrl = null;
    _globalReconnectTimer?.cancel();
    final delayMs = _backoffMs(_globalReconnectAttempt++, baseMs: 3000, maxMs: 20000);
    _globalReconnectTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!_disposed && _baseUrl == targetUrl && _isConnected) {
        unawaited(_ensureGlobalSyncConnected());
      }
    });
  }

  void _scheduleLightweightSessionsRefresh() {
    // Avoid rebuilding the whole UI while actively streaming inside the Chat tab.
    if (_isRunning && _activeTabIndex == 1) return;
    final now = DateTime.now();
    if (_lastGlobalSessionsRefreshAt != null &&
        now.difference(_lastGlobalSessionsRefreshAt!) < const Duration(seconds: 8)) {
      return;
    }
    _globalSessionsDebounce?.cancel();
    _globalSessionsDebounce = Timer(const Duration(milliseconds: 800), () async {
      if (_disposed || !_isConnected || _token.isEmpty) return;
      if (_isRunning && _activeTabIndex == 1) return;
      _lastGlobalSessionsRefreshAt = DateTime.now();
      try {
        final beforeSig = _sessions
            .take(40)
            .map((s) => '${s.sessionId}:${s.status}:${s.updatedAt ?? ''}')
            .join('|');
        final remote = await _client.fetchSessions(limit: 40);
        if (_disposed) return;
        _mergeRemoteSessions(remote);
        final afterSig = _sessions
            .take(40)
            .map((s) => '${s.sessionId}:${s.status}:${s.updatedAt ?? ''}')
            .join('|');
        if (afterSig != beforeSig) {
          notifyListeners();
        }
      } catch (_) {}
    });
  }

  Future<void> _disconnectGlobalSync() async {
    _globalReconnectTimer?.cancel();
    _globalReconnectTimer = null;
    _globalPingTimer?.cancel();
    _globalPingTimer = null;
    _globalSessionsDebounce?.cancel();
    _globalSessionsDebounce = null;
    await _globalWsSub?.cancel();
    _globalWsSub = null;
    try {
      await _globalWs?.close();
    } catch (_) {}
    _globalWs = null;
    _globalConnectedUrl = null;
  }

  // =========================================================================
  // Multi-User Account Auth, Cross-Device Sync & Admin User Management
  // =========================================================================

  void _syncDesktopVoiceCredentials() {
    DesktopAgentVoiceTransport.updateGatewayCredentials(
      baseUrl: _baseUrl,
      token: _token,
      hubUrl: _accountHubUrl,
      hubToken: _accountSessionToken,
    );
  }

  String _currentPlatformLabel() {
    if (Platform.isIOS) return 'ios';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isWindows) return 'windows';
    if (Platform.isLinux) return 'linux';
    return Platform.operatingSystem;
  }

  String _currentDeviceLabel() {
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty) return host;
    } catch (_) {}
    return _currentPlatformLabel();
  }

  Future<AgentAuthStatus?> fetchAuthStatus({String? hubUrl}) =>
      _client.fetchAuthStatus(hubUrl: hubUrl);

  Future<void> loginWithAccount({
    required String hubUrl,
    required String username,
    required String password,
  }) async {
    final normalizedHub = AgentPairingPayload.normalizeBaseUrl(hubUrl);
    final res = await _client.loginAccount(
      hubUrl: normalizedHub,
      username: username,
      password: password,
      deviceName: _currentDeviceLabel(),
      platform: _currentPlatformLabel(),
    );
    await _applyAccountSession(hubUrl: normalizedHub, session: res);
  }

  Future<void> registerWithAccount({
    required String hubUrl,
    required String username,
    required String password,
    String displayName = '',
  }) async {
    final normalizedHub = AgentPairingPayload.normalizeBaseUrl(hubUrl);
    final res = await _client.registerAccount(
      hubUrl: normalizedHub,
      username: username,
      password: password,
      displayName: displayName,
      deviceName: _currentDeviceLabel(),
      platform: _currentPlatformLabel(),
    );
    await _applyAccountSession(hubUrl: normalizedHub, session: res);
  }

  Future<void> _applyAccountSession({
    required String hubUrl,
    required AgentAuthSessionResult session,
  }) async {
    await _saveCurrentTimelineToDisk();
    await _disconnectStream();

    _currentUser = session.user;
    _accountHubUrl = hubUrl;
    _accountSessionToken = session.token;
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => prefs.setString(_prefCachedUserKey, jsonEncode(session.user.toJson())),
      ),
    );
    _relayMachines = session.machines;
    _lastAccountSyncAt = session.syncProfile.updatedAt ?? DateTime.now().toIso8601String();

    _applyRemoteSyncPreferences(session.syncProfile);

    final rebuiltHosts = <AgentHostProfile>[];
    if (session.user.isAdmin) {
      rebuiltHosts.add(
        AgentHostProfile(
          id: 'host_hub',
          name: 'Hub chính',
          url: hubUrl,
          osLabel: 'macOS',
        ),
      );
    }

    for (final m in session.machines) {
      final path = m.relayPath.startsWith('/') ? m.relayPath : '/${m.relayPath}';
      rebuiltHosts.add(
        AgentHostProfile(
          id: 'relay_${m.machineId}',
          name: displayNameForRelayMachine(m),
          url: '$hubUrl$path',
          osLabel: m.os,
          hostname: m.hostname,
          isCustomName: m.isCustomName,
        ),
      );
    }

    if (rebuiltHosts.isEmpty) {
      rebuiltHosts.add(
        AgentHostProfile(
          id: 'host_hub',
          name: 'Hub (${session.user.username})',
          url: hubUrl,
          osLabel: 'Hub',
        ),
      );
    }

    final preferredMid = session.syncProfile.activeMachineId?.trim() ?? '';
    AgentHostProfile chosen = rebuiltHosts.first;
    if (preferredMid.isNotEmpty) {
      final exact = rebuiltHosts
          .where((h) => h.id == 'relay_$preferredMid' || h.id == preferredMid)
          .firstOrNull;
      if (exact != null) {
        chosen = exact;
      }
    } else if (!session.user.isAdmin) {
      final onlineMachine = session.machines.where((m) => m.connected).firstOrNull;
      if (onlineMachine != null) {
        final match = rebuiltHosts
            .where((h) => h.id == 'relay_${onlineMachine.machineId}')
            .firstOrNull;
        if (match != null) chosen = match;
      }
    }

    _hosts = rebuiltHosts;
    _activeHostId = chosen.id;
    _baseUrl = chosen.url;
    _token = session.token;
    _activeSession = null;
    _timeline = [];
    _sessions = [];
    _timelineCache.clear();
    _lastSeqBySession.clear();
    _lastSeq = 0;
    _activeErrorMessage = null;

    _client.updateCredentials(baseUrl: _baseUrl, token: _token);
    _syncDesktopVoiceCredentials();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefAccountHubUrlKey, _accountHubUrl);
      await _secureStorage.write(
        key: _secureAccountTokenKey,
        value: _accountSessionToken,
      );
      await _persistHosts();
      await _persistRelayAliases();
      for (final h in _hosts) {
        await _secureStorage.write(
          key: '$_secureHostTokenPrefix${h.id}',
          value: _token,
        );
      }
    } catch (_) {}

    notifyListeners();
    await refreshAll();
    final syncedSid = session.syncProfile.activeSessionId?.trim() ?? '';
    if (syncedSid.isNotEmpty && _activeSession?.sessionId != syncedSid) {
      final match = _sessions.where((s) => s.sessionId == syncedSid).firstOrNull;
      if (match != null) {
        unawaited(openSession(match));
      }
    }
  }

  void _applyRemoteSyncPreferences(AgentSyncProfile sync) {
    if (sync.ttsVoiceId != null && sync.ttsVoiceId!.trim().isNotEmpty) {
      _selectedTtsVoiceId = sync.ttsVoiceId!.trim();
    }
    final recentlyPicked = _lastUserEnginePickAt != null &&
        DateTime.now().difference(_lastUserEnginePickAt!) <
            const Duration(seconds: 6);
    if (!recentlyPicked &&
        sync.selectedEngine != null &&
        sync.selectedEngine!.trim().isNotEmpty) {
      _selectedEngine = AgentEngineId.fromWire(sync.selectedEngine);
    }
    if (sync.hostAliases.isNotEmpty) {
      _relayAliases = {..._relayAliases, ...sync.hostAliases};
      for (final k in sync.hostAliases.keys) {
        _clearedHostAliasKeys.remove(k);
      }

      var hostsChanged = false;
      _hosts = _hosts.map((h) {
        final relayId = AgentGatewayClient.relayMachineIdFromUrl(h.url) ??
            (h.id.startsWith('relay_') ? h.id.substring(6) : null);
        final alias = (sync.hostAliases[h.id] ??
                (relayId != null
                    ? (sync.hostAliases[relayId] ??
                        sync.hostAliases['relay_$relayId'])
                    : null))
            ?.trim();
        if (alias != null &&
            alias.isNotEmpty &&
            (h.name != alias || !h.isCustomName)) {
          hostsChanged = true;
          return h.copyWith(name: alias, isCustomName: true);
        }
        return h;
      }).toList();
      if (hostsChanged) {
        unawaited(_persistHosts());
      }

      _relayMachines = _relayMachines.map((m) {
        final alias = (sync.hostAliases[m.machineId] ??
                sync.hostAliases['relay_${m.machineId}'])
            ?.trim();
        if (alias != null &&
            alias.isNotEmpty &&
            (m.name != alias || !m.isCustomName)) {
          return m.copyWith(name: alias, isCustomName: true);
        }
        return m;
      }).toList();
    }

    var prefsChanged = false;
    final remoteTheme = sync.themeMode?.trim();
    if (remoteTheme != null &&
        (remoteTheme == 'light' ||
            remoteTheme == 'dark' ||
            remoteTheme == 'system') &&
        remoteTheme != _syncedThemeMode) {
      _syncedThemeMode = remoteTheme;
      prefsChanged = true;
    }
    if (sync.sendOnEnter != null && sync.sendOnEnter != _syncedSendOnEnter) {
      _syncedSendOnEnter = sync.sendOnEnter;
      prefsChanged = true;
    }
    if (prefsChanged) {
      unawaited(
        SharedPreferences.getInstance().then((prefs) async {
          if (remoteTheme != null &&
              (remoteTheme == 'light' ||
                  remoteTheme == 'dark' ||
                  remoteTheme == 'system')) {
            await prefs.setString(_prefThemeModeKey, remoteTheme);
          }
          if (sync.sendOnEnter != null) {
            await prefs.setBool(_prefSendOnEnterKey, sync.sendOnEnter!);
          }
        }).catchError((_) {}),
      );
      onSyncPreferencesChanged?.call(_syncedThemeMode, _syncedSendOnEnter);
    }
  }

  Future<void> syncAccountFromHub({bool applyRemotePrefs = true}) async {
    if (_disposed || _token.isEmpty || _baseUrl.isEmpty) return;
    _isSyncingAccount = true;
    try {
      final me = await _client.fetchAccountMe();
      if (_disposed || me == null) return;
      _currentUser = me.user;
      _allowSelfRegister = me.allowSelfRegister;
      _lastAccountSyncAt = me.syncProfile.updatedAt ?? DateTime.now().toIso8601String();
      unawaited(
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setString(_prefCachedUserKey, jsonEncode(me.user.toJson())),
        ),
      );
      _applyRelayMachines(me.machines);
      if (applyRemotePrefs && me.user.isUserSession) {
        _applyRemoteSyncPreferences(me.syncProfile);
        await _persistRelayAliases();
      }
      if (me.user.isUserSession) {
        final hubRoot = AgentGatewayClient.hubRootFromUrl(_baseUrl);
        bool hostsChanged = false;
        final updated = List<AgentHostProfile>.from(_hosts);
        for (final m in me.machines) {
          final path = m.relayPath.startsWith('/') ? m.relayPath : '/${m.relayPath}';
          final url = '$hubRoot$path';
          final existingIdx = updated.indexWhere((h) => h.url == url);
          if (existingIdx < 0) {
            final newId = 'relay_${m.machineId}';
            updated.add(
              AgentHostProfile(
                id: newId,
                name: displayNameForRelayMachine(m),
                url: url,
                osLabel: m.os,
                hostname: m.hostname,
                isCustomName: m.isCustomName,
              ),
            );
            await _secureStorage.write(
              key: '$_secureHostTokenPrefix$newId',
              value: _token,
            );
            hostsChanged = true;
          }
        }
        if (hostsChanged) {
          _hosts = updated;
          await _persistHosts();
        }
      }
    } catch (_) {
    } finally {
      _isSyncingAccount = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _schedulePushSyncProfile() {
    if (_disposed || !isUserLoggedIn || _token.isEmpty) return;
    _syncPushTimer?.cancel();
    _syncPushTimer = Timer(const Duration(milliseconds: 900), () {
      unawaited(pushSyncProfile());
    });
  }

  Future<void> pushSyncProfile({Map<String, dynamic>? extra}) async {
    if (_disposed || !isUserLoggedIn || _token.isEmpty) return;
    final activeRelayId = AgentGatewayClient.relayMachineIdFromUrl(_baseUrl);
    String? themeMode = _syncedThemeMode;
    bool? sendOnEnter = _syncedSendOnEnter;
    try {
      final prefs = await SharedPreferences.getInstance();
      themeMode = prefs.getString(_prefThemeModeKey) ?? themeMode;
      if (prefs.containsKey(_prefSendOnEnterKey)) {
        sendOnEnter = prefs.getBool(_prefSendOnEnterKey);
      }
    } catch (_) {}

    final aliasesPayload = <String, String>{
      for (final k in _clearedHostAliasKeys) k: '',
      ..._relayAliases,
    };

    final payload = <String, dynamic>{
      'selected_engine': _selectedEngine.value,
      'tts_voice_id': _selectedTtsVoiceId,
      'approval_mode': _approvalMode,
      'active_machine_id': activeRelayId ?? 'host_hub',
      if (_activeSession != null) 'active_session_id': _activeSession!.sessionId,
      'host_aliases': aliasesPayload,
      if (themeMode != null && themeMode.trim().isNotEmpty)
        'theme_mode': themeMode.trim(),
      if (sendOnEnter != null) 'send_on_enter': sendOnEnter,
      if (extra != null) ...extra,
    };
    final updated = await _client.saveSyncProfile(payload);
    if (updated != null && !_disposed) {
      _clearedHostAliasKeys.clear();
      _lastAccountSyncAt = updated.updatedAt ?? DateTime.now().toIso8601String();
      notifyListeners();
    }
  }

  Future<void> logoutAccount() async {
    if (_token.startsWith('usr_')) {
      await _client.logoutAccount();
    }
    await _disconnectStream();
    await _disconnectGlobalSync();
    await _disconnectHubSync();
    final hubRoot = AgentGatewayClient.hubRootFromUrl(_baseUrl);
    for (final h in _hosts) {
      await _secureStorage.delete(key: '$_secureHostTokenPrefix${h.id}');
    }
    await _secureStorage.delete(key: _secureAccountTokenKey);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefAccountHubUrlKey);
      await prefs.remove(_prefCachedUserKey);
    } catch (_) {}
    _accountHubUrl = '';
    _accountSessionToken = '';
    _currentUser = null;
    _adminUsers = const [];
    _token = '';
    _isConnected = false;
    _engines = [];
    _workspaces = [];
    _sessions = [];
    _relayMachines = [];
    _timeline = [];
    _activeSession = null;
    _hosts = [
      AgentHostProfile(
        id: 'host_default',
        name: 'Hub',
        url: hubRoot.isNotEmpty ? hubRoot : defaultPublicUrl,
        osLabel: 'macOS',
      ),
    ];
    _activeHostId = 'host_default';
    _baseUrl = _hosts.first.url;
    _lastConnectionError = 'Đã đăng xuất. Hãy đăng nhập lại tài khoản để đồng bộ thiết bị.';
    _client.updateCredentials(baseUrl: _baseUrl, token: '');
    _syncDesktopVoiceCredentials();
    await _persistHosts();
    notifyListeners();
  }

  Future<void> changeAccountPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _client.changeAccountPassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
  }

  Future<void> removeEnrolledDevice(String machineId) async {
    final cleaned = machineId.trim();
    final remaining = await _client.deleteRelayMachine(cleaned);
    _applyRelayMachines(remaining);
    final targetId = 'relay_$cleaned';
    final isViewingDeleted = _activeHostId == targetId ||
        AgentGatewayClient.relayMachineIdFromUrl(_baseUrl) == cleaned;
    if (isViewingDeleted) {
      final fallback = _hosts.firstWhere(
        (h) =>
            h.id != targetId &&
            AgentGatewayClient.relayMachineIdFromUrl(h.url) != cleaned,
        orElse: () => _hosts.first,
      );
      if (fallback.id != _activeHostId) {
        await switchHost(fallback.id);
      }
    }
    if (_hosts.any((h) => h.id == targetId) && _hosts.length > 1) {
      await deleteHost(targetId);
    }
    notifyListeners();
  }

  Future<void> loadAdminUsers() async {
    final res = await _client.fetchAdminUsers();
    _allowSelfRegister = res.allowSelfRegister;
    _adminUsers = res.users;
    if (!_disposed) notifyListeners();
  }

  Future<void> createAdminUser({
    required String username,
    required String password,
    String displayName = '',
    String role = 'user',
  }) async {
    _adminUsers = await _client.createAdminUser(
      username: username,
      password: password,
      displayName: displayName,
      role: role,
    );
    if (!_disposed) notifyListeners();
  }

  Future<void> updateAdminUser(
    String userId, {
    String? displayName,
    String? role,
    bool? isActive,
    String? newPassword,
  }) async {
    _adminUsers = await _client.updateAdminUser(
      userId,
      displayName: displayName,
      role: role,
      isActive: isActive,
      newPassword: newPassword,
    );
    if (!_disposed) notifyListeners();
  }

  Future<void> deleteAdminUser(String userId) async {
    _adminUsers = await _client.deleteAdminUser(userId);
    if (!_disposed) notifyListeners();
  }

  Future<void> setAllowSelfRegister(bool enabled) async {
    _allowSelfRegister = await _client.setAllowSelfRegister(enabled);
    if (!_disposed) notifyListeners();
  }

  void _handleRemoteSyncBroadcast(Map<String, dynamic> data) {
    if (_disposed) return;
    final rawProfile = data['sync_profile'];
    if (rawProfile is Map<String, dynamic>) {
      final profile = AgentSyncProfile.fromJson(rawProfile);
      _applyRemoteSyncPreferences(profile);
      _lastAccountSyncAt = profile.updatedAt ?? DateTime.now().toIso8601String();
      unawaited(_persistRelayAliases());
    }
    final rawMachines = data['machines'];
    if (rawMachines is List) {
      final parsed = rawMachines
          .whereType<Map<String, dynamic>>()
          .map(AgentRelayMachine.fromJson)
          .where((m) => m.machineId.isNotEmpty)
          .toList();
      _applyRelayMachines(parsed);
    }
    notifyListeners();
  }

  Future<void> _ensureHubSyncConnected() async {
    if (_disposed || !_isConnected || _token.isEmpty) return;
    final hubRoot = _accountHubUrl.isNotEmpty
        ? _accountHubUrl
        : AgentGatewayClient.hubRootFromUrl(_baseUrl);
    if (hubRoot.isEmpty) return;
    if (AgentGatewayClient.relayMachineIdFromUrl(_baseUrl) == null &&
        hubRoot == AgentPairingPayload.normalizeBaseUrl(_baseUrl)) {
      await _disconnectHubSync();
      return;
    }
    if (_hubWs != null && _hubConnectedUrl == hubRoot) return;
    await _disconnectHubSync();
    try {
      final ws = await _client.connectHubEventsWebSocket(overrideHubUrl: hubRoot);
      if (_disposed) {
        await ws.close();
        return;
      }
      _hubWs = ws;
      _hubConnectedUrl = hubRoot;
      _hubReconnectAttempt = 0;
      _hubLastInboundAt = DateTime.now();
      _hubWsSub = ws.listen(
        (raw) {
          _hubLastInboundAt = DateTime.now();
          if (raw is! String || _disposed) return;
          try {
            final decoded = jsonDecode(raw);
            if (decoded is! Map<String, dynamic>) return;
            final type = decoded['type']?.toString() ?? '';
            final data = decoded['data'];
            if (type == 'machines.updated' && data is Map<String, dynamic>) {
              final rawList = (data['machines'] as List?) ?? const [];
              final parsed = rawList
                  .whereType<Map<String, dynamic>>()
                  .map(AgentRelayMachine.fromJson)
                  .where((m) => m.machineId.isNotEmpty)
                  .toList();
              _applyRelayMachines(parsed);
              notifyListeners();
            } else if (type == 'sync.updated' && data is Map<String, dynamic>) {
              _handleRemoteSyncBroadcast(data);
            } else if (type == 'fleet.updated') {
              unawaited(refreshFleetOverview(silent: true));
            } else if (type == 'flow.activity' && data is Map<String, dynamic>) {
              if (!_flowEventCtrl.isClosed) {
                _flowEventCtrl.add(data);
              }
            } else if ((type == 'agent_group.updated' || type == 'agent_group.progress') &&
                data is Map<String, dynamic>) {
              if (!_agentGroupEventCtrl.isClosed) {
                _agentGroupEventCtrl.add({'type': type, ...data});
              }
            } else if (type == 'group.updated') {
              unawaited(refreshGroupRooms(silent: true));
              final rid = data is Map ? (data['room_id'] ?? '').toString() : '';
              if (_activeGroupDetail != null &&
                  (rid.isEmpty || _activeGroupDetail!.room.roomId == rid)) {
                unawaited(openGroupRoom(_activeGroupDetail!.room.roomId, silent: true));
              }
            }
          } catch (_) {}
        },
        onError: (_) => _scheduleHubReconnect(hubRoot),
        onDone: () => _scheduleHubReconnect(hubRoot),
      );
      _hubPingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        final last = _hubLastInboundAt;
        if (last != null &&
            DateTime.now().difference(last) > const Duration(seconds: 70)) {
          unawaited(_hubWs?.close());
          _scheduleHubReconnect(hubRoot);
          return;
        }
        try {
          _hubWs?.add('{"type":"ping"}');
        } catch (_) {
          _scheduleHubReconnect(hubRoot);
        }
      });
    } catch (_) {
      _scheduleHubReconnect(hubRoot);
    }
  }

  void _scheduleHubReconnect(String hubRoot) {
    if (_disposed) return;
    _hubWs = null;
    _hubConnectedUrl = null;
    _hubReconnectTimer?.cancel();
    final delayMs = _backoffMs(_hubReconnectAttempt++, baseMs: 3000, maxMs: 20000);
    _hubReconnectTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!_disposed && _isConnected) {
        unawaited(_ensureHubSyncConnected());
      }
    });
  }

  Future<void> _disconnectHubSync() async {
    _hubReconnectTimer?.cancel();
    _hubReconnectTimer = null;
    _hubPingTimer?.cancel();
    _hubPingTimer = null;
    await _hubWsSub?.cancel();
    _hubWsSub = null;
    try {
      await _hubWs?.close();
    } catch (_) {}
    _hubWs = null;
    _hubConnectedUrl = null;
  }

  Future<void> _refreshActiveSessionDelta() async {
    final session = _activeSession;
    if (_disposed || session == null || !_isConnected || _token.isEmpty) return;
    try {
      final (history, events, latestSeq) = await _client.fetchMessages(
        engine: session.engine,
        sessionId: session.sessionId,
        profile: session.profile,
        afterSeq: _lastSeq,
        includeHistory: _timeline.isEmpty,
      );
      if (_disposed || _activeSession?.sessionId != session.sessionId) return;
      if (latestSeq < _lastSeq) {
        await openSession(session);
        return;
      }
      if (events.isNotEmpty) {
        for (final ev in events) {
          _applyEvent(ev, isReplay: true);
        }
        await _saveCurrentTimelineToDisk();
        notifyListeners();
      } else if (history.isNotEmpty && _timeline.isEmpty) {
        await openSession(session);
      }
    } catch (_) {}
  }

  /// Self-healing check while `_isRunning` has been silent for >=20s: pulls any missed
  /// events and reconciles against authoritative server session status so the UI never
  /// stays stuck spinning after the agent already finished.
  Future<void> _reconcileRunningSession(String sessionId) async {
    if (_disposed || _reconcilingRun || !_isRunning) return;
    final session = _activeSession;
    if (session == null || session.sessionId != sessionId) return;
    _reconcilingRun = true;
    try {
      await _refreshActiveSessionDelta();
      if (_disposed || !_isRunning || _activeSession?.sessionId != sessionId) {
        return;
      }
      final remoteList = await _client.fetchSessions(
        engine: session.engine,
        profile: session.profile,
      );
      if (_disposed || !_isRunning || _activeSession?.sessionId != sessionId) {
        return;
      }
      final match = remoteList.where((s) => s.sessionId == sessionId).firstOrNull;
      if (match != null && match.status != 'running') {
        await _refreshActiveSessionDelta();
        if (_disposed || _activeSession?.sessionId != sessionId) return;
        _isRunning = false;
        _liveStatusMessage = null;
        _stopRunPolling();
        if (_timeline.isNotEmpty &&
            _timeline.last.role == AgentTimelineRole.assistant) {
          _timeline.last.isStreaming = false;
        }
        _updateSessionMeta(sessionId, status: 'idle');
        await _saveCurrentTimelineToDisk();
        notifyListeners();
      }
    } catch (_) {
    } finally {
      _reconcilingRun = false;
    }
  }

  // --- Fleet Collaboration Policies & Clusters ---

  AgentFleetOverview? get fleetOverview => _fleetOverview;
  bool get isLoadingFleet => _isLoadingFleet;

  AgentRelayMachine? fleetMachineForHost(AgentHostProfile host) {
    final ov = _fleetOverview;
    if (host.id == 'host_hub' || host.id == 'host_default') {
      if (ov != null) {
        final hubM = ov.machines.where((m) => m.isHub || m.machineId == 'hub').firstOrNull;
        if (hubM != null) return hubM;
      }
      return null;
    }
    final mid = host.id.startsWith('relay_') ? host.id.substring(6) : '';
    if (mid.isNotEmpty) {
      if (ov != null) {
        final found = ov.machines.where((m) => m.machineId == mid).firstOrNull;
        if (found != null) return found;
      }
      final fromRelay = _relayMachines.where((m) => m.machineId == mid).firstOrNull;
      if (fromRelay != null) return fromRelay;
    }
    return null;
  }

  Future<void> refreshFleetOverview({bool silent = false}) async {
    if (_disposed || _token.isEmpty) return;
    if (!silent) {
      _isLoadingFleet = true;
      notifyListeners();
    }
    try {
      final overview = await _client.fetchFleetOverview();
      if (_disposed) return;
      _fleetOverview = overview;
      final spokes = overview.machines.where((m) => !m.isHub && m.machineId != 'hub').toList();
      if (spokes.isNotEmpty) {
        _applyRelayMachines(spokes);
      }
    } catch (_) {
      // Hub < v2.0 or offline: fail silently without breaking existing flows.
    } finally {
      if (!_disposed) {
        _isLoadingFleet = false;
        notifyListeners();
      }
    }
  }

  Future<void> updateMachineFleetPolicy(
    String machineId, {
    String? collabMode,
    bool? allowIncoming,
    bool? allowOutgoing,
    List<String>? peerMachineIds,
    String? notes,
  }) async {
    await _client.updateMachineFleetPolicy(
      machineId,
      collabMode: collabMode,
      allowIncoming: allowIncoming,
      allowOutgoing: allowOutgoing,
      peerMachineIds: peerMachineIds,
      notes: notes,
    );
    await refreshFleetOverview(silent: true);
  }

  Future<AgentMachineCluster> createFleetCluster({
    required String name,
    String description = '',
    required List<String> memberMachineIds,
  }) async {
    final created = await _client.createFleetCluster(
      name: name,
      description: description,
      memberMachineIds: memberMachineIds,
    );
    await refreshFleetOverview(silent: true);
    return created;
  }

  Future<AgentMachineCluster> updateFleetCluster(
    String clusterId, {
    String? name,
    String? description,
    List<String>? memberMachineIds,
  }) async {
    final updated = await _client.updateFleetCluster(
      clusterId,
      name: name,
      description: description,
      memberMachineIds: memberMachineIds,
    );
    await refreshFleetOverview(silent: true);
    return updated;
  }

  Future<void> deleteFleetCluster(String clusterId) async {
    await _client.deleteFleetCluster(clusterId);
    await refreshFleetOverview(silent: true);
  }

  // --- Multi-Machine Group War Room ---

  List<AgentGroupRoom> get groupRooms => _groupRooms;
  AgentGroupRoomDetail? get activeGroupDetail => _activeGroupDetail;
  bool get isLoadingGroups => _isLoadingGroups;

  Future<void> refreshGroupRooms({bool silent = false}) async {
    if (_disposed || _token.isEmpty) return;
    if (!silent) {
      _isLoadingGroups = true;
      notifyListeners();
    }
    try {
      final rooms = await _client.fetchGroupRooms();
      if (_disposed) return;
      _groupRooms = rooms;
    } catch (_) {
      // Hub < v2.1 or offline
    } finally {
      if (!_disposed) {
        _isLoadingGroups = false;
        notifyListeners();
      }
    }
  }

  Future<void> openGroupRoom(String roomId, {bool silent = false}) async {
    if (_disposed || _token.isEmpty) return;
    if (!silent) {
      _isLoadingGroups = true;
      notifyListeners();
    }
    try {
      final detail = await _client.fetchGroupRoomDetail(roomId);
      if (_disposed) return;
      _activeGroupDetail = detail;
    } catch (_) {
    } finally {
      if (!_disposed) {
        _isLoadingGroups = false;
        notifyListeners();
      }
    }
  }

  void clearActiveGroupRoom() {
    _activeGroupDetail = null;
    if (!_disposed) notifyListeners();
  }

  Future<AgentGroupRoom> createGroupRoom({
    required String name,
    required List<String> memberMachineIds,
    String leadMachineId = '',
    String clusterId = '',
    String dispatchMode = 'lead_auto',
    String engine = 'antigravity',
  }) async {
    final created = await _client.createGroupRoom(
      name: name,
      memberMachineIds: memberMachineIds,
      leadMachineId: leadMachineId,
      clusterId: clusterId,
      dispatchMode: dispatchMode,
      engine: engine,
    );
    await refreshGroupRooms(silent: true);
    await refreshFleetOverview(silent: true);
    await openGroupRoom(created.roomId, silent: true);
    return created;
  }

  Future<AgentGroupRoom> updateGroupRoom(
    String roomId, {
    String? name,
    List<String>? memberMachineIds,
    String? leadMachineId,
    String? dispatchMode,
    String? engine,
  }) async {
    final updated = await _client.updateGroupRoom(
      roomId,
      name: name,
      memberMachineIds: memberMachineIds,
      leadMachineId: leadMachineId,
      dispatchMode: dispatchMode,
      engine: engine,
    );
    await refreshGroupRooms(silent: true);
    await refreshFleetOverview(silent: true);
    if (_activeGroupDetail?.room.roomId == roomId) {
      await openGroupRoom(roomId, silent: true);
    }
    return updated;
  }

  Future<void> deleteGroupRoom(String roomId) async {
    await _client.deleteGroupRoom(roomId);
    if (_activeGroupDetail?.room.roomId == roomId) {
      _activeGroupDetail = null;
    }
    await refreshGroupRooms(silent: true);
    await refreshFleetOverview(silent: true);
  }

  Future<void> sendGroupMessage(String roomId, String text) async {
    await _client.sendGroupMessage(roomId, text);
    await openGroupRoom(roomId, silent: true);
  }

  Future<void> stopGroupRoom(String roomId) async {
    await _client.stopGroupRoom(roomId);
    await openGroupRoom(roomId, silent: true);
  }

  Future<Map<String, dynamic>> fetchHqAgentConfig() {
    return _client.fetchHqAgentConfig();
  }

  Future<Map<String, dynamic>> saveHqAgentConfig(
    Map<String, dynamic> payload,
  ) async {
    final res = await _client.saveHqAgentConfig(payload);
    unawaited(refreshAll());
    return res;
  }

  Future<Map<String, dynamic>> importHqAgentFromHermes() async {
    final res = await _client.importHqAgentFromHermes();
    unawaited(refreshAll());
    return res;
  }

  Future<Map<String, dynamic>> testHqAgentProvider(
    Map<String, dynamic> payload,
  ) {
    return _client.testHqAgentProvider(payload);
  }

  Future<Map<String, dynamic>> fetchHqAgentProviderModels(
    Map<String, dynamic> payload,
  ) {
    return _client.fetchHqAgentProviderModels(payload);
  }

  Future<Map<String, dynamic>> fetchHqAgentExtensions() =>
      _client.fetchHqAgentExtensions();
  Future<Map<String, dynamic>> readHqAgentSkill(String slug) =>
      _client.readHqAgentSkill(slug);
  Future<Map<String, dynamic>> saveHqAgentSkill(Map<String, dynamic> payload) =>
      _client.saveHqAgentSkill(payload);
  Future<Map<String, dynamic>> deleteHqAgentSkill(String slug) =>
      _client.deleteHqAgentSkill(slug);
  Future<Map<String, dynamic>> saveHqAgentSoul(String content) =>
      _client.saveHqAgentSoul(content);
  Future<Map<String, dynamic>> upsertHqAgentMemory(String key, String value) =>
      _client.upsertHqAgentMemory(key, value);
  Future<Map<String, dynamic>> deleteHqAgentMemory(String key) =>
      _client.deleteHqAgentMemory(key);
  Future<Map<String, dynamic>> saveHqAgentPlugin(Map<String, dynamic> payload) =>
      _client.saveHqAgentPlugin(payload);
  Future<Map<String, dynamic>> deleteHqAgentPlugin(String pluginId) =>
      _client.deleteHqAgentPlugin(pluginId);
  Future<Map<String, dynamic>> saveHqAgentSchedule(
    Map<String, dynamic> payload,
  ) =>
      _client.saveHqAgentSchedule(payload);
  Future<Map<String, dynamic>> deleteHqAgentSchedule(String jobId) =>
      _client.deleteHqAgentSchedule(jobId);
  Future<Map<String, dynamic>> auditHqAgentSecurity() =>
      _client.auditHqAgentSecurity();

  // --- Freefall Voice & Screen Controller ---

  Future<Map<String, dynamic>> fetchFreefallStatus({bool refresh = true}) =>
      _client.fetchFreefallStatus(refresh: refresh);

  Future<Map<String, dynamic>> observeFreefall() => _client.observeFreefall();

  Future<Map<String, dynamic>> setFreefallMode(String mode) =>
      _client.setFreefallMode(mode);

  Future<Map<String, dynamic>> runFreefallTask({
    String text = '',
    List<String>? lines,
    String? mode,
    String? provider,
    String? decider,
    bool replaceActive = false,
    bool fromVoice = false,
  }) =>
      _client.runFreefallTask(
        text: text,
        lines: lines,
        mode: mode,
        provider: provider,
        decider: decider,
        replaceActive: replaceActive,
        fromVoice: fromVoice,
      );

  Future<Map<String, dynamic>> fetchFreefallMemory() =>
      _client.fetchFreefallMemory();

  Future<Map<String, dynamic>> addFreefallAppNote({
    required String app,
    required String note,
  }) =>
      _client.addFreefallAppNote(app: app, note: note);

  Future<Map<String, dynamic>> deleteFreefallAppNote({
    required String app,
    required int index,
  }) =>
      _client.deleteFreefallAppNote(app: app, index: index);

  Future<Map<String, dynamic>> deleteFreefallEpisode(String episodeId) =>
      _client.deleteFreefallEpisode(episodeId);

  Future<Map<String, dynamic>> clearFreefallMemory({
    bool includeAppNotes = false,
  }) =>
      _client.clearFreefallMemory(includeAppNotes: includeAppNotes);

  Future<Map<String, dynamic>> stopFreefall({bool force = false}) =>
      _client.stopFreefall(force: force);

  Future<Map<String, dynamic>> runFreefallDoctor() =>
      _client.runFreefallDoctor();

  Future<Map<String, dynamic>> fetchFreefallConfig() =>
      _client.fetchFreefallConfig();

  Future<Map<String, dynamic>> saveFreefallConfig(
    Map<String, dynamic> payload,
  ) =>
      _client.saveFreefallConfig(payload);

  Future<Map<String, dynamic>> fetchFreefallModels({
    String baseUrl = '',
    String hqProviderId = '',
    String apiKey = '',
  }) =>
      _client.fetchFreefallModels(
        baseUrl: baseUrl,
        hqProviderId: hqProviderId,
        apiKey: apiKey,
      );

  Future<Map<String, dynamic>> testFreefallProvider(
    Map<String, dynamic> payload,
  ) =>
      _client.testFreefallProvider(payload);

  Future<void> syncOnResume() async {
    if (_disposed || !_isConnected || _token.isEmpty) return;
    final now = DateTime.now();
    if (_lastResumeSyncAt != null &&
        now.difference(_lastResumeSyncAt!) < const Duration(seconds: 3)) {
      return;
    }
    _lastResumeSyncAt = now;
    unawaited(_ensureGlobalSyncConnected());
    unawaited(_ensureHubSyncConnected());
    await syncAccountFromHub(applyRemotePrefs: true);
    try {
      final remote = await _client.fetchSessions(limit: 40);
      if (!_disposed) {
        _mergeRemoteSessions(remote);
        notifyListeners();
      }
    } catch (_) {}
    if (_activeSession != null) {
      await _refreshActiveSessionDelta();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _syncPushTimer?.cancel();
    _streamTickTimer?.cancel();
    _wsNotifyTimer?.cancel();
    _saveDiskTimer?.cancel();
    _queueDispatchTimer?.cancel();
    _offlineRetryTimer?.cancel();
    _stopRunPolling();
    unawaited(_saveCurrentTimelineToDisk());
    unawaited(_disconnectStream());
    unawaited(_disconnectGlobalSync());
    unawaited(_disconnectHubSync());
    streamTick.dispose();
    metricsTick.dispose();
    unawaited(_flowEventCtrl.close());
    unawaited(_agentGroupEventCtrl.close());
    _client.dispose();
    super.dispose();
  }
}
