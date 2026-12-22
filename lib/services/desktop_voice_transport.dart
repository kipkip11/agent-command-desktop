import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'agent_voice_service.dart';

/// Cross-platform desktop implementation of [AgentVoiceTransport] for macOS & Windows.
/// - Plays expressive Gateway TTS audio (VieNeu-TTS WAV / Edge Neural MP3) using
///   native OS audio players (`afplay` on macOS, PowerShell `MediaPlayer` / `SoundPlayer` on Windows).
/// - Falls back to OS speech synthesis (`say` / `System.Speech`) when local speech is requested.
/// - Avoids `MissingPluginException` when iOS `AgentVoicePlugin.swift` is absent on desktop.
class DesktopAgentVoiceTransport implements AgentVoiceTransport {
  final StreamController<dynamic> _eventsController =
      StreamController<dynamic>.broadcast();

  Process? _activeProcess;
  File? _activeTempFile;
  int _playbackToken = 0;

  @override
  Stream<dynamic> get events => _eventsController.stream;

  @override
  Future<Map<String, dynamic>> startListening({required String locale}) async {
    final hint = Platform.isMacOS
        ? 'Trên macOS, hãy nhấn phím Dictation (Fn hai lần) trong ô nhập lệnh để đọc văn bản.'
        : 'Trên Windows, hãy nhấn tổ hợp Win + H trong ô nhập lệnh để đọc văn bản bằng giọng nói.';
    _eventsController.add(<String, dynamic>{
      'type': 'error',
      'message': hint,
      'permission': false,
    });
    return <String, dynamic>{
      'ok': false,
      'message': hint,
      'permission': false,
    };
  }

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> cancelListening() async {}

  @override
  Future<Map<String, dynamic>> speak({
    required String text,
    required String locale,
    double? rate,
  }) async {
    await stopSpeaking();
    final cleaned = text.trim();
    if (cleaned.isEmpty) {
      return const <String, dynamic>{'ok': true};
    }

    final token = ++_playbackToken;
    _eventsController.add(const <String, dynamic>{'type': 'ttsStart'});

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
      } else {
        _eventsController.add(const <String, dynamic>{'type': 'ttsEnd'});
        return const <String, dynamic>{'ok': false, 'message': 'Unsupported OS'};
      }

      _activeProcess = proc;
      unawaited(
        proc.exitCode.then((_) {
          if (_playbackToken == token) {
            _activeProcess = null;
            _eventsController.add(const <String, dynamic>{'type': 'ttsEnd'});
          }
        }),
      );
      return const <String, dynamic>{'ok': true};
    } catch (e) {
      _eventsController.add(<String, dynamic>{
        'type': 'ttsError',
        'message': e.toString(),
      });
      return <String, dynamic>{'ok': false, 'message': e.toString()};
    }
  }

  @override
  Future<Map<String, dynamic>> playAudio({required Uint8List bytes}) async {
    await stopSpeaking();
    if (bytes.isEmpty) {
      return const <String, dynamic>{'ok': false, 'message': 'Empty audio'};
    }

    final token = ++_playbackToken;
    final ext = _detectAudioExtension(bytes);
    final tempFile = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}agent_cmd_tts_${DateTime.now().microsecondsSinceEpoch}.$ext',
    );

    try {
      await tempFile.writeAsBytes(bytes, flush: true);
      _activeTempFile = tempFile;
      _eventsController.add(const <String, dynamic>{'type': 'ttsStart'});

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
      } else {
        await _cleanupTempFile(tempFile);
        _eventsController.add(const <String, dynamic>{'type': 'ttsEnd'});
        return const <String, dynamic>{'ok': false, 'message': 'Unsupported OS'};
      }

      _activeProcess = proc;
      unawaited(
        proc.exitCode.then((_) async {
          await _cleanupTempFile(tempFile);
          if (_playbackToken == token) {
            _activeProcess = null;
            if (_activeTempFile?.path == tempFile.path) {
              _activeTempFile = null;
            }
            _eventsController.add(const <String, dynamic>{'type': 'ttsEnd'});
          }
        }),
      );
      return const <String, dynamic>{'ok': true};
    } catch (e) {
      await _cleanupTempFile(tempFile);
      _eventsController.add(<String, dynamic>{
        'type': 'ttsError',
        'message': e.toString(),
      });
      return <String, dynamic>{'ok': false, 'message': e.toString()};
    }
  }

  @override
  Future<void> stopSpeaking() async {
    _playbackToken++;
    final proc = _activeProcess;
    _activeProcess = null;
    if (proc != null) {
      try {
        proc.kill();
      } catch (_) {}
    }
    final file = _activeTempFile;
    _activeTempFile = null;
    if (file != null) {
      await _cleanupTempFile(file);
    }
  }

  @override
  Future<void> openSettings() async {}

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
