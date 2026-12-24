import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../models/agent_models.dart';

/// Zero-dependency native clipboard image reader for macOS, Windows, and Ubuntu/Linux.
/// Supports raw screenshots / "Copy Image" AND copied image files from Finder / Explorer.
class ClipboardImageHelper {
  static const MethodChannel _channel = MethodChannel('hq.clipboard/image');

  static const Set<String> _imageExts = {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.heic',
    '.bmp',
  };

  static bool isImageFilename(String name) {
    final lower = name.toLowerCase();
    for (final ext in _imageExts) {
      if (lower.endsWith(ext)) return true;
    }
    return false;
  }

  static String _extFromBytes(Uint8List bytes, {String? mimeType}) {
    final mime = (mimeType ?? '').toLowerCase();
    if (mime.contains('jpeg') || mime.contains('jpg')) return 'jpg';
    if (mime.contains('webp')) return 'webp';
    if (mime.contains('gif')) return 'gif';
    if (mime.contains('heic')) return 'heic';
    if (bytes.length >= 4) {
      if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return 'jpg';
      if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) return 'gif';
      if (bytes.length >= 12 &&
          bytes[0] == 0x52 &&
          bytes[1] == 0x49 &&
          bytes[8] == 0x57 &&
          bytes[9] == 0x45) {
        return 'webp';
      }
    }
    return 'png';
  }

  static Future<AgentPendingAttachment?> saveImageBytes(
    Uint8List bytes, {
    String? mimeType,
    String prefix = 'pasted_image',
  }) async {
    if (bytes.isEmpty) return null;
    try {
      final ts = DateTime.now().microsecondsSinceEpoch;
      final ext = _extFromBytes(bytes, mimeType: mimeType);
      final filename = '${prefix}_$ts.$ext';
      final file = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$filename',
      );
      await file.writeAsBytes(bytes, flush: true);
      return AgentPendingAttachment(
        id: 'att_clip_$ts',
        filename: filename,
        localPath: file.path,
        sizeBytes: bytes.length,
        isImage: true,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<List<AgentPendingAttachment>> readClipboardImages() async {
    try {
      if (Platform.isMacOS) {
        return await _readMacOsClipboardImages();
      }
      if (Platform.isWindows) {
        return await _readWindowsClipboardImages();
      }
      if (Platform.isLinux) {
        return await _readLinuxClipboardImages();
      }
    } catch (_) {}
    return const <AgentPendingAttachment>[];
  }

  static Future<List<AgentPendingAttachment>> _readMacOsClipboardImages() async {
    final res = await _channel.invokeMethod<dynamic>('readImage');
    if (res is! Map) return const <AgentPendingAttachment>[];

    final rawFiles = res['files'];
    if (rawFiles is List && rawFiles.isNotEmpty) {
      final out = <AgentPendingAttachment>[];
      for (final p in rawFiles) {
        final path = p.toString().trim();
        if (path.isEmpty) continue;
        final f = File(path);
        if (!await f.exists()) continue;
        final name = f.uri.pathSegments.isNotEmpty
            ? f.uri.pathSegments.last
            : path.split('/').last;
        if (!isImageFilename(name)) continue;
        out.add(
          AgentPendingAttachment(
            id: 'att_clipf_${DateTime.now().microsecondsSinceEpoch}_$name',
            filename: name,
            localPath: f.path,
            sizeBytes: await f.length(),
            isImage: true,
          ),
        );
      }
      if (out.isNotEmpty) return out;
    }

    final rawBytes = res['bytes'];
    if (rawBytes is Uint8List && rawBytes.isNotEmpty) {
      final att = await saveImageBytes(rawBytes, prefix: 'clipboard');
      if (att != null) return <AgentPendingAttachment>[att];
    }
    return const <AgentPendingAttachment>[];
  }

  static Future<List<AgentPendingAttachment>> _readWindowsClipboardImages() async {
    final ts = DateTime.now().microsecondsSinceEpoch;
    final outPng = '${Directory.systemTemp.path}\\clipboard_$ts.png';
    final escPng = outPng.replaceAll("'", "''");
    // STA thread PowerShell snippet checks Explorer copied image files first, then raw Bitmap/Screenshot
    final psCmd = '''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
\$files = [System.Windows.Forms.Clipboard]::GetFileDropList()
if (\$files -and \$files.Count -gt 0) {
  foreach (\$f in \$files) { Write-Output "FILE:\$f" }
  exit 0
}
\$img = [System.Windows.Forms.Clipboard]::GetImage()
if (\$null -ne \$img) {
  \$img.Save('$escPng', [System.Drawing.Imaging.ImageFormat]::Png)
  \$img.Dispose()
  Write-Output "SAVED:$escPng"
}
''';
    final res = await Process.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-STA',
        '-ExecutionPolicy',
        'Bypass',
        '-WindowStyle',
        'Hidden',
        '-Command',
        psCmd,
      ],
    );
    if (res.exitCode != 0) return const <AgentPendingAttachment>[];
    final lines = res.stdout
        .toString()
        .split(RegExp(r'\r?\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);

    final out = <AgentPendingAttachment>[];
    for (final line in lines) {
      if (line.startsWith('FILE:')) {
        final path = line.substring(5).trim();
        final f = File(path);
        if (!await f.exists()) continue;
        final name = path.split(RegExp(r'[\\/]')).last;
        if (!isImageFilename(name)) continue;
        out.add(
          AgentPendingAttachment(
            id: 'att_clipf_${DateTime.now().microsecondsSinceEpoch}_$name',
            filename: name,
            localPath: f.path,
            sizeBytes: await f.length(),
            isImage: true,
          ),
        );
      } else if (line.startsWith('SAVED:')) {
        final f = File(outPng);
        if (await f.exists()) {
          final size = await f.length();
          if (size > 0) {
            out.add(
              AgentPendingAttachment(
                id: 'att_clip_$ts',
                filename: 'clipboard_$ts.png',
                localPath: f.path,
                sizeBytes: size,
                isImage: true,
              ),
            );
          }
        }
      }
    }
    return out;
  }

  static Future<List<AgentPendingAttachment>> _readLinuxClipboardImages() async {
    final ts = DateTime.now().microsecondsSinceEpoch;
    final outPng = '${Directory.systemTemp.path}/clipboard_$ts.png';
    // Try wl-paste (Wayland) then xclip (X11)
    for (final cmd in [
      ['wl-paste', '--no-newline', '--type', 'image/png'],
      ['xclip', '-selection', 'clipboard', '-t', 'image/png', '-o'],
    ]) {
      try {
        final res = await Process.run(
          cmd.first,
          cmd.sublist(1),
          stdoutEncoding: null,
        );
        if (res.exitCode == 0 && res.stdout is List<int>) {
          final bytes = Uint8List.fromList(res.stdout as List<int>);
          if (bytes.length > 32) {
            final f = File(outPng);
            await f.writeAsBytes(bytes, flush: true);
            return <AgentPendingAttachment>[
              AgentPendingAttachment(
                id: 'att_clip_$ts',
                filename: 'clipboard_$ts.png',
                localPath: f.path,
                sizeBytes: bytes.length,
                isImage: true,
              ),
            ];
          }
        }
      } catch (_) {}
    }
    return const <AgentPendingAttachment>[];
  }
}
