import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Cross-platform token storage for macOS & Windows desktop builds.
/// Stores host API tokens inside `~/.agent-command/desktop_tokens.json`
/// (with `0600` permissions on POSIX) using serialized atomic writes
/// (`tmp` + `rename` + `.bak` fallback) so concurrent updates never truncate
/// or wipe saved credentials.
class DesktopTokenStorage {
  DesktopTokenStorage({File? overrideFile}) : _overrideFile = overrideFile;

  final File? _overrideFile;
  Map<String, String>? _cache;
  Future<Map<String, String>>? _loadFuture;
  Future<void> _writeChain = Future<void>.value();

  File _resolveFile() {
    if (_overrideFile != null) return _overrideFile;
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final sep = Platform.pathSeparator;
    return File('$home$sep.agent-command${sep}desktop_tokens.json');
  }

  File _backupFile(File mainFile) => File('${mainFile.path}.bak');

  Future<Map<String, String>?> _tryParseFile(File file) async {
    if (!await file.exists()) return null;
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return {
      for (final entry in decoded.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  }

  Future<Map<String, String>> _loadAll() {
    if (_cache != null) return Future<Map<String, String>>.value(_cache!);
    return _loadFuture ??= _loadAllFromDisk();
  }

  Future<Map<String, String>> _loadAllFromDisk() async {
    final file = _resolveFile();
    try {
      final parsed = await _tryParseFile(file);
      if (parsed != null) {
        _cache = parsed;
        return _cache!;
      }
    } catch (_) {
      // Main file may have been interrupted mid-write; attempt recovery from .bak.
    }
    try {
      final bak = await _tryParseFile(_backupFile(file));
      if (bak != null) {
        _cache = bak;
        // Restore main file asynchronously in order.
        unawaited(_flush());
        return _cache!;
      }
    } catch (_) {}
    _cache = <String, String>{};
    return _cache!;
  }

  Future<void> _flush() {
    final snapshot = Map<String, String>.from(_cache ?? const {});
    _writeChain = _writeChain.catchError((_) {}).then((_) async {
      try {
        final file = _resolveFile();
        if (!await file.parent.exists()) {
          await file.parent.create(recursive: true);
        }
        final encoded = const JsonEncoder.withIndent('  ').convert(snapshot);
        final tmp = File('${file.path}.tmp.${pid}_${DateTime.now().microsecondsSinceEpoch}');
        await tmp.writeAsString(encoded, flush: true);
        if (!Platform.isWindows) {
          await Process.run('chmod', ['600', tmp.path]);
        }
        if (await file.exists()) {
          try {
            await file.copy(_backupFile(file).path);
            if (!Platform.isWindows) {
              await Process.run('chmod', ['600', _backupFile(file).path]);
            }
          } catch (_) {}
        }
        await tmp.rename(file.path);
      } catch (_) {}
    });
    return _writeChain;
  }

  Future<String?> read({required String key}) async {
    final map = await _loadAll();
    return map[key];
  }

  Future<void> write({required String key, required String value}) async {
    final map = await _loadAll();
    if (map[key] == value) return;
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
