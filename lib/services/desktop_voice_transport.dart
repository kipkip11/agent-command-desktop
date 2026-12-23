import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'agent_voice_service.dart';

/// Cross-platform desktop implementation of [AgentVoiceTransport] for macOS & Windows.
///
/// - **macOS**: Uses native `AgentVoicePlugin.swift` (`SFSpeechRecognizer` + `AVAudioEngine` +
///   `AVAudioPlayer` + `AVSpeechSynthesizer`) over `com.hoangquoc.hub/agent_voice`.
/// - **Windows**: Uses native Win32 C++ `agent_voice_plugin.cpp` (`winmm.lib` 16kHz PCM mic capture
///   with real-time audio level & smart silence VAD) over `com.hoangquoc.hub/agent_voice`, then
///   transcribes captured WAV audio via Hub Gateway `POST /v1/stt` (faster-whisper on Mac mini Hub)
///   and plays back expressive TTS audio with standard `type: 'tts'` lifecycle events.
class DesktopAgentVoiceTransport implements AgentVoiceTransport {
  DesktopAgentVoiceTransport({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    http.Client? httpClient,
  })  : _methodChannel = methodChannel ??
            const MethodChannel('com.hoangquoc.hub/agent_voice'),
        _eventChannel = eventChannel ??
            const EventChannel('com.hoangquoc.hub/agent_voice_events'),
        _http = httpClient ?? http.Client();

  static String _gatewayBaseUrl = '';
  static String _gatewayToken = '';
  static String _hubBaseUrl = '';
  static String _hubToken = '';

  /// Updates the active Gateway & Hub credentials so both [VoiceConversationSheet]
  /// and the chat composer mic button can call `POST /v1/stt` seamlessly.
  static void updateGatewayCredentials({
    required String baseUrl,
    required String token,
    String hubUrl = '',
    String hubToken = '',
  }) {
    _gatewayBaseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    _gatewayToken = token.trim();
    _hubBaseUrl = hubUrl.trim().replaceAll(RegExp(r'/+$'), '');
    _hubToken = hubToken.trim();
  }

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final http.Client _http;
  final StreamController<dynamic> _eventsController =
      StreamController<dynamic>.broadcast();

  StreamSubscription<dynamic>? _nativeEventSub;
  Process? _activeProcess;
  File? _activeTempFile;
  int _playbackToken = 0;
  int _sttToken = 0;

  @override
  Stream<dynamic> get events {
    _ensureNativeEventSubscription();
    return _eventsController.stream;
  }

  void _ensureNativeEventSubscription() {
    if (_nativeEventSub != null) return;
    try {
      _nativeEventSub = _eventChannel.receiveBroadcastStream().listen(
        _handleNativeEvent,
        onError: (Object err) {
          if (!_eventsController.isClosed) {
            _eventsController.addError(err);
          }
        },
        cancelOnError: false,
      );
    } catch (_) {
      // Running in headless widget tests without native event channel.
    }
  }

  void _handleNativeEvent(dynamic raw) {
    if (_eventsController.isClosed) return;
    if (raw is Map && raw['type']?.toString() == 'audioRecorded') {
      final rawBytes = raw['bytes'];
      final locale = raw['locale']?.toString() ?? 'vi-VN';
      if (rawBytes is Uint8List && rawBytes.isNotEmpty) {
        final token = ++_sttToken;
        unawaited(_transcribeRecordedAudio(rawBytes, locale: locale, token: token));
      } else {
        _eventsController.add(const <String, dynamic>{
          'type': 'status',
          'status': 'stopped',
        });
      }
      return;
    }
    _eventsController.add(raw);
  }

  (String, String) _resolveSttEndpoint() {
    // Prefer direct Hub root URL when logged into a synced account (Hub M4 runs Whisper fast locally).
    if (_hubBaseUrl.isNotEmpty && _hubToken.isNotEmpty) {
      return (_hubBaseUrl, _hubToken);
    }
    if (_gatewayBaseUrl.isNotEmpty && _gatewayToken.isNotEmpty) {
      final relayIdx = _gatewayBaseUrl.indexOf('/relay/');
      if (relayIdx > 0) {
        return (_gatewayBaseUrl.substring(0, relayIdx), _gatewayToken);
      }
      return (_gatewayBaseUrl, _gatewayToken);
    }
    return ('', '');
  }

