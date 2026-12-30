import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/agent_models.dart';
import 'agent_state.dart';
import 'agent_voice_service.dart';

/// App-level controller for Freefall (Voice + Screen Computer-Use Agent).
///
/// Lives in [AgentDesktopShell] so tasks, live polling, configuration, and
/// Hands-Free Background Voice Mode stay alive even after closing the full
/// Freefall Control Sheet.
class FreefallController extends ChangeNotifier {
  FreefallController({
    required this.state,
    AgentVoiceService? voiceService,
    this.silenceAutoSendDuration = const Duration(milliseconds: 1800),
  }) : _voice = voiceService ?? AgentVoiceService() {
    _voice.addListener(_onVoiceChanged);
  }

  final AgentState state;
  final AgentVoiceService _voice;
  final Duration silenceAutoSendDuration;

  bool _disposed = false;
  bool _loadingStatus = false;
  bool _loadingConfig = false;
  bool _savingConfig = false;
  bool _loadingModels = false;
  bool _testingProvider = false;
  bool _observing = false;
  bool _runningCommand = false;
  bool _stopping = false;
  bool _runningDoctor = false;
  bool _switchingMode = false;

  bool _installed = true;
  bool _active = false;
  bool _backendRunning = false;
  String _mode = 'dry-run';
  String _providerSpec = '';
  String _baseUrl = '';
  String _appLabel = '';
  String _errorMessage = '';
  String _dismissedServerError = '';
  String _statusMessage = '';
  String _doctorOutput = '';
  Uint8List? _screenshotBytes;
  DateTime? _capturedAt;
  List<Map<String, dynamic>> _tasks = const [];

  // Configuration state
  Map<String, dynamic> _config = const {};
  Map<String, dynamic> _engineInfo = const {};
  List<Map<String, dynamic>> _availableProviders = const [];
  List<String> _fetchedModels = const [];
  Map<String, dynamic>? _testResult;

  // Memory & AppNotes state
  bool _loadingMemory = false;
  Map<String, List<String>> _appNotes = const {};
  List<Map<String, dynamic>> _episodes = const [];

  // Voice & Background HUD state
  bool _backgroundMode = false;
  bool _voiceAutoRun = true;
  bool _voiceSpeakReplies = true;
  String _voiceLocale = AgentVoiceService.localeVi;
  String _liveTranscript = '';
  String _lastTranscriptSeen = '';
  bool _voiceSessionActive = false;
  bool _lastCommandFromVoice = false;
  int _lastAnnouncedTaskId = 0;

  Timer? _pollTimer;
  Timer? _silenceTimer;

  // ── Getters ───────────────────────────────────────────────────────────────

  AgentVoiceService get voice => _voice;
  bool get loadingStatus => _loadingStatus;
  bool get loadingConfig => _loadingConfig;
  bool get savingConfig => _savingConfig;
  bool get loadingModels => _loadingModels;
  bool get testingProvider => _testingProvider;
  bool get observing => _observing;
  bool get runningCommand => _runningCommand;
  bool get stopping => _stopping;
  bool get runningDoctor => _runningDoctor;
  bool get switchingMode => _switchingMode;

  bool get installed => _installed;
  bool get active => _active;
  bool get backendRunning => _backendRunning;
  String get mode => _mode;
  String get providerSpec => _providerSpec;
  String get displayModelLabel {
    final raw = _providerSpec.trim();
    if (raw.isEmpty) return 'Đang nạp…';
    final colon = raw.indexOf(':');
    if (colon >= 0 && colon + 1 < raw.length) {
      return raw.substring(colon + 1).trim();
    }
    return raw;
  }
  String get baseUrl => _baseUrl;
  String get appLabel => _appLabel;
  String get errorMessage => _errorMessage;
  String get statusMessage => _statusMessage;
  String get doctorOutput => _doctorOutput;
  Uint8List? get screenshotBytes => _screenshotBytes;
  DateTime? get capturedAt => _capturedAt;
  List<Map<String, dynamic>> get tasks => _tasks;

