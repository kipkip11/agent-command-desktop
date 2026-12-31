import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'desktop_voice_transport.dart';

/// Metadata for a selectable expressive voice option (VieNeu-TTS v3 Turbo, Edge Neural, or iOS local).
class AgentVoiceOption {
  const AgentVoiceOption({
    required this.id,
    required this.name,
    required this.provider,
    required this.subtitle,
    this.locale = 'vi-VN',
  });

  final String id;
  final String name;
  final String provider;
  final String subtitle;
  final String locale;

  factory AgentVoiceOption.fromJson(Map<String, dynamic> json) {
    return AgentVoiceOption(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? json['id'] ?? '').toString(),
      provider: (json['provider'] ?? 'vieneu').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      locale: (json['locale'] ?? 'vi-VN').toString(),
    );
  }
}

/// Curated default expressive voices matching Gateway's VieNeu-TTS v3 Turbo + Edge Neural catalog.
const List<AgentVoiceOption> kDefaultExpressiveVoices = <AgentVoiceOption>[
  AgentVoiceOption(
    id: 'vieneu:Trúc Ly',
    name: 'Trúc Ly',
    provider: 'vieneu',
    subtitle: 'Nữ · Miền Bắc · Tự nhiên (48kHz)',
  ),
  AgentVoiceOption(
    id: 'vieneu:Ngọc Huyền',
    name: 'Ngọc Huyền',
    provider: 'vieneu',
    subtitle: 'Nữ · Miền Bắc · Truyền cảm (48kHz)',
  ),
  AgentVoiceOption(
    id: 'vieneu:Hải Đăng',
    name: 'Hải Đăng',
    provider: 'vieneu',
    subtitle: 'Nam · Miền Bắc · Tự nhiên (48kHz)',
  ),
  AgentVoiceOption(
    id: 'vieneu:Thiện Minh',
    name: 'Thiện Minh',
    provider: 'vieneu',
    subtitle: 'Nam · Miền Bắc · Kể chuyện (48kHz)',
  ),
  AgentVoiceOption(
    id: 'vieneu:Mỹ Duyên',
    name: 'Mỹ Duyên',
    provider: 'vieneu',
    subtitle: 'Nữ · Miền Nam · Kể chuyện (48kHz)',
  ),
  AgentVoiceOption(
    id: 'vieneu:Thùy Dung',
    name: 'Thùy Dung',
    provider: 'vieneu',
    subtitle: 'Nữ · Miền Nam · Rõ ràng (48kHz)',
  ),
  AgentVoiceOption(
    id: 'vieneu:Thái Sơn',
    name: 'Thái Sơn',
    provider: 'vieneu',
    subtitle: 'Nam · Miền Nam · Kể chuyện (48kHz)',
  ),
  AgentVoiceOption(
    id: 'vieneu:Adam',
    name: 'Adam',
    provider: 'vieneu',
    subtitle: 'Nam · Miền Nam · Tự nhiên (48kHz)',
  ),
  AgentVoiceOption(
    id: 'vieneu:Ngọc Trân',
    name: 'Ngọc Trân',
    provider: 'vieneu',
    subtitle: 'Nữ · Miền Trung · Tự nhiên (48kHz)',
  ),
  AgentVoiceOption(
    id: 'vieneu:Quang Sơn',
    name: 'Quang Sơn',
    provider: 'vieneu',
    subtitle: 'Nam · Miền Trung · Tự nhiên (48kHz)',
  ),
  AgentVoiceOption(
    id: 'edge:vi-VN-HoaiMyNeural',
    name: 'Hoài My (Edge)',
    provider: 'edge',
    subtitle: 'Nữ · Miền Bắc · Neural nhanh',
  ),
  AgentVoiceOption(
    id: 'edge:vi-VN-NamMinhNeural',
    name: 'Nam Minh (Edge)',
    provider: 'edge',
    subtitle: 'Nam · Miền Bắc · Trầm ấm',
  ),
  AgentVoiceOption(
    id: 'edge:en-US-AndrewMultilingualNeural',
    name: 'Andrew (Song ngữ)',
    provider: 'edge',
    subtitle: 'Nam · Quốc tế · Việt–Anh',
    locale: 'en-US',
  ),
  AgentVoiceOption(
    id: 'ios:native',
    name: 'Giọng hệ thống cục bộ',
    provider: 'ios',
    subtitle: 'Offline trên macOS / Windows · Không qua máy chủ',
  ),
];

