import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import 'agent_gateway_client.dart';
import 'agent_state.dart';

/// Current compiled Desktop release version (enforced by unit test to match pubspec.yaml).
const String kDesktopAppVersion = '2.15.1';

class DesktopUpdateInfo {
  const DesktopUpdateInfo({
    required this.version,
    required this.fileName,
    required this.sizeBytes,
    required this.sha256Hex,
    required this.notes,
    required this.downloadPath,
    required this.hubRootUrl,
    this.uploadedAt = '',
  });

  final String version;
  final String fileName;
  final int sizeBytes;
  final String sha256Hex;
  final String notes;
  final String downloadPath;
  final String hubRootUrl;
  final String uploadedAt;

  String get sizeLabel {
    final mb = sizeBytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    return '${(sizeBytes / 1024).round()} KB';
  }
}

/// Authenticated Auto-Updater for Agent Command Desktop (macOS & Windows).
/// Checks Hub `GET /v1/updates/latest`, verifies SHA-256 on download, and applies
/// seamless self-update (mount/replace/re-sign on macOS; hidden extract/replace on Windows).
class DesktopUpdateService extends ChangeNotifier {
  DesktopUpdateService(this._state);

  final AgentState _state;
  Timer? _periodicTimer;
  Timer? _initialTimer;
  bool _disposed = false;

  bool _checking = false;
  bool _downloading = false;
  bool _installing = false;
  bool _dismissedBanner = false;
  double _progress = 0.0;
  String? _statusMessage;
  String? _errorMessage;
  DesktopUpdateInfo? _availableUpdate;
  String? _latestGatewayVersion;
  String _resolvedVersion = kDesktopAppVersion;
  bool _packageInfoLoaded = false;

  bool get isChecking => _checking;
  bool get isDownloading => _downloading;
  bool get isInstalling => _installing;
  bool get isBusy => _downloading || _installing;
  bool get hasUpdate => _availableUpdate != null;
  bool get showBanner => _availableUpdate != null && !_dismissedBanner;
  double get progress => _progress;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  DesktopUpdateInfo? get availableUpdate => _availableUpdate;
  String? get latestGatewayVersion => _latestGatewayVersion;
  String get currentVersion =>
      _resolvedVersion.isNotEmpty ? _resolvedVersion : kDesktopAppVersion;

  Future<void> _ensurePackageInfo() async {
    if (_packageInfoLoaded) return;
    _packageInfoLoaded = true;
    try {
      final info = await PackageInfo.fromPlatform();
      final v = info.version.trim();
      if (v.isNotEmpty && parseSemver(v).any((n) => n > 0)) {
        _resolvedVersion = v;
      }
    } catch (_) {
      // Tests or headless environments without platform channels fall back to kDesktopAppVersion
    }
  }

  void start() {
    _initialTimer?.cancel();
    _periodicTimer?.cancel();
    _initialTimer = Timer(const Duration(seconds: 5), () {
      if (!_disposed && _state.isConnected) {
        unawaited(checkForUpdates(silent: true));
      }
    });
    _periodicTimer = Timer.periodic(const Duration(minutes: 60), (_) {
      if (!_disposed && _state.isConnected && !isBusy) {
        unawaited(checkForUpdates(silent: true));
      }
    });
  }

  void dismissBanner() {
    _dismissedBanner = true;
    notifyListeners();
  }

  static List<int> parseSemver(String raw) {
    var clean = raw.trim();
    if (clean.startsWith('v') || clean.startsWith('V')) {
      clean = clean.substring(1);
    }
    final plusIdx = clean.indexOf('+');
    if (plusIdx >= 0) clean = clean.substring(0, plusIdx);
    final dashIdx = clean.indexOf('-');
    if (dashIdx >= 0) clean = clean.substring(0, dashIdx);
    final parts = clean.split('.').map((seg) {
      final digits = seg.replaceAll(RegExp(r'[^0-9]'), '');
      return int.tryParse(digits) ?? 0;
    }).toList();
    while (parts.length < 3) {
      parts.add(0);
    }
    return parts;
  }