  Map<String, dynamic> get config => _config;
  Map<String, dynamic> get engineInfo => _engineInfo;
  List<Map<String, dynamic>> get availableProviders => _availableProviders;
  List<String> get fetchedModels => _fetchedModels;
  Map<String, dynamic>? get testResult => _testResult;
  bool get loadingMemory => _loadingMemory;
  Map<String, List<String>> get appNotes => _appNotes;
  List<Map<String, dynamic>> get episodes => _episodes;
  int get totalAppNotesCount =>
      _appNotes.values.fold<int>(0, (sum, list) => sum + list.length);

  bool get backgroundMode => _backgroundMode;
  bool get voiceAutoRun => _voiceAutoRun;
  bool get voiceSpeakReplies => _voiceSpeakReplies;
  String get voiceLocale => _voiceLocale;
  String get liveTranscript => _liveTranscript;
  bool get isListening => _voice.isListening || _voice.isStarting;
  bool get isTranscribing => _voice.isTranscribing;
  bool get isSpeaking => _voice.isSpeaking;
  double get soundLevel => _voice.soundLevel;
  bool get isVoicePermissionError => _voice.isPermissionError;
  String get voiceError => (_voice.errorMessage ?? '').trim();

  bool get hasRunningTasks =>
      _backendRunning ||
      _tasks.any((t) {
        final st = (t['state'] ?? '').toString().toLowerCase();
        return st == 'running' || st == 'active' || st == 'queued';
      });

  bool get showFloatingHud => _backgroundMode || hasRunningTasks;

  Map<String, dynamic>? get latestTask => _tasks.isNotEmpty ? _tasks.last : null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void clearDoctorOutput() {
    _doctorOutput = '';
    _notify();
  }

  void clearError() {
    if (_errorMessage.isNotEmpty) {
      _dismissedServerError = _errorMessage;
    }
    _errorMessage = '';
    _notify();
  }

  void clearStatusMessage() {
    _statusMessage = '';
    _notify();
  }

  // ── Status & Polling ──────────────────────────────────────────────────────