/// Abstraction over the native iOS speech recognition & audio playback platform channels.
/// Allows clean unit and widget testing without native channel mocks.
abstract class AgentVoiceTransport {
  Stream<dynamic> get events;

  Future<Map<String, dynamic>> startListening({required String locale});

  Future<void> stopListening();

  Future<void> cancelListening();

  Future<Map<String, dynamic>> speak({
    required String text,
    required String locale,
    double? rate,
  });

  Future<Map<String, dynamic>> playAudio({required Uint8List bytes});

  Future<void> stopSpeaking();

  Future<void> openSettings();
}

/// Default iOS MethodChannel + EventChannel transport backed by `AgentVoicePlugin.swift`.
class MethodChannelAgentVoiceTransport implements AgentVoiceTransport {
  MethodChannelAgentVoiceTransport({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel('com.hoangquoc.hub/agent_voice'),
        _eventChannel = eventChannel ??
            const EventChannel('com.hoangquoc.hub/agent_voice_events');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  Stream<dynamic>? _eventsStream;

  @override
  Stream<dynamic> get events =>
      _eventsStream ??= _eventChannel.receiveBroadcastStream();

  @override
  Future<Map<String, dynamic>> startListening({required String locale}) async {
    final result = await _methodChannel.invokeMethod<dynamic>(
      'startListening',
      <String, dynamic>{'locale': locale},
    );
    if (result is Map) {
      return Map<String, dynamic>.from(result);
    }
    return const <String, dynamic>{'ok': true};
  }

  @override
  Future<void> stopListening() async {
    await _methodChannel.invokeMethod<dynamic>('stopListening');
  }

  @override
  Future<void> cancelListening() async {
    await _methodChannel.invokeMethod<dynamic>('cancelListening');
  }

  @override
  Future<Map<String, dynamic>> speak({
    required String text,
    required String locale,
    double? rate,
  }) async {
    final result = await _methodChannel.invokeMethod<dynamic>(
      'speak',
      <String, dynamic>{
        'text': text,
        'locale': locale,
        if (rate != null) 'rate': rate,
      },
    );
    if (result is Map) {
      return Map<String, dynamic>.from(result);
    }
    return const <String, dynamic>{'ok': true};
  }

  @override
  Future<Map<String, dynamic>> playAudio({required Uint8List bytes}) async {
    final result = await _methodChannel.invokeMethod<dynamic>(
      'playAudio',
      <String, dynamic>{'bytes': bytes},
    );
    if (result is Map) {
      return Map<String, dynamic>.from(result);
    }
    return const <String, dynamic>{'ok': true};
  }

  @override
  Future<void> stopSpeaking() async {
    await _methodChannel.invokeMethod<dynamic>('stopSpeaking');
  }

  @override
  Future<void> openSettings() async {
    await _methodChannel.invokeMethod<dynamic>('openSettings');
  }
}

/// Manages real-time speech-to-text voice command capture for the AI Agent composer.
class AgentVoiceService extends ChangeNotifier {
  AgentVoiceService({
    AgentVoiceTransport? transport,
    String initialLocaleId = localeVi,
    this.maxDurationSeconds = 58,
  })  : _transport = transport ?? DesktopAgentVoiceTransport(),
        _localeId = initialLocaleId;

  static const String localeVi = 'vi-VN';
  static const String localeEn = 'en-US';

  final AgentVoiceTransport _transport;
  final int maxDurationSeconds;

  StreamSubscription<dynamic>? _eventSub;
  Timer? _elapsedTimer;

  bool _isListening = false;
  bool _isStarting = false;
  bool _isTranscribing = false;
  bool _isCaptureMode = false;
  bool _isSpeaking = false;
  bool _disposed = false;
  bool _ignoreEvents = false;
  double _soundLevel = 0.0;
  String _localeId;
  int _elapsedSeconds = 0;
  String _transcript = '';
  String _speakingText = '';
  String? _errorMessage;
  bool _isPermissionError = false;
  bool _isNoMicError = false;
  Completer<void>? _speakCompleter;

  bool get isListening => _isListening;
  bool get isStarting => _isStarting;
  bool get isTranscribing => _isTranscribing;
  bool get isCaptureMode => _isCaptureMode;
  bool get isSpeaking => _isSpeaking;
  double get soundLevel => _soundLevel;
  String get localeId => _localeId;
  String get shortLocaleLabel =>
      _localeId.toLowerCase().startsWith('en') ? 'EN' : 'VI';
  int get elapsedSeconds => _elapsedSeconds;
  String get transcript => _transcript;
  String get speakingText => _speakingText;
  String? get errorMessage => _errorMessage;
  bool get isPermissionError => _isPermissionError;
  bool get isNoMicError => _isNoMicError;

  String get formattedElapsed {
    final mins = _elapsedSeconds ~/ 60;
    final secs = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  void _ensureEventSubscription() {
    if (_eventSub != null) return;
    _eventSub = _transport.events.listen(
      _handleEvent,
      onError: _handleStreamError,
      cancelOnError: false,
    );
  }

  Future<bool> start({String? localeId}) async {
    if (_disposed || _isStarting) return false;
    if (localeId != null && localeId.trim().isNotEmpty) {
      _localeId = localeId.trim();
    }

    _isStarting = true;
    _isTranscribing = false;
    _isCaptureMode = false;
    _ignoreEvents = false;
    _errorMessage = null;
    _isPermissionError = false;
    _isNoMicError = false;
    _transcript = '';
    _soundLevel = 0.0;
    _elapsedSeconds = 0;
    if (_isSpeaking) {
      _completeSpeaking();
      _isSpeaking = false;
      _speakingText = '';
    }
    _notify();

    try {
      _ensureEventSubscription();
      final res = await _transport.startListening(locale: _localeId);
      if (_disposed) return false;
      final resolvedLocale = res['locale']?.toString();
      if (resolvedLocale != null && resolvedLocale.isNotEmpty) {
        _localeId = resolvedLocale;
      }
      _isCaptureMode = res['mode']?.toString() == 'capture';
      _isStarting = false;
      _isListening = true;
      _startElapsedTimer();
      _notify();
      return true;
    } on PlatformException catch (e) {
      if (_disposed) return false;
      _isStarting = false;
      _isListening = false;
      _stopElapsedTimer();
      _isPermissionError = e.code == 'PERMISSION_DENIED_SPEECH' ||
          e.code == 'PERMISSION_DENIED_MIC';
      _isNoMicError = e.code == 'NO_MICROPHONE_DEVICE' ||
          e.code == 'MIC_FORMAT_INVALID' ||
          e.code == 'AUDIO_FORMAT_INVALID';
      _errorMessage = (e.message != null && e.message!.trim().isNotEmpty)
          ? e.message!.trim()
          : 'Không thể bắt đầu nhận diện giọng nói (${e.code}).';
      _notify();
      return false;
    } on MissingPluginException {
      if (_disposed) return false;
      _isStarting = false;
      _isListening = false;
      _isTranscribing = false;
      _stopElapsedTimer();
      _isPermissionError = false;
      _errorMessage =
          'Không tìm thấy trình điều khiển nhận diện giọng nói trên thiết bị này.';
      _notify();
      return false;
    } catch (e) {
      if (_disposed) return false;
      _isStarting = false;
      _isListening = false;
      _stopElapsedTimer();
      _isPermissionError = false;
      _errorMessage = 'Lỗi kích hoạt giọng nói: $e';
      _notify();
      return false;
    }
  }

  /// Stops microphone capture and keeps the event channel open so batch STT
  /// (e.g. Windows native mic -> Hub Whisper `/v1/stt`) can deliver the final transcript.
  Future<void> finishCapture() async {
    if (_disposed || !_isListening) return;
    _isStarting = false;
    _isTranscribing = true;
    _soundLevel = 0.0;
    _stopElapsedTimer();
    _notify();

    try {
      await _transport.stopListening();
    } catch (_) {}
  }

  Future<void> stop({bool discardLateEvents = false}) async {
    if (_disposed) return;
    if (discardLateEvents) {
      _ignoreEvents = true;
    }
    _isStarting = false;
    _isListening = false;
    _isTranscribing = false;
    _soundLevel = 0.0;
    _stopElapsedTimer();
    _notify();

    try {
      await _transport.stopListening();
    } catch (_) {}
  }

  Future<void> cancel() async {
    if (_disposed) return;
    _ignoreEvents = true;
    _isStarting = false;
    _isListening = false;
    _isTranscribing = false;
    _soundLevel = 0.0;
    _transcript = '';
    _elapsedSeconds = 0;
    _stopElapsedTimer();
    _notify();

    try {
      await _transport.cancelListening();
    } catch (_) {}
  }

  /// Speaks [text] aloud via native iOS `AVSpeechSynthesizer` and completes
  /// when playback finishes or is interrupted by [stopSpeaking] / [start].
  Future<bool> speak(
    String text, {
    String? localeId,
    double? rate,
  }) async {
    final trimmed = text.trim();
    if (_disposed || trimmed.isEmpty) return false;

    if (_isListening || _isStarting) {
      await cancel();
    }
    if (_isSpeaking) {
      await stopSpeaking();
    }

    final targetLocale = (localeId != null && localeId.trim().isNotEmpty)
        ? localeId.trim()
        : _localeId;
    _ignoreEvents = false;
    _errorMessage = null;
    _isPermissionError = false;
    _speakingText = trimmed;
    _isSpeaking = true;
    final completer = Completer<void>();
    _speakCompleter = completer;
    _notify();

    try {
      _ensureEventSubscription();
      final res = await _transport.speak(
        text: trimmed,
        locale: targetLocale,
        rate: rate,
      );
      if (_disposed) return false;
      if (res['skipped'] == true) {
        _isSpeaking = false;
        _speakingText = '';
        _completeSpeaking();
        _notify();
        return false;
      }
      await completer.future;
      return !_disposed;
    } on PlatformException catch (e) {
      if (_disposed) return false;
      _isSpeaking = false;
      _speakingText = '';
      _completeSpeaking();
      _errorMessage = (e.message != null && e.message!.trim().isNotEmpty)
          ? e.message!.trim()
          : 'Không thể phát giọng nói (${e.code}).';
      _notify();
      return false;
    } on MissingPluginException {
      if (_disposed) return false;
      _isSpeaking = false;
      _speakingText = '';
      _completeSpeaking();
      _errorMessage = 'Phát giọng nói chỉ khả dụng trên thiết bị iOS.';
      _notify();
      return false;
    } catch (e) {
      if (_disposed) return false;
      _isSpeaking = false;
      _speakingText = '';
      _completeSpeaking();
      _errorMessage = 'Lỗi phát giọng nói: $e';
      _notify();
      return false;
    }
  }

  /// Plays synthesized neural audio bytes (MP3/WAV) directly from memory via native iOS `AVAudioPlayer`.
  Future<bool> playAudioBytes(
    Uint8List bytes, {
    String transcriptHint = '',
  }) async {
    if (_disposed || bytes.isEmpty) return false;

    if (_isListening || _isStarting) {
      await cancel();
    }
    if (_isSpeaking) {
      await stopSpeaking();
    }

    _ignoreEvents = false;
    _errorMessage = null;
    _isPermissionError = false;
    _speakingText = transcriptHint.trim();
    _isSpeaking = true;
    final completer = Completer<void>();
    _speakCompleter = completer;
    _notify();

    try {
      _ensureEventSubscription();
      await _transport.playAudio(bytes: bytes);
      if (_disposed) return false;
      await completer.future;
      return !_disposed;
    } on PlatformException {
      if (_disposed) return false;
      _isSpeaking = false;
      _speakingText = '';
      _completeSpeaking();
      _notify();
      return false;
    } on MissingPluginException {
      if (_disposed) return false;
      _isSpeaking = false;
      _speakingText = '';
      _completeSpeaking();
      _notify();
      return false;
    } catch (_) {
      if (_disposed) return false;
      _isSpeaking = false;
      _speakingText = '';
      _completeSpeaking();
      _notify();
      return false;
    }
  }

  /// Speaks [text] using expressive remote neural TTS (VieNeu-TTS v3 Turbo / Edge Neural)
  /// when available, automatically falling back to native iOS `AVSpeechSynthesizer` if
  /// offline, disabled, or `ios:native` is selected.
  Future<bool> speakExpressive(
    String text, {
    required Future<Uint8List?> Function(
      String text,
      String voiceId,
      String locale,
    ) synthesizeRemote,
    String voiceId = 'vieneu:Trúc Ly',
    String? localeId,
  }) async {
    final trimmed = text.trim();
    if (_disposed || trimmed.isEmpty) return false;
    final targetLocale = (localeId != null && localeId.trim().isNotEmpty)
        ? localeId.trim()
        : _localeId;

    if (voiceId != 'ios:native') {
      try {
        final audioBytes = await synthesizeRemote(trimmed, voiceId, targetLocale);
        if (_disposed) return false;
        if (audioBytes != null && audioBytes.isNotEmpty) {
          final played = await playAudioBytes(
            audioBytes,
            transcriptHint: trimmed,
          );
          if (played) return true;
        }
      } catch (_) {}
    }
    if (_disposed) return false;
    return speak(trimmed, localeId: targetLocale);
  }

  Future<void> stopSpeaking() async {
    if (_disposed) return;
    final wasSpeaking = _isSpeaking;
    _isSpeaking = false;
    _speakingText = '';
    _completeSpeaking();
    if (wasSpeaking) {
      _notify();
    }
    try {
      await _transport.stopSpeaking();
    } catch (_) {}
  }

  void _completeSpeaking() {
    final c = _speakCompleter;
    _speakCompleter = null;
    if (c != null && !c.isCompleted) {
      c.complete();
    }
  }

  /// Toggles between Vietnamese (`vi-VN`) and English (`en-US`).
  /// If currently listening, stops and restarts with the new locale.
  Future<bool> toggleLocale() async {
    final nextLocale =
        _localeId.toLowerCase().startsWith('en') ? localeVi : localeEn;
    _localeId = nextLocale;
    _notify();
    if (_isListening) {
      await cancel();
      return start(localeId: nextLocale);
    }
    return true;
  }

  Future<void> openSettings() async {
    try {
      await _transport.openSettings();
    } catch (_) {}
  }

  void clearError() {
    if (_errorMessage == null && !_isPermissionError && !_isNoMicError) return;
    _errorMessage = null;
    _isPermissionError = false;
    _isNoMicError = false;
    _notify();
  }

  void _startElapsedTimer() {
    _stopElapsedTimer();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || !_isListening) {
        _stopElapsedTimer();
        return;
      }
      _elapsedSeconds += 1;
      if (_elapsedSeconds >= maxDurationSeconds) {
        unawaited(stop());
        return;
      }
      _notify();
    });
  }

