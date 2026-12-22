import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class DiscoveredGatewayConfig {
  const DiscoveredGatewayConfig({
    required this.localUrl,
    required this.publicUrl,
    required this.token,
    required this.localReachable,
    this.hostName,
  });

  final String localUrl;
  final String publicUrl;
  final String token;
  final bool localReachable;
  final String? hostName;

  /// Prefers the public tunnel URL if configured (so Hub Relay machines work too),
  /// falling back to local loopback when running purely locally.
  String get preferredUrl =>
      publicUrl.isNotEmpty ? publicUrl : localUrl;
}

/// Discovers an existing local Agent Command Gateway installation on macOS or Windows
/// by inspecting `~/.agent-command/gateway.env` and probing `http://127.0.0.1:<port>/health`.
class LocalGatewayDiscovery {
  static File defaultEnvFile() {
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '';
    final sep = Platform.pathSeparator;
    return File('$home$sep.agent-command${sep}gateway.env');
  }

  static Map<String, String> parseEnvContent(String raw) {
    final result = <String, String>{};
    for (final rawLine in const LineSplitter().convert(raw)) {
      var line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('export ')) {
        line = line.substring(7).trim();
      }
      final idx = line.indexOf('=');
      if (idx <= 0) continue;
      final key = line.substring(0, idx).trim();
      var value = line.substring(idx + 1).trim();
      if (value.length >= 2 &&
          ((value.startsWith('"') && value.endsWith('"')) ||
              (value.startsWith("'") && value.endsWith("'")))) {
        value = value.substring(1, value.length - 1);
      }
      result[key] = value;
    }
    return result;
  }

  static Future<DiscoveredGatewayConfig?> discover({
    File? envFile,
    http.Client? httpClient,
  }) async {
    final file = envFile ?? defaultEnvFile();
    Map<String, String> env = const {};
    try {
      if (await file.exists()) {
        env = parseEnvContent(await file.readAsString());
      }
    } catch (_) {}

    final port = (env['GATEWAY_PORT'] ?? '8765').trim();
    final token = (env['GATEWAY_API_TOKEN'] ?? '').trim();
    final publicUrl = (env['PUBLIC_TUNNEL_URL'] ?? '').trim().replaceAll(
          RegExp(r'/+$'),
          '',
        );
    final hostName = (env['HOST_DISPLAY_NAME'] ?? '').trim();
    final localUrl = 'http://127.0.0.1:${port.isEmpty ? '8765' : port}';

    bool reachable = false;
    final client = httpClient ?? http.Client();
    try {
      final resp = await client
          .get(Uri.parse('$localUrl/health'))
          .timeout(const Duration(seconds: 2));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
        reachable = decoded is Map && decoded['ok'] == true;
      }
    } catch (_) {
      reachable = false;
    } finally {
      if (httpClient == null) {
        client.close();
      }
    }

    if (token.isEmpty && publicUrl.isEmpty && !reachable) {
      return null;
    }

    return DiscoveredGatewayConfig(
      localUrl: localUrl,
      publicUrl: publicUrl,
      token: token,
      localReachable: reachable,
      hostName: hostName.isEmpty ? null : hostName,
    );
  }
}