  void _syncPolling() {
    if (hasRunningTasks) {
      _pollTimer ??= Timer.periodic(
        const Duration(milliseconds: 1500),
        (_) => unawaited(loadStatus(silent: true)),
      );
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> initialize() async {
    await Future.wait([
      loadStatus(silent: false),
      loadConfig(silent: true),
      loadMemory(silent: true),
    ]);
  }

  Future<void> loadStatus({bool silent = false}) async {
    if (_disposed) return;
    if (!state.isConnected) {
      _loadingStatus = false;
      if (!silent) {
        _errorMessage = 'Chưa kết nối tới Gateway. Hãy chọn máy chủ trước.';
      }
      _notify();
      return;
    }
    if (!silent) {
      _loadingStatus = true;
      _errorMessage = '';
      _notify();
    }
    try {
      final wasRunning = hasRunningTasks;
      final res = await state.fetchFreefallStatus(refresh: true);
      if (_disposed) return;
      final rawTasks = res['tasks'];
      final parsedTasks = rawTasks is List
          ? rawTasks
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList()
          : const <Map<String, dynamic>>[];

      _loadingStatus = false;
      _installed = res['installed'] != false;
      _active = res['active'] == true;
      _backendRunning = res['running'] == true;
      _mode = (res['mode'] ?? _mode).toString();
      if ((res['provider_spec'] ?? '').toString().isNotEmpty) {
        _providerSpec = res['provider_spec'].toString();
      }
      if ((res['base_url'] ?? '').toString().isNotEmpty) {
        _baseUrl = res['base_url'].toString();
      }
      _appLabel = (res['app_label'] ?? _appLabel).toString();
      _tasks = parsedTasks;
      final err = (res['last_error'] ?? '').toString().trim();
      if (err.isEmpty) {
        _dismissedServerError = '';
      } else if (!silent && err != _dismissedServerError) {
        _errorMessage = err;
      }
      _syncPolling();
      _notify();

      // Announce finished task in background mode & resume listening
      if (wasRunning && !hasRunningTasks) {
        await _onTaskFinished();
      }
    } catch (e) {
      if (_disposed) return;
      _loadingStatus = false;
      if (!silent) {
        _errorMessage = _friendlyError(e);
      }
      _notify();
    }
  }

  Future<void> _onTaskFinished() async {
    final last = latestTask;
    if (last == null) return;
    final tid = int.tryParse((last['task_id'] ?? last['id'] ?? '0').toString()) ?? 0;
    if (tid > 0 && tid == _lastAnnouncedTaskId) return;
    _lastAnnouncedTaskId = tid;

    final st = (last['state'] ?? '').toString().toLowerCase();
    final rawNotes = last['notes'];
    String summary = '';
    if (rawNotes is List && rawNotes.isNotEmpty) {
      summary = rawNotes.last.toString().trim();
    }
    if (st == 'done' || st == 'completed') {
      _statusMessage = summary.isNotEmpty
          ? 'Hoàn tất: $summary'
          : 'Freefall đã hoàn tất tác vụ #$tid';
    } else if (st == 'failed') {
      _errorMessage = summary.isNotEmpty ? summary : 'Tác vụ #$tid thất bại.';
    }
    _notify();

    if ((_backgroundMode || _lastCommandFromVoice) && _voiceSpeakReplies && !_disposed) {
      _lastCommandFromVoice = false;
      final cleanNote = summary.replaceFirst(RegExp(r'^\[Fast-Path\]\s*'), '').trim();
      final spoken = (st == 'done' || st == 'completed')
          ? (cleanNote.isNotEmpty && cleanNote.length <= 160
              ? cleanNote
              : 'Freefall đã thực hiện xong yêu cầu.')
          : 'Freefall gặp lỗi khi thực hiện yêu cầu.';
      await _speakExpressiveReply(spoken);
    }

    if (st == 'done' || st == 'completed') {
      unawaited(loadMemory(silent: true));
    }

    if (_backgroundMode && !_disposed && !isListening && !hasRunningTasks) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (_backgroundMode && !_disposed && !isListening && !hasRunningTasks) {
        await startVoiceListening();
      }
    }
  }

  Future<void> previewVoice() async {
    await _speakExpressiveReply(
      'Xin chào, Freefall đã sẵn sàng dùng giọng VieNeu TTS Rust 48 kilohertz.',
    );
  }

  Future<void> _speakExpressiveReply(String text) async {
    final trimmed = text.trim();
    if (_disposed || trimmed.isEmpty) return;
    try {
      await _voice.speakExpressive(
        trimmed,
        voiceId: state.selectedTtsVoiceId,
        localeId: _voiceLocale,
        synthesizeRemote: (t, v, l) => state.synthesizeSpeech(
          text: t,
          voice: v,
          locale: l,
        ),
      );
    } catch (_) {
      try {
        await _voice.speak(trimmed, localeId: _voiceLocale);
      } catch (_) {}
    }
  }

  Future<void> loadMemory({bool silent = false}) async {
    if (_disposed || !state.isConnected) return;
    if (!silent) {
      _loadingMemory = true;
      _notify();
    }
    try {
      final res = await state.fetchFreefallMemory();
      if (_disposed) return;
      _applyMemoryResponse(res);
    } catch (_) {
      // Older gateway may not yet expose /v1/studio/freefall/memory
    } finally {
      _loadingMemory = false;
      _notify();
    }
  }

  void _applyMemoryResponse(Map<String, dynamic> res) {
    final rawNotes = res['app_notes'];
    final parsedNotes = <String, List<String>>{};
    if (rawNotes is Map) {
      for (final entry in rawNotes.entries) {
        final k = entry.key.toString().trim();
        if (k.isEmpty) continue;
        final v = entry.value;
        if (v is List) {
          final lines = v.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
          if (lines.isNotEmpty) parsedNotes[k] = lines;
        }
      }
    }
    final rawEps = res['episodes'];
    final parsedEps = rawEps is List
        ? rawEps.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
        : const <Map<String, dynamic>>[];
    _appNotes = parsedNotes;
    _episodes = parsedEps;
  }

  Future<bool> addAppNote(String app, String note) async {
    if (_disposed || !state.isConnected) return false;
    try {
      final res = await state.addFreefallAppNote(app: app.trim(), note: note.trim());
      if (_disposed) return false;
      _applyMemoryResponse(res);
      _statusMessage = 'Đã lưu quy tắc cho $app';
      _notify();
      return true;
    } catch (e) {
      if (_disposed) return false;
      _errorMessage = _friendlyError(e);
      _notify();
      return false;
    }
  }

  Future<void> deleteAppNote(String app, int index) async {
    if (_disposed || !state.isConnected) return;
    try {
      final res = await state.deleteFreefallAppNote(app: app, index: index);
      if (_disposed) return;
      _applyMemoryResponse(res);
      _notify();
    } catch (e) {
      if (_disposed) return;
      _errorMessage = _friendlyError(e);
      _notify();
    }
  }

  Future<void> deleteEpisode(String episodeId) async {
    if (_disposed || !state.isConnected) return;
    try {
      final res = await state.deleteFreefallEpisode(episodeId);
      if (_disposed) return;
      _applyMemoryResponse(res);
      _notify();
    } catch (e) {
      if (_disposed) return;
      _errorMessage = _friendlyError(e);
      _notify();
    }
  }

  Future<void> clearMemory({bool includeAppNotes = false}) async {
    if (_disposed || !state.isConnected) return;
    try {
      final res = await state.clearFreefallMemory(includeAppNotes: includeAppNotes);
      if (_disposed) return;
      _applyMemoryResponse(res);
      _statusMessage = 'Đã dọn trí nhớ kinh nghiệm Freefall';
      _notify();
    } catch (e) {
      if (_disposed) return;
      _errorMessage = _friendlyError(e);
      _notify();
    }
  }

  // ── Configuration & Vision Provider Test ──────────────────────────────────

  Future<void> loadConfig({bool silent = false}) async {
    if (_disposed || !state.isConnected) return;
    if (!silent) {
      _loadingConfig = true;
      _notify();
    }
    try {
      final res = await state.fetchFreefallConfig();
      if (_disposed) return;
      _applyConfigResponse(res);
    } catch (e) {
      if (_disposed) return;
      if (!silent) {
        _errorMessage = _friendlyError(e);
      }
    } finally {
      _loadingConfig = false;
      _notify();
    }
  }

  void _applyConfigResponse(Map<String, dynamic> res) {
    final cfg = (res['config'] as Map?)?.cast<String, dynamic>() ?? const {};
    final eng = (res['engine'] as Map?)?.cast<String, dynamic>() ?? const {};
    final rawProvs = res['available_providers'];
    final provs = rawProvs is List
        ? rawProvs.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
        : const <Map<String, dynamic>>[];
    _config = cfg;
    _engineInfo = eng;
    _availableProviders = provs;
    if ((cfg['provider_spec'] ?? '').toString().isNotEmpty) {
      _providerSpec = cfg['provider_spec'].toString();
    }
    if ((cfg['base_url'] ?? '').toString().isNotEmpty) {
      _baseUrl = cfg['base_url'].toString();
    }
    if (cfg['voice_locale'] != null && cfg['voice_locale'].toString().isNotEmpty) {
      _voiceLocale = cfg['voice_locale'].toString();
    }
    if (cfg['voice_auto_run'] is bool) {
      _voiceAutoRun = cfg['voice_auto_run'] as bool;
    }
    if (cfg['voice_speak_replies'] is bool) {
      _voiceSpeakReplies = cfg['voice_speak_replies'] as bool;
    }
  }

  Future<bool> saveConfig(Map<String, dynamic> payload) async {
    if (_disposed || !state.isConnected) return false;
    _savingConfig = true;
    _errorMessage = '';
    _statusMessage = 'Đang lưu cấu hình Freefall…';
    _notify();
    try {
      final res = await state.saveFreefallConfig(payload);
      if (_disposed) return false;
      _applyConfigResponse(res);
      _statusMessage = 'Đã lưu cấu hình Freefall ($_providerSpec)';
      return true;
    } catch (e) {
      if (_disposed) return false;
      _statusMessage = '';
      _errorMessage = _friendlyError(e);
      return false;
    } finally {
      _savingConfig = false;
      _notify();
    }
  }

  Future<List<String>> fetchModels({
    String baseUrl = '',
    String hqProviderId = '',
    String apiKey = '',
  }) async {
    if (_disposed || !state.isConnected) return const [];
    _loadingModels = true;
    _notify();
    try {
      final res = await state.fetchFreefallModels(
        baseUrl: baseUrl,
        hqProviderId: hqProviderId,
        apiKey: apiKey,
      );
      if (_disposed) return const [];
      final raw = res['models'];
      final list = raw is List ? raw.map((e) => e.toString()).toList() : const <String>[];
      _fetchedModels = list;
      if (res['ok'] != true && (res['error'] ?? '').toString().isNotEmpty) {
        _errorMessage = 'Không tải được danh sách model: ${res['error']}';
      } else if (list.isNotEmpty) {
        _statusMessage = 'Đã tải ${list.length} model từ ${res['base_url']}';
      }
      return list;
    } catch (e) {
      if (_disposed) return const [];
      _errorMessage = _friendlyError(e);
      return const [];
    } finally {
      _loadingModels = false;
      _notify();
    }
  }

  Future<Map<String, dynamic>?> testVisionProvider(
    Map<String, dynamic> payload,
  ) async {
    if (_disposed || !state.isConnected) return null;
    _testingProvider = true;
    _testResult = null;
    _errorMessage = '';
    _statusMessage = 'Đang test Vision LLM với ảnh màn hình thật…';
    _notify();
    try {
      final res = await state.testFreefallProvider(payload);
      if (_disposed) return null;
      _testResult = res;
      if (res['ok'] == true) {
        _statusMessage =
            'Vision LLM hoạt động tốt (${res['latency_ms']} ms · ${res['provider_spec']})';
      } else {
        _statusMessage = '';
        _errorMessage = (res['error'] ?? 'Vision LLM không phản hồi.').toString();
      }
      return res;
    } catch (e) {
      if (_disposed) return null;
      _statusMessage = '';
      _errorMessage = _friendlyError(e);
      return null;
    } finally {
      _testingProvider = false;
      _notify();
    }
  }

  // ── Screen Observe, Mode, Run, Stop, Doctor ───────────────────────────────

  Future<void> observeScreen() async {
    if (_observing || !state.isConnected) return;
    _observing = true;
    _errorMessage = '';
    _statusMessage = 'Đang chụp màn hình trực tiếp…';
    _notify();
    try {
      final res = await state.observeFreefall();
      if (_disposed) return;
      final b64 = (res['image_base64'] ?? '').toString();
      Uint8List? bytes;
      if (b64.isNotEmpty) {
        try {
          bytes = base64Decode(b64);
        } catch (_) {}
      }
      final rawTasks = res['tasks'];
      if (rawTasks is List) {
        _tasks = rawTasks
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
      }
      _installed = true;
      _active = res['active'] == true;
      _backendRunning = res['running'] == true;
      _mode = (res['mode'] ?? _mode).toString();
      _appLabel = (res['app_label'] ?? '').toString();
      if (bytes != null) _screenshotBytes = bytes;
      _capturedAt = DateTime.now();
      _statusMessage = _appLabel.isNotEmpty
          ? 'Đã chụp màn hình · $_appLabel'
          : 'Đã cập nhật khung hình màn hình';
      _syncPolling();
    } catch (e) {
      if (_disposed) return;
      _statusMessage = '';
      _errorMessage = _friendlyError(e);
    } finally {
      _observing = false;
      _notify();
    }
  }

  Future<void> selectMode(String targetMode) async {
    if (_switchingMode || targetMode == _mode || !state.isConnected) return;
    _switchingMode = true;
    _errorMessage = '';
    _statusMessage = 'Đang chuyển sang chế độ $targetMode…';
    _notify();
    try {
      final res = await state.setFreefallMode(targetMode);
      if (_disposed) return;
      _active = res['active'] == true;
      _mode = (res['mode'] ?? targetMode).toString();
      _statusMessage = _mode == 'drive'
          ? 'Đã bật Điều khiển thật (Live Drive)'
          : 'Đã chuyển sang Thử an toàn (Dry-run)';
    } catch (e) {
      if (_disposed) return;
      _statusMessage = '';
      _errorMessage = _friendlyError(e);
    } finally {
      _switchingMode = false;
      _notify();
    }
  }

  Future<bool> runCommand({
    required String text,
    List<String>? lines,
    bool replaceActive = false,
    bool fromVoice = false,
  }) async {
    if (_runningCommand || !state.isConnected) return false;
    final cleanText = text.trim();
    if (cleanText.isEmpty && (lines == null || lines.isEmpty)) {
      _errorMessage = 'Hãy nhập hoặc nói yêu cầu để Freefall thực hiện.';
      _notify();
      return false;
    }
    final shouldReplace = replaceActive || hasRunningTasks;
    _lastCommandFromVoice = fromVoice;
    _runningCommand = true;
    _errorMessage = '';
    _statusMessage = lines != null
        ? 'Đang gửi lệnh trực tiếp tới Freefall…'
        : (shouldReplace
            ? 'Đang dừng tác vụ cũ và chạy lệnh mới ($_mode)…'
            : 'Đang giao tác vụ cho Freefall ($_mode)…');
    _notify();
    try {
      final res = await state.runFreefallTask(
        text: cleanText,
        lines: lines,
        mode: _mode,
        replaceActive: shouldReplace,
        fromVoice: fromVoice,
      );
      if (_disposed) return false;
      final result = res['result'];
      final isFastPath = res['fast_path'] == true;
      _active = res['active'] == true;
      _backendRunning = res['running'] == true;
      _mode = (res['mode'] ?? _mode).toString();
      if ((res['provider_spec'] ?? '').toString().isNotEmpty) {
        _providerSpec = res['provider_spec'].toString();
      }
      final shownText = (res['normalized_text'] ?? cleanText).toString();
      if (isFastPath && result is Map) {
        final rawNotes = result['notes'];
        final fpSummary = rawNotes is List && rawNotes.isNotEmpty
            ? rawNotes.last.toString().replaceFirst(RegExp(r'^\[Fast-Path\]\s*'), '').trim()
            : 'Đã thực hiện xong: $shownText';
        _statusMessage = '⚡ $fpSummary';
        _runningCommand = false;
        _notify();
        await loadStatus(silent: true);
        unawaited(loadMemory(silent: true));
        if ((_backgroundMode || fromVoice) && _voiceSpeakReplies && !_disposed) {
          _lastCommandFromVoice = false;
          await _speakExpressiveReply(fpSummary);
        }
        if (_backgroundMode && !_disposed && !isListening && !hasRunningTasks) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
          if (_backgroundMode && !_disposed && !isListening && !hasRunningTasks) {
            await startVoiceListening();
          }
        }
        return true;
      }
      _statusMessage = result is Map && (result['task_id'] ?? result['id']) != null
          ? 'Đang thực thi #${result['task_id'] ?? result['id']}: $shownText'
          : 'Freefall đã nhận lệnh thành công';
      _runningCommand = false;
      _notify();
      await loadStatus(silent: true);
      return true;
    } catch (e) {
      if (_disposed) return false;
      _runningCommand = false;
      _lastCommandFromVoice = false;
      _statusMessage = '';
      _errorMessage = _friendlyError(e);
      _notify();
      await loadStatus(silent: true);
      return false;
    }
  }

