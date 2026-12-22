import 'dart:convert';
import 'dart:io';

/// Cross-platform token storage for macOS & Windows desktop builds.
/// Stores host API tokens inside `~/.agent-command/desktop_tokens.json`
/// (with `0600` permissions on POSIX) to avoid unsigned macOS Keychain
/// entitlement errors (`-34018`) while keeping tokens out of plain prefs.
class DesktopTokenStorage {
  DesktopTokenStorage({File? overrideFile}) : _overrideFile = overrideFile;

  final File? _overrideFile;
  Map<String, String>? _cache;

  File _resolveFile() {
    if (_overrideFile != null) return _overrideFile;
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final sep = Platform.pathSeparator;
    return File('$home$sep.agent-command${sep}desktop_tokens.json');
  }

  Future<Map<String, String>> _loadAll() async {
    if (_cache != null) return _cache!;
    try {
      final file = _resolveFile();
      if (!await file.exists()) {
        _cache = <String, String>{};
        return _cache!;
      }
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _cache = {
          for (final entry in decoded.entries)
            if (entry.key is String && entry.value is String)
              entry.key as String: entry.value as String,
        };
      } else {
        _cache = <String, String>{};
      }
    } catch (_) {
      _cache = <String, String>{};
    }
    return _cache!;
  }

  Future<void> _flush() async {
    try {
      final file = _resolveFile();
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(_cache ?? const {}),
      );
      if (!Platform.isWindows) {
        await Process.run('chmod', ['600', file.path]);
      }
    } catch (_) {}
  }

  Future<String?> read({required String key}) async {
    final map = await _loadAll();
    return map[key];
  }

  Future<void> write({required String key, required String value}) async {
    final map = await _loadAll();
    map[key] = value;
    await _flush();
  }

  Future<void> delete({required String key}) async {
    final map = await _loadAll();
    if (map.remove(key) != null) {
      await _flush();
    }
  }
}
