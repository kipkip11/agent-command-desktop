import 'dart:io';
import 'dart:typed_data';

import 'package:pasteboard/pasteboard.dart';

import '../models/agent_models.dart';

/// Cross-platform clipboard image reader (macOS, Windows, Ubuntu, iOS).
/// Supports both raw bitmap/PNG screenshots (`Pasteboard.image`) and copied image
/// files from Finder / Explorer (`Pasteboard.files`).
class ClipboardImageHelper {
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
      // JPEG magic FF D8 FF
      if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return 'jpg';
      // GIF8
      if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) return 'gif';
      // RIFF....WEBP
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

  /// Writes raw image bytes (e.g. from Clipboard or iOS KeyboardInsertedContent)
  /// to a temporary file and returns a ready-to-send [AgentPendingAttachment].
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

  /// Reads image(s) currently stored in the OS clipboard.
  /// Returns empty list when clipboard holds plain text or is empty.
  static Future<List<AgentPendingAttachment>> readClipboardImages() async {
    final results = <AgentPendingAttachment>[];
    try {
      // 1. Check copied image files first (Finder / Explorer copy file)
      final files = await Pasteboard.files();
      if (files.isNotEmpty) {
        for (final rawPath in files) {
          final clean = rawPath.trim();
          if (clean.isEmpty) continue;
          final f = File(clean);
          if (!await f.exists()) continue;
          final name = f.uri.pathSegments.isNotEmpty
              ? f.uri.pathSegments.last
              : clean.split(Platform.pathSeparator).last;
          if (!isImageFilename(name)) continue;
          final size = await f.length();
          results.add(
            AgentPendingAttachment(
              id: 'att_clipf_${DateTime.now().microsecondsSinceEpoch}_$name',
              filename: name,
              localPath: f.path,
              sizeBytes: size,
              isImage: true,
            ),
          );
        }
        if (results.isNotEmpty) return results;
      }

      // 2. Check raw clipboard image bytes (Screenshots, Safari/Chrome Copy Image, Photos Copy)
      final imgBytes = await Pasteboard.image;
      if (imgBytes != null && imgBytes.isNotEmpty) {
        final att = await saveImageBytes(imgBytes, prefix: 'clipboard');
        if (att != null) {
          results.add(att);
        }
      }
    } catch (_) {
      // Gracefully ignore in headless tests or unsupported clipboard states
    }
    return results;
  }
}