  Future<void> emergencyStop({bool force = false}) async {
    if (_stopping || !state.isConnected) return;
    _stopping = true;
    _errorMessage = '';
    _statusMessage = force
        ? 'Đang ngắt tiến trình Freefall về 0 MB RAM…'
        : 'Đang dừng khẩn cấp Freefall…';
    _notify();
    try {
      final res = await state.stopFreefall(force: force);
      if (_disposed) return;
      _active = res['active'] == true;
      _backendRunning = res['running'] == true;
      _statusMessage = _active
          ? 'Đã dừng toàn bộ tác vụ Freefall'
          : 'Đã dừng & giải phóng tiến trình Freefall (0 MB RAM)';
      _stopping = false;
      _notify();
      await loadStatus(silent: true);
    } catch (e) {
      if (_disposed) return;
      _stopping = false;
      _statusMessage = '';
      _errorMessage = _friendlyError(e);
      _notify();
    }
  }

  Future<void> runDoctor() async {
    if (_runningDoctor || !state.isConnected) return;
    _runningDoctor = true;
    _errorMessage = '';
    _statusMessage = 'Đang kiểm tra quyền hệ thống & sức khỏe Freefall…';
    _notify();
    try {
      final res = await state.runFreefallDoctor();
      if (_disposed) return;
      _installed = res['installed'] != false;
      _doctorOutput = (res['output'] ?? '').toString().trim();
      _statusMessage = res['ok'] == true
          ? 'Kiểm tra Freefall hoàn tất (Sẵn sàng)'
          : 'Kiểm tra Freefall phát hiện mục cần xử lý';
    } catch (e) {
      if (_disposed) return;
      _statusMessage = '';
      _errorMessage = _friendlyError(e);
    } finally {
      _runningDoctor = false;
      _notify();
    }
  }