  void _stopElapsedTimer() {
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
  }

  void _handleEvent(dynamic raw) {
    if (_disposed || _ignoreEvents || raw is! Map) return;
    final type = raw['type']?.toString();
    switch (type) {
      case 'result':
        final text = raw['text']?.toString() ?? '';
        final isFinal = raw['isFinal'] == true;
        if (text != _transcript) {
          _transcript = text;
          _notify();
        }
        if (isFinal && (_isListening || _isTranscribing)) {
          _isListening = false;
          _isTranscribing = false;
          _soundLevel = 0.0;
          _stopElapsedTimer();
          _notify();
        }
        break;
      case 'level':
        if (!_isListening || _isTranscribing) return;
        final rawLevel = raw['level'];
        final parsed = rawLevel is num ? rawLevel.toDouble() : 0.0;
        final clamped = parsed.clamp(0.0, 1.0);
        if ((clamped - _soundLevel).abs() >= 0.02) {
          _soundLevel = clamped;
          _notify();
        }
        break;
      case 'status':
        final status = raw['status']?.toString();
        if (status == 'listening') {
          final loc = raw['locale']?.toString();
          if (loc != null && loc.isNotEmpty) {
            _localeId = loc;
          }
          _isTranscribing = false;
          if (!_isListening) {
            _isListening = true;
            _isStarting = false;
            _startElapsedTimer();
          }
          _notify();
        } else if (status == 'transcribing') {
          _isTranscribing = true;
          _isStarting = false;
          _soundLevel = 0.0;
          _stopElapsedTimer();
          _notify();
        } else if (status == 'stopped' || status == 'cancelled') {
          if (_isListening || _isTranscribing || _soundLevel != 0.0) {
            _isListening = false;
            _isStarting = false;
            _isTranscribing = false;
            _soundLevel = 0.0;
            _stopElapsedTimer();
            _notify();
          }
        }
        break;
      case 'tts':
        final status = raw['status']?.toString();
        if (status == 'started') {
          if (!_isSpeaking) {
            _isSpeaking = true;
            _notify();
          }
        } else if (status == 'finished' || status == 'cancelled') {
          final changed = _isSpeaking || _speakingText.isNotEmpty;
          _isSpeaking = false;
          _speakingText = '';
          _completeSpeaking();
          if (changed) {
            _notify();
          }
        }
        break;
      case 'error':
        final code = raw['code']?.toString() ?? '';
        final message = raw['message']?.toString() ?? 'Lỗi nhận diện giọng nói.';
        _isListening = false;
        _isStarting = false;
        _isTranscribing = false;
        _soundLevel = 0.0;
        _stopElapsedTimer();
        _isPermissionError = code == 'PERMISSION_DENIED_SPEECH' ||
            code == 'PERMISSION_DENIED_MIC';
        _isNoMicError = code == 'NO_MICROPHONE_DEVICE' ||
            code == 'MIC_FORMAT_INVALID' ||
            code == 'AUDIO_FORMAT_INVALID';
        _errorMessage = message;
        _notify();
        break;
    }
  }

  void _handleStreamError(Object error) {
    if (_disposed || _ignoreEvents) return;
    _isListening = false;
    _isStarting = false;
    _soundLevel = 0.0;
    _stopElapsedTimer();
    _errorMessage = error is PlatformException
        ? (error.message ?? 'Lỗi luồng nhận diện giọng nói.')
        : 'Lỗi kết nối micro: $error';
    _notify();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stopElapsedTimer();
    _completeSpeaking();
    if (_isListening) {
      unawaited(_transport.cancelListening().catchError((_) {}));
    }
    if (_isSpeaking) {
      unawaited(_transport.stopSpeaking().catchError((_) {}));
    }
    unawaited(_eventSub?.cancel());
    _eventSub = null;
    super.dispose();
  }
}