  Future<void> _transcribeRecordedAudio(
    Uint8List wavBytes, {
    required String locale,
    required int token,
  }) async {
    final (baseUrl, authToken) = _resolveSttEndpoint();
    if (baseUrl.isEmpty || authToken.isEmpty) {
      if (token != _sttToken || _eventsController.isClosed) return;
      _eventsController.add(const <String, dynamic>{
        'type': 'error',
        'code': 'STT_NOT_CONNECTED',
        'message':
            'Chưa kết nối tới Hub Gateway để nhận diện giọng nói. Hãy đăng nhập tài khoản hoặc kiểm tra kết nối máy chủ.',
      });
      return;
    }

    try {
      final uri = Uri.parse(
        '$baseUrl/v1/stt?locale=${Uri.encodeQueryComponent(locale)}',
      );
      final resp = await _http
          .post(
            uri,
            headers: <String, String>{
              'Authorization': 'Bearer $authToken',
              'Content-Type': 'audio/wav',
            },
            body: wavBytes,
          )
          .timeout(const Duration(seconds: 28));

      if (token != _sttToken || _eventsController.isClosed) return;

      if (resp.statusCode != 200) {
        String detail = 'Lỗi máy chủ nhận diện giọng nói (HTTP ${resp.statusCode})';
        try {
          final decoded = jsonDecode(resp.body);
          if (decoded is Map && decoded['detail'] != null) {
            detail = decoded['detail'].toString();
          }
        } catch (_) {}
        _eventsController.add(<String, dynamic>{
          'type': 'error',
          'code': 'STT_HTTP_${resp.statusCode}',
          'message': detail,
        });
        return;
      }

      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      final text =
          (decoded is Map ? decoded['text']?.toString() : null)?.trim() ?? '';
      if (text.isNotEmpty) {
        _eventsController.add(<String, dynamic>{
          'type': 'result',
          'text': text,
          'isFinal': true,
        });
      }
      _eventsController.add(const <String, dynamic>{
        'type': 'status',
        'status': 'stopped',
      });
    } on TimeoutException {
      if (token != _sttToken || _eventsController.isClosed) return;
      _eventsController.add(const <String, dynamic>{
        'type': 'error',
        'code': 'STT_TIMEOUT',
        'message': 'Quá thời gian nhận diện giọng nói. Hãy thử nói ngắn gọn hơn hoặc kiểm tra mạng.',
      });
    } catch (e) {
      if (token != _sttToken || _eventsController.isClosed) return;
      _eventsController.add(<String, dynamic>{
        'type': 'error',
        'code': 'STT_FAILED',
        'message': 'Không thể nhận diện giọng nói qua Gateway: $e',
      });
    }
  }

  @override
  Future<Map<String, dynamic>> startListening({required String locale}) async {
    await stopSpeaking();
    _ensureNativeEventSubscription();
    _sttToken++;

    final result = await _methodChannel.invokeMethod<dynamic>(
      'startListening',
      <String, dynamic>{'locale': locale},
    );
    if (result is Map) {
      return Map<String, dynamic>.from(result);
    }
    return <String, dynamic>{'ok': true, 'locale': locale};
  }

  @override
  Future<void> stopListening() async {
    try {
      await _methodChannel.invokeMethod<dynamic>('stopListening');
    } catch (_) {}
  }

  @override
  Future<void> cancelListening() async {
    _sttToken++;
    try {
      await _methodChannel.invokeMethod<dynamic>('cancelListening');
    } catch (_) {}
  }

  @override
  Future<Map<String, dynamic>> speak({
    required String text,
    required String locale,
    double? rate,
  }) async {
    await stopSpeaking();
    final cleaned = text.trim();
    if (cleaned.isEmpty) {
      return const <String, dynamic>{'ok': true, 'skipped': true};
    }

    if (Platform.isMacOS) {
      try {
        _ensureNativeEventSubscription();
        final res = await _methodChannel.invokeMethod<dynamic>(
          'speak',
          <String, dynamic>{
            'text': cleaned,
            'locale': locale,
            if (rate != null) 'rate': rate,
          },
        );
        if (res is Map) return Map<String, dynamic>.from(res);
        return const <String, dynamic>{'ok': true};
      } on MissingPluginException {
        // Fall through to OS CLI fallback below.
      }
    }

    final token = ++_playbackToken;
    _eventsController.add(const <String, dynamic>{
      'type': 'tts',
      'status': 'started',
    });

    try {
      Process proc;
      if (Platform.isMacOS) {
        final args = <String>[];
        if (rate != null && rate > 0) {
          final wpm = (180 * (0.5 + rate)).round().clamp(110, 320);
          args.addAll(['-r', '$wpm']);
        }
        args.add(cleaned);
        proc = await Process.start('say', args);
      } else if (Platform.isWindows) {
        final escaped = cleaned
            .replaceAll("'", "''")
            .replaceAll('\r', ' ')
            .replaceAll('\n', ' ');
        final ps = '''
Add-Type -AssemblyName System.Speech
\$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
\$synth.Speak('$escaped')
''';
        proc = await Process.start(
          'powershell',
          ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', ps],
        );
      } else if (Platform.isLinux) {
        proc = await Process.start('spd-say', [cleaned]);
      } else {
        _eventsController.add(const <String, dynamic>{
          'type': 'tts',
          'status': 'finished',
        });
        return const <String, dynamic>{'ok': false, 'message': 'Unsupported OS'};
      }

      _activeProcess = proc;
      unawaited(
        proc.exitCode.then((_) {
          if (_playbackToken == token && !_eventsController.isClosed) {
            _activeProcess = null;
            _eventsController.add(const <String, dynamic>{
              'type': 'tts',
              'status': 'finished',
            });
          }
        }),
      );
      return const <String, dynamic>{'ok': true};
    } catch (e) {
      if (!_eventsController.isClosed) {
        _eventsController.add(const <String, dynamic>{
          'type': 'tts',
          'status': 'finished',
        });
      }
      return <String, dynamic>{'ok': false, 'message': e.toString()};
    }
  }