  static bool isNewerVersion(String remote, String current) {
    final r = parseSemver(remote);
    final c = parseSemver(current);
    final len = r.length > c.length ? r.length : c.length;
    for (var i = 0; i < len; i++) {
      final rv = i < r.length ? r[i] : 0;
      final cv = i < c.length ? c[i] : 0;
      if (rv > cv) return true;
      if (rv < cv) return false;
    }
    return false;
  }

  String _resolveHubRoot() {
    final base = _state.baseUrl.trim();
    if (base.isEmpty) return '';
    return AgentGatewayClient.hubRootFromUrl(base);
  }

  Future<bool> checkForUpdates({bool silent = false, bool force = false}) async {
    if (_checking || _disposed) return false;
    await _ensurePackageInfo();
    final localVer = currentVersion;
    final hubRoot = _resolveHubRoot();
    final token = _state.token.trim();
    if (hubRoot.isEmpty || token.isEmpty) {
      if (!silent) {
        _errorMessage = 'Chưa kết nối Hub Gateway để kiểm tra cập nhật.';
        notifyListeners();
      }
      return false;
    }

    _checking = true;
    if (!silent) {
      _errorMessage = null;
      _statusMessage = 'Đang kiểm tra phiên bản mới…';
    }
    notifyListeners();

    final client = http.Client();
    try {
      final uri = Uri.parse(
        '$hubRoot/v1/updates/latest${force ? '?force=true' : ''}',
      );
      final resp = await client.get(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        if (!silent) {
          _errorMessage = 'Không kiểm tra được bản cập nhật (HTTP ${resp.statusCode}).';
          _statusMessage = null;
        }
        return false;
      }

      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      if (data is! Map<String, dynamic> || data['ok'] != true) {
        if (!silent) {
          _statusMessage = 'Chưa có thông tin phiên bản mới từ máy chủ.';
        }
        return false;
      }

      final gw = data['gateway'];
      if (gw is Map && gw['available'] == true) {
        _latestGatewayVersion = (gw['version'] ?? '').toString();
      }

      final platformKey = Platform.isMacOS
          ? 'desktop_macos'
          : (Platform.isLinux ? 'desktop_linux' : 'desktop_windows');
      final raw = data[platformKey];
      if (raw is! Map || raw['available'] != true) {
        if (!silent) {
          _statusMessage = 'Bạn đang dùng phiên bản mới nhất (v$localVer).';
        }
        _availableUpdate = null;
        return false;
      }

      final remoteVer = (raw['version'] ?? '').toString().trim();
      if (remoteVer.isNotEmpty && isNewerVersion(remoteVer, localVer)) {
        final prevVer = _availableUpdate?.version;
        final defaultFile = Platform.isMacOS
            ? 'AgentCommand-macOS.pkg'
            : (Platform.isLinux
                ? 'agent-command-desktop_amd64.deb'
                : 'AgentCommand-Setup-Windows-x64.exe');
        final defaultDlPath = Platform.isMacOS
            ? '/v1/updates/download/macos'
            : (Platform.isLinux
                ? '/v1/updates/download/linux'
                : '/v1/updates/download/windows');
        _availableUpdate = DesktopUpdateInfo(
          version: remoteVer,
          fileName: (raw['file_name'] ?? defaultFile).toString(),
          sizeBytes: (raw['size_bytes'] as num?)?.toInt() ?? 0,
          sha256Hex: (raw['sha256'] ?? '').toString().trim().toLowerCase(),
          notes: (raw['notes'] ?? '').toString().trim(),
          downloadPath: (raw['download_path'] ?? defaultDlPath).toString(),
          hubRootUrl: hubRoot,
          uploadedAt: (raw['uploaded_at'] ?? '').toString(),
        );
        if (prevVer != remoteVer) {
          _dismissedBanner = false;
        }
        _statusMessage = 'Có phiên bản mới v$remoteVer sẵn sàng cài đặt.';
        return true;
      } else {
        _availableUpdate = null;
        if (!silent) {
          _statusMessage = 'Bạn đang dùng phiên bản mới nhất (v$localVer).';
        }
        return false;
      }
    } catch (e) {
      if (!silent) {
        _errorMessage = 'Lỗi kiểm tra cập nhật: $e';
        _statusMessage = null;
      }
      return false;
    } finally {
      client.close();
      _checking = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> downloadAndInstallUpdate() async {
    final info = _availableUpdate;
    if (info == null || isBusy || _disposed) return;
    final token = _state.token.trim();
    if (token.isEmpty) {
      _errorMessage = 'Thiếu token xác thực để tải bản cập nhật.';
      notifyListeners();
      return;
    }

    _downloading = true;
    _installing = false;
    _progress = 0.0;
    _errorMessage = null;
    _statusMessage = 'Đang tải v${info.version} (${info.sizeLabel})…';
    notifyListeners();

    final client = http.Client();
    IOSink? sink;
    try {
      final tempDir =
          await Directory.systemTemp.createTemp('agent_desktop_upd_');
      final pkgFile = File('${tempDir.path}${Platform.pathSeparator}${info.fileName}');

      final uri = Uri.parse('${info.hubRootUrl}${info.downloadPath}');
      final req = http.Request('GET', uri)
        ..headers['Authorization'] = 'Bearer $token';
      final streamed =
          await client.send(req).timeout(const Duration(seconds: 30));
      if (streamed.statusCode != 200) {
        throw Exception('Máy chủ trả về HTTP ${streamed.statusCode}');
      }

      final total = streamed.contentLength ?? info.sizeBytes;
      var received = 0;
      sink = pkgFile.openWrite();
      final digestOut = _SingleDigestSink();
      final hashIn = sha256.startChunkedConversion(digestOut);

      await for (final chunk in streamed.stream) {
        if (_disposed) break;
        sink.add(chunk);
        hashIn.add(chunk);
        received += chunk.length;
        if (total > 0) {
          _progress = (received / total).clamp(0.0, 1.0);
          _statusMessage =
              'Đang tải v${info.version} (${(_progress * 100).round()}%)…';
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      hashIn.close();

      final actualSha = digestOut.digest.toString().toLowerCase();
      if (info.sha256Hex.isNotEmpty && actualSha != info.sha256Hex) {
        throw Exception(
          'Kiểm tra toàn vẹn SHA-256 thất bại (file tải bị hỏng).',
        );
      }

      _downloading = false;
      _installing = true;
      _statusMessage = 'Đang cài đặt v${info.version} và khởi động lại…';
      notifyListeners();

      if (Platform.isMacOS) {
        await _launchMacOsUpdater(pkgFile, tempDir);
      } else if (Platform.isWindows) {
        await _launchWindowsUpdater(pkgFile, tempDir);
      } else if (Platform.isLinux) {
        await _launchLinuxUpdater(pkgFile, tempDir);
      } else {
        throw Exception('Chưa hỗ trợ tự cài đặt trên hệ điều hành này.');
      }

      // Give detached updater process a brief moment to spawn cleanly, then quit current app.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      exit(0);
    } catch (e) {
      await sink?.close();
      _downloading = false;
      _installing = false;
      _errorMessage = 'Cập nhật thất bại: $e';
      _statusMessage = null;
      if (!_disposed) notifyListeners();
    } finally {
      client.close();
    }
  }

  Future<void> _launchMacOsUpdater(File pkgOrDmgFile, Directory tempDir) async {
    final lowerName = pkgOrDmgFile.path.toLowerCase();
    if (lowerName.endsWith('.pkg')) {
      // Launch native macOS Installer wizard cleanly after current process exits
      final scriptFile = File('${tempDir.path}/apply_pkg_update.sh');
      final curPid = pid;
      final script = '''#!/bin/sh
CUR_PID=$curPid
while kill -0 "\$CUR_PID" 2>/dev/null; do
  sleep 0.3
done
xattr -dr com.apple.quarantine "${pkgOrDmgFile.path}" 2>/dev/null || true
open "${pkgOrDmgFile.path}"
''';
      await scriptFile.writeAsString(script);
      await Process.run('chmod', ['+x', scriptFile.path]);
      await Process.start('/bin/sh', [scriptFile.path], mode: ProcessStartMode.detached);
      return;
    }

    final resolvedExe = Platform.resolvedExecutable;
    String targetApp = '/Applications/Agent Command.app';
    final appMarker = '.app/Contents/MacOS/';
    final idx = resolvedExe.indexOf(appMarker);
    if (idx > 0) {
      targetApp = '${resolvedExe.substring(0, idx)}.app';
    }
    final mountPoint = '${tempDir.path}/mnt';
    final scriptFile = File('${tempDir.path}/apply_update.sh');
    final curPid = pid;

    final script = '''#!/bin/sh
CUR_PID=$curPid
while kill -0 "\$CUR_PID" 2>/dev/null; do
  sleep 0.3
done
mkdir -p "$mountPoint"
if hdiutil attach "${pkgOrDmgFile.path}" -mountpoint "$mountPoint" -nobrowse -readonly -quiet; then
  SRC_APP="\$(find "$mountPoint" -maxdepth 1 -name '*.app' | head -n 1)"
  if [ -d "\$SRC_APP" ]; then
    if [ -w "$targetApp" ] || [ ! -e "$targetApp" ]; then
      rm -rf "$targetApp" && cp -R "\$SRC_APP" "$targetApp"
      xattr -cr "$targetApp" 2>/dev/null || true
      codesign --force --deep --sign - "$targetApp" 2>/dev/null || true
    else
      /usr/bin/osascript -e "do shell script \\"rm -rf '$targetApp' && cp -R '\$SRC_APP' '$targetApp' && (xattr -cr '$targetApp' 2>/dev/null || true) && (codesign --force --deep --sign - '$targetApp' 2>/dev/null || true)\\" with administrator privileges" || open "${pkgOrDmgFile.path}"
    fi
  fi
  hdiutil detach "$mountPoint" -quiet 2>/dev/null || hdiutil detach "$mountPoint" -force -quiet 2>/dev/null || true
fi
open "$targetApp" 2>/dev/null || true
rm -rf "${tempDir.path}" 2>/dev/null || true
''';
    await scriptFile.writeAsString(script);
    await Process.run('chmod', ['+x', scriptFile.path]);
    await Process.start(
      '/bin/sh',
      [scriptFile.path],
      mode: ProcessStartMode.detached,
    );
  }

  Future<void> _launchWindowsUpdater(File pkgFile, Directory tempDir) async {
    final lowerName = pkgFile.path.toLowerCase();
    final curPid = pid;

    if (lowerName.endsWith('.exe')) {
      // Launch via native Windows GUI host (wscript.exe) rather than detached powershell.exe
      // (which exits silently on Windows when spawned with DETACHED_PROCESS + null stdio handles).
      // Uses /SILENT (shows compact progress bar, zero prompts) + /FORCECLOSEAPPLICATIONS + log.
      final vbsFile = File('${tempDir.path}\\apply_update.vbs');
      final logPath = '${Directory.systemTemp.path}\\hq_ai_studio_update.log';
      final exePath = pkgFile.path.replaceAll('"', '""');
      final tmpPath = tempDir.path.replaceAll('"', '""');
      final escLog = logPath.replaceAll('"', '""');
      final vbs = '''
Option Explicit
Dim sh, fso, rc, cmd
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

' Wait briefly for current app PID $curPid to exit cleanly
WScript.Sleep 1200

' Ensure no lingering desktop instance blocks Inno Setup file replacement
On Error Resume Next
sh.Run "taskkill /F /IM agent_command_desktop.exe", 0, True
WScript.Sleep 400

' Run Inno Setup with compact progress bar (/SILENT), zero prompts, auto-relaunch on finish
cmd = Chr(34) & "$exePath" & Chr(34) & " /SILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /FORCECLOSEAPPLICATIONS /LOG=" & Chr(34) & "$escLog" & Chr(34)
rc = sh.Run(cmd, 1, True)

' If silent install failed for any reason, open interactive installer so user is never left hanging
If Err.Number <> 0 Or rc <> 0 Then
  Err.Clear
  sh.Run Chr(34) & "$exePath" & Chr(34), 1, True
End If

WScript.Sleep 500
If fso.FolderExists("$tmpPath") Then
  fso.DeleteFolder "$tmpPath", True
End If
''';
      await vbsFile.writeAsString(vbs);
      final sysRoot = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      final wscriptExe = '$sysRoot\\System32\\wscript.exe';
      await Process.start(
        File(wscriptExe).existsSync() ? wscriptExe : 'wscript.exe',
        ['//B', '//Nologo', vbsFile.path],
        mode: ProcessStartMode.detached,
      );
      return;
    }

    final psFile = File('${tempDir.path}\\apply_update.ps1');
    final exeFile = File(Platform.resolvedExecutable);
    final installDir = exeFile.parent.path;
    final exeName = exeFile.uri.pathSegments.last;
    final extractDir = '${tempDir.path}\\extracted';

    final script = '''
\$ErrorActionPreference = 'Stop'
\$curPid = $curPid
for (\$i = 0; \$i -lt 40; \$i++) {
  if (-not (Get-Process -Id \$curPid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 300
}
Expand-Archive -Path '${pkgFile.path.replaceAll("'", "''")}' -DestinationPath '${extractDir.replaceAll("'", "''")}' -Force
\$srcExe = Get-ChildItem -Path '${extractDir.replaceAll("'", "''")}' -Filter '*.exe' -Recurse | Select-Object -First 1
if (\$srcExe) {
  \$srcDir = \$srcExe.DirectoryName
  Copy-Item -Path (Join-Path \$srcDir '*') -Destination '${installDir.replaceAll("'", "''")}' -Recurse -Force
  Start-Process -FilePath (Join-Path '${installDir.replaceAll("'", "''")}' '$exeName')
}
Remove-Item -Path '${tempDir.path.replaceAll("'", "''")}' -Recurse -Force -ErrorAction SilentlyContinue
''';
    await psFile.writeAsString(script);
    final vbsZip = File('${tempDir.path}\\run_zip_update.vbs');
    final escPs = psFile.path.replaceAll('"', '""');
    await vbsZip.writeAsString(
      'CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""$escPs""", 0, False\r\n',
    );
    await Process.start(
      'wscript.exe',
      ['//B', '//Nologo', vbsZip.path],
      mode: ProcessStartMode.detached,
    );
  }

  Future<void> _launchLinuxUpdater(File debFile, Directory tempDir) async {
    final scriptFile = File('${tempDir.path}/apply_linux_update.sh');
    final curPid = pid;
    final script = '''#!/bin/sh
CUR_PID=$curPid
while kill -0 "\$CUR_PID" 2>/dev/null; do
  sleep 0.3
done
if command -v pkexec >/dev/null 2>&1; then
  pkexec apt-get install -y "${debFile.path}" || pkexec dpkg -i "${debFile.path}"
elif command -v xdg-open >/dev/null 2>&1; then
  xdg-open "${debFile.path}"
fi
if command -v agent-command-desktop >/dev/null 2>&1; then
  nohup agent-command-desktop >/dev/null 2>&1 &
fi
rm -rf "${tempDir.path}" 2>/dev/null || true
''';
    await scriptFile.writeAsString(script);
    await Process.run('chmod', ['+x', scriptFile.path]);
    await Process.start('/bin/sh', [scriptFile.path], mode: ProcessStartMode.detached);
  }

  @override
  void dispose() {
    _disposed = true;
    _initialTimer?.cancel();
    _periodicTimer?.cancel();
    super.dispose();
  }
}

class _SingleDigestSink implements Sink<Digest> {
  Digest? _value;
  Digest get digest => _value!;

  @override
  void add(Digest data) {
    _value = data;
  }

  @override
  void close() {}
}
