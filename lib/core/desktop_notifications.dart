import 'dart:async';
import 'dart:io';

class DesktopNotice {
  const DesktopNotice({
    required this.title,
    required this.body,
    this.subtitle,
    this.sessionId,
    this.isUrgent = false,
  });

  final String title;
  final String body;
  final String? subtitle;
  final String? sessionId;
  final bool isUrgent;
}

/// Cross-platform desktop notification service for macOS & Windows.
/// Broadcasts in-app banner notices and fires native OS alerts without requiring
/// third-party native notification plugins that complicate Windows CMake builds.
class DesktopNotificationService {
  DesktopNotificationService._();

  static final DesktopNotificationService instance =
      DesktopNotificationService._();

  final StreamController<DesktopNotice> _noticesController =
      StreamController<DesktopNotice>.broadcast();

  Stream<DesktopNotice> get notices => _noticesController.stream;

  final Set<String> _recentEventKeys = <String>{};

  void updateGatewayCredentials({
    required String baseUrl,
    required String token,
  }) {
    // Reserved for future desktop background sync hooks.
  }

  Future<void> showNotification({
    required String eventKey,
    required String title,
    required String body,
    String? subtitle,
    String? sessionId,
    bool isTimeSensitive = false,
  }) async {
    if (eventKey.isNotEmpty) {
      if (_recentEventKeys.contains(eventKey)) return;
      _recentEventKeys.add(eventKey);
      if (_recentEventKeys.length > 200) {
        _recentEventKeys.remove(_recentEventKeys.first);
      }
    }

    _noticesController.add(
      DesktopNotice(
        title: title,
        body: body,
        subtitle: subtitle,
        sessionId: sessionId,
        isUrgent: isTimeSensitive,
      ),
    );

    if (Platform.isMacOS) {
      unawaited(_showMacNotification(title: title, body: body, subtitle: subtitle));
    } else if (Platform.isWindows) {
      unawaited(_showWindowsNotification(title: title, body: body));
    } else if (Platform.isLinux) {
      unawaited(_showLinuxNotification(title: title, body: body));
    }
  }

  Future<void> _showLinuxNotification({
    required String title,
    required String body,
  }) async {
    try {
      await Process.run('notify-send', [title, body]);
    } catch (_) {}
  }

  Future<void> _showMacNotification({
    required String title,
    required String body,
    String? subtitle,
  }) async {
    try {
      String esc(String input) => input
          .replaceAll('\\', '\\\\')
          .replaceAll('"', '\\"')
          .replaceAll('\n', ' ')
          .trim();
      final subPart = (subtitle != null && subtitle.trim().isNotEmpty)
          ? ' subtitle "${esc(subtitle)}"'
          : '';
      final script =
          'display notification "${esc(body)}" with title "${esc(title)}"$subPart';
      await Process.run('osascript', ['-e', script]);
    } catch (_) {}
  }

  Future<void> _showWindowsNotification({
    required String title,
    required String body,
  }) async {
    try {
      String esc(String input) => input
          .replaceAll("'", "''")
          .replaceAll('\r', ' ')
          .replaceAll('\n', ' ')
          .trim();
      final ps = '''
Add-Type -AssemblyName System.Windows.Forms
\$notify = New-Object System.Windows.Forms.NotifyIcon
\$notify.Icon = [System.Drawing.SystemIcons]::Information
\$notify.Visible = \$true
\$notify.ShowBalloonTip(4000, '${esc(title)}', '${esc(body)}', [System.Windows.Forms.ToolTipIcon]::Info)
Start-Sleep -Milliseconds 4200
\$notify.Dispose()
''';
      await Process.run(
        'powershell',
        ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', ps],
      );
    } catch (_) {}
  }
}