  @override
  Future<Map<String, dynamic>> playAudio({required Uint8List bytes}) async {
    await stopSpeaking();
    if (bytes.isEmpty) {
      return const <String, dynamic>{'ok': false, 'message': 'Empty audio'};
    }

    if (Platform.isMacOS) {
      try {
        _ensureNativeEventSubscription();
        final res = await _methodChannel.invokeMethod<dynamic>(
          'playAudio',
          <String, dynamic>{'bytes': bytes},
        );
        if (res is Map) return Map<String, dynamic>.from(res);
        return const <String, dynamic>{'ok': true};
      } on MissingPluginException {
        // Fall through to CLI fallback below.
      }
    }

    final token = ++_playbackToken;
    final ext = _detectAudioExtension(bytes);
    final tempFile = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}agent_cmd_tts_${DateTime.now().microsecondsSinceEpoch}.$ext',
    );

    try {
      await tempFile.writeAsBytes(bytes, flush: true);
      _activeTempFile = tempFile;
      _eventsController.add(const <String, dynamic>{
        'type': 'tts',
        'status': 'started',
      });

      Process proc;
      if (Platform.isMacOS) {
        proc = await Process.start('afplay', [tempFile.path]);
      } else if (Platform.isWindows) {
        final escapedPath = tempFile.path.replaceAll("'", "''");
        if (ext == 'wav') {
          final ps = '''
\$player = New-Object System.Media.SoundPlayer '$escapedPath'
\$player.PlaySync()
''';
          proc = await Process.start(
            'powershell',
            ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', ps],
          );
        } else {
          final ps = '''
Add-Type -AssemblyName PresentationCore
\$player = New-Object System.Windows.Media.MediaPlayer
\$player.Open([Uri]'$escapedPath')
\$player.Play()
Start-Sleep -Milliseconds 350
\$waited = 0
while (-not \$player.NaturalDuration.HasTimeSpan -and \$waited -lt 2500) {
  Start-Sleep -Milliseconds 100
  \$waited += 100
}
while (\$player.NaturalDuration.HasTimeSpan -and \$player.Position -lt \$player.NaturalDuration.TimeSpan) {
  Start-Sleep -Milliseconds 150
}
\$player.Close()
''';
          proc = await Process.start(
            'powershell',
            ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', ps],
          );
        }
      } else if (Platform.isLinux) {
        if (ext == 'wav') {
          proc = await Process.start('aplay', ['-q', tempFile.path]);
        } else {
          proc = await Process.start(
            'ffplay',
            ['-nodisp', '-autoexit', '-loglevel', 'quiet', tempFile.path],
          );
        }
      } else {
        await _cleanupTempFile(tempFile);
        _eventsController.add(const <String, dynamic>{
          'type': 'tts',
          'status': 'finished',
        });
        return const <String, dynamic>{'ok': false, 'message': 'Unsupported OS'};
      }

      _activeProcess = proc;
      unawaited(
        proc.exitCode.then((_) async {
          await _cleanupTempFile(tempFile);
          if (_playbackToken == token && !_eventsController.isClosed) {
            _activeProcess = null;
            if (_activeTempFile?.path == tempFile.path) {
              _activeTempFile = null;
            }
            _eventsController.add(const <String, dynamic>{
              'type': 'tts',
              'status': 'finished',
            });
          }
        }),
      );
      return const <String, dynamic>{'ok': true};
    } catch (e) {
      await _cleanupTempFile(tempFile);
      if (!_eventsController.isClosed) {
        _eventsController.add(const <String, dynamic>{
          'type': 'tts',
          'status': 'finished',
        });
      }
      return <String, dynamic>{'ok': false, 'message': e.toString()};
    }
  }

  @override
  Future<void> stopSpeaking() async {
    _playbackToken++;
    if (Platform.isMacOS) {
      try {
        await _methodChannel.invokeMethod<dynamic>('stopSpeaking');
      } catch (_) {}
    }
    final proc = _activeProcess;
    _activeProcess = null;
    if (proc != null) {
      try {
        proc.kill();
      } catch (_) {}
      if (!_eventsController.isClosed) {
        _eventsController.add(const <String, dynamic>{
          'type': 'tts',
          'status': 'cancelled',
        });
      }
    }
    final file = _activeTempFile;
    _activeTempFile = null;
    if (file != null) {
      await _cleanupTempFile(file);
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await _methodChannel.invokeMethod<dynamic>('openSettings');
      return;
    } catch (_) {}

    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', 'ms-settings:privacy-microphone']);
      } else if (Platform.isMacOS) {
        await Process.start('open', [
          'x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone',
        ]);
      }
    } catch (_) {}
  }

  String _detectAudioExtension(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46) {
      return 'wav';
    }
    return 'mp3';
  }

  Future<void> _cleanupTempFile(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