  Future<bool> attachScreenshotToChat() async {
    final bytes = _screenshotBytes;
    if (bytes == null || bytes.isEmpty) return false;
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final file = File('${Directory.systemTemp.path}/freefall_screen_$ts.jpg');
      await file.writeAsBytes(bytes, flush: true);
      state.addPendingAttachment(
        AgentPendingAttachment(
          id: 'freefall_$ts',
          filename: 'freefall_screen_$ts.jpg',
          localPath: file.path,
          sizeBytes: bytes.length,
          isImage: true,
        ),
      );
      return true;
    } catch (e) {
      _errorMessage = 'Không thể lưu ảnh đính kèm: $e';
      _notify();
      return false;
    }
  }

  // ── Hands-Free Voice & Background Mode ────────────────────────────────────

  Future<void> setBackgroundMode(bool enabled) async {
    if (_disposed) return;
    _backgroundMode = enabled;
    if (enabled) {
      _statusMessage = 'Chế độ chạy nền đang bật · Nói lệnh bất kỳ lúc nào';
      _notify();
      await startVoiceListening();
    } else {
      await stopVoiceListening(commit: false);
      _statusMessage = 'Đã tắt chế độ chạy nền Freefall';
      _notify();
    }
  }

  Future<bool> startVoiceListening() async {
    if (_disposed) return false;
    _cancelSilenceTimer();
    _liveTranscript = '';
    _lastTranscriptSeen = '';
    _voiceSessionActive = true;
    _errorMessage = '';
    _notify();
    final ok = await _voice.start(localeId: _voiceLocale);
    if (!ok && !_disposed) {
      _voiceSessionActive = false;
      _errorMessage = voiceError.isNotEmpty
          ? voiceError
          : 'Không thể bật micro. Hãy cấp quyền Microphone & Speech Recognition cho HQ AI Studio.';
      _notify();
    }
    return ok;
  }

  Future<void> stopVoiceListening({bool commit = true}) async {
    _cancelSilenceTimer();
    if (_voice.isCaptureMode && _voice.isListening) {
      if (commit) {
        await _voice.finishCapture();
      } else {
        _voiceSessionActive = false;
        await _voice.cancel();
      }
      _notify();
      return;
    }
    final spoken = _liveTranscript.trim();
    _voiceSessionActive = false;
    await _voice.stop(discardLateEvents: !commit);
    if (commit && spoken.isNotEmpty) {
      await _handleSpokenCommand(spoken);
    }
    _notify();
  }

  Future<void> toggleVoiceListening() async {
    if (isListening) {
      await stopVoiceListening(commit: true);
    } else {
      await startVoiceListening();
    }
  }

  Future<void> openVoiceSystemSettings() => _voice.openSettings();

  void _cancelSilenceTimer() {
    _silenceTimer?.cancel();
    _silenceTimer = null;
  }

  void _onVoiceChanged() {
    if (_disposed) return;
    if (_voiceSessionActive && _voice.transcript.trim().isNotEmpty) {
      final t = _voice.transcript.trim();
      if (t != _lastTranscriptSeen) {
        _lastTranscriptSeen = t;
        _liveTranscript = t;
        if (_voiceAutoRun || _backgroundMode) {
          _cancelSilenceTimer();
          _silenceTimer = Timer(silenceAutoSendDuration, () {
            if (_disposed || !_voiceSessionActive) return;
            unawaited(stopVoiceListening(commit: true));
          });
        }
      }
    }

    // Batch capture STT (Windows Whisper `/v1/stt`) delivers final transcript after listening stops
    if (_voiceSessionActive &&
        !_voice.isListening &&
        !_voice.isStarting &&
        !_voice.isTranscribing) {
      _voiceSessionActive = false;
      _cancelSilenceTimer();
      final finalSpoken = (_voice.transcript.trim().isNotEmpty
              ? _voice.transcript.trim()
              : _liveTranscript.trim());
      if (finalSpoken.isNotEmpty && (_voiceAutoRun || _backgroundMode)) {
        unawaited(_handleSpokenCommand(finalSpoken));
      } else if (_voice.errorMessage != null && _voice.errorMessage!.trim().isNotEmpty) {
        _errorMessage = _voice.errorMessage!.trim();
      }
    }
    _notify();
  }

  Future<void> _handleSpokenCommand(String spoken) async {
    final lower = spoken.toLowerCase().trim();
    if (lower.isEmpty) return;
    _liveTranscript = '';
    if (lower == 'dừng lại' ||
        lower == 'dừng' ||
        lower == 'stop' ||
        lower == 'hủy' ||
        lower == 'dừng freefall') {
      await emergencyStop(force: false);
      return;
    }
    await runCommand(text: spoken, replaceActive: true, fromVoice: true);
  }

  String _friendlyError(Object err) {
    final raw = err.toString().replaceFirst('Exception: ', '').trim();
    if (raw.contains('404')) {
      return 'Máy chủ Gateway hiện tại chưa cập nhật API Freefall (cần nạp lại Gateway v2.29.9+).';
    }
    return raw;
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    _silenceTimer?.cancel();
    _voice.removeListener(_onVoiceChanged);
    _voice.dispose();
    super.dispose();
  }
}
