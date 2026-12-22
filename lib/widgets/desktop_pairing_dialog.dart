import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/local_gateway_discovery.dart';
import '../models/agent_models.dart';
import '../widgets/t3_theme.dart';

/// Desktop-friendly Gateway pairing dialog for macOS & Windows.
/// Supports pasting `agentcmd://pair?...` / JSON payloads or auto-detecting a local Gateway.
Future<AgentPairingPayload?> showDesktopPairingDialog(
  BuildContext context,
) {
  return showDialog<AgentPairingPayload>(
    context: context,
    builder: (_) => const _DesktopPairingDialog(),
  );
}

class _DesktopPairingDialog extends StatefulWidget {
  const _DesktopPairingDialog();

  @override
  State<_DesktopPairingDialog> createState() => _DesktopPairingDialogState();
}

class _DesktopPairingDialogState extends State<_DesktopPairingDialog> {
  final TextEditingController _inputCtrl = TextEditingController();
  String? _errorText;
  bool _discovering = false;
  String? _discoverInfo;

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = AgentPairingPayload.parse(_inputCtrl.text);
    if (parsed == null) {
      setState(() {
        _errorText =
            'Định dạng không hợp lệ. Cần JSON {"url","token"} hoặc agentcmd://pair?...';
      });
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    _inputCtrl.text = text;
    setState(() => _errorText = null);
  }

  Future<void> _autoDetectLocal() async {
    setState(() {
      _discovering = true;
      _errorText = null;
      _discoverInfo = null;
    });
    final found = await LocalGatewayDiscovery.discover();
    if (!mounted) return;
    setState(() => _discovering = false);
    if (found == null) {
      setState(() {
        _errorText =
            'Không tìm thấy ~/.agent-command/gateway.env và cổng 127.0.0.1:8765 chưa mở.';
      });
      return;
    }
    final payload = AgentPairingPayload(
      url: found.preferredUrl,
      token: found.token,
    );
    setState(() {
      _discoverInfo =
          'Tìm thấy Gateway: ${found.preferredUrl}${found.localReachable ? " (đang chạy)" : ""}';
    });
    Navigator.of(context).pop(payload);
  }

  @override
  Widget build(BuildContext context) {
    final accent = T3Colors.accent(context);
    return AlertDialog(
      backgroundColor: T3Colors.surface(context),
      title: Row(
        children: [
          Icon(CupertinoIcons.link, size: 20, color: accent),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Ghép nối máy chủ AI Agent',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Dán chuỗi ghép nối từ Terminal (agentcmd://pair?... hoặc JSON {"url","token"}), hoặc tự nạp cấu hình Gateway trên máy này.',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: T3Colors.inkSecondary(context),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _inputCtrl,
              maxLines: 3,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) {
                if (_errorText != null) setState(() => _errorText = null);
              },
              decoration: InputDecoration(
                hintText:
                    'agentcmd://pair?url=https://agent.hoangquoc.click&token=...',
                errorText: _errorText,
                filled: true,
                fillColor: T3Colors.elevated(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: T3Colors.border(context)),
                ),
                suffixIcon: IconButton(
                  tooltip: 'Dán từ Clipboard',
                  icon: const Icon(CupertinoIcons.doc_on_clipboard, size: 18),
                  onPressed: _pasteFromClipboard,
                ),
              ),
            ),
            if (_discoverInfo != null) ...[
              const SizedBox(height: 8),
              Text(
                _discoverInfo!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: T3Colors.greenOf(context),
                ),
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _discovering ? null : _autoDetectLocal,
              icon: _discovering
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(CupertinoIcons.sparkles, size: 16),
              label: Text(
                _discovering
                    ? 'Đang dò Gateway trên máy này…'
                    : 'Tự động phát hiện Gateway cục bộ',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: T3Colors.onAccent(context),
          ),
          onPressed: _submit,
          icon: const Icon(CupertinoIcons.checkmark_alt, size: 16),
          label: const Text('Áp dụng kết nối'),
        ),
      ],
    );
  }
}
