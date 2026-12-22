import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/agent_gateway_client.dart';
import '../services/agent_state.dart';
import 't3_theme.dart';

/// Progressive-disclosure modal sheet for editing/adding a Gateway host manually
/// or copying the 1-Tunnel Windows/Ubuntu setup command (`sheets.md`).
Future<void> showHostSetupSheet(
  BuildContext context, {
  required AgentState state,
  bool startNew = false,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: T3Colors.surface(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) => _HostSetupSheetBody(state: state, startNew: startNew),
  );
}

class _HostSetupSheetBody extends StatefulWidget {
  const _HostSetupSheetBody({required this.state, required this.startNew});

  final AgentState state;
  final bool startNew;

  @override
  State<_HostSetupSheetBody> createState() => _HostSetupSheetBodyState();
}

class _HostSetupSheetBodyState extends State<_HostSetupSheetBody> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _tokenCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final st = widget.state;
    _nameCtrl = TextEditingController(
      text: widget.startNew ? '' : (st.activeHost?.name ?? 'Máy chủ'),
    );
    _urlCtrl = TextEditingController(
      text: widget.startNew ? AgentState.defaultPublicUrl : st.baseUrl,
    );
    _tokenCtrl = TextEditingController(
      text: widget.startNew ? '' : st.token,
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit({required bool createNew}) async {
    setState(() => _saving = true);
    try {
      await widget.state.saveCredentials(
        name: _nameCtrl.text,
        url: _urlCtrl.text,
        token: _tokenCtrl.text,
        createNewHost: createNew,
      );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _quietFieldDecoration(
    BuildContext context, {
    required String label,
    String? hint,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: T3Colors.elevated(context),
      prefixIcon: Icon(icon, size: 18, color: T3Colors.inkMuted(context)),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: T3Colors.accent(context).withValues(alpha: 0.45),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final accent = T3Colors.accent(context);
    final onAccent = T3Colors.onAccent(context);
    final st = widget.state;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, bottomInset + 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      'Hủy',
                      style: TextStyle(color: T3Colors.inkSecondary(context)),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      widget.startNew ? 'Thêm máy chủ mới' : 'Cấu hình máy chủ',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: T3Colors.ink(context),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => _submit(createNew: widget.startNew),
                    child: Text(
                      _saving ? 'Đang lưu…' : 'Lưu',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _nameCtrl,
                decoration: _quietFieldDecoration(
                  context,
                  label: 'Tên máy',
                  hint: 'Mac mini, Admin-PC Windows, Ubuntu...',
                  icon: CupertinoIcons.desktopcomputer,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _urlCtrl,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: _quietFieldDecoration(
                  context,
                  label: 'Gateway URL',
                  hint: 'https://agent.hoangquoc.click',
                  icon: CupertinoIcons.globe,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: T3Colors.inkSecondary(context),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: const Size(44, 44),
                  ),
                  onPressed: () {
                    _urlCtrl.text = AgentState.defaultPublicUrl;
                  },
                  icon: const Icon(CupertinoIcons.link, size: 15),
                  label: const Text(
                    'Dùng https://agent.hoangquoc.click',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _tokenCtrl,
                obscureText: true,
                autocorrect: false,
                decoration: _quietFieldDecoration(
                  context,
                  label: 'Bearer Token (lưu trong Keychain)',
                  icon: CupertinoIcons.lock_shield,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: onAccent,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _saving ? null : () => _submit(createNew: false),
                      child: const Text(
                        'Cập nhật máy',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: T3Colors.ink(context),
                        side: BorderSide(color: T3Colors.border(context)),
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _saving ? null : () => _submit(createNew: true),
                      child: const Text(
                        'Lưu máy mới',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
              if (st.token.isNotEmpty) ...[
                const SizedBox(height: 20),
                Divider(height: 1, color: T3Colors.border(context)),
                const SizedBox(height: 14),
                Text(
                  'CÀI ĐẶT NHANH MÁY PHỤ (1 TUNNEL)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                    color: T3Colors.inkMuted(context),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: T3Colors.ink(context),
                          side: BorderSide(color: T3Colors.border(context)),
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          final hub = AgentGatewayClient.hubRootFromUrl(st.baseUrl);
                          final cmd =
                              '.\\scripts\\install_windows.ps1 -HubUrl "$hub" -HubToken "${st.token}"';
                          Clipboard.setData(ClipboardData(text: cmd));
                          HapticFeedback.selectionClick();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Đã chép lệnh PowerShell cho Windows'),
                            ),
                          );
                        },
                        icon: const Icon(CupertinoIcons.doc_on_doc, size: 15),
                        label: const Text('Windows'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: T3Colors.ink(context),
                          side: BorderSide(color: T3Colors.border(context)),
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          final hub = AgentGatewayClient.hubRootFromUrl(st.baseUrl);
                          final cmd =
                              'RELAY_HUB_URL="$hub" RELAY_HUB_TOKEN="${st.token}" ./scripts/install_ubuntu.sh';
                          Clipboard.setData(ClipboardData(text: cmd));
                          HapticFeedback.selectionClick();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Đã chép lệnh Bash cho Ubuntu'),
                            ),
                          );
                        },
                        icon: const Icon(CupertinoIcons.doc_on_doc, size: 15),
                        label: const Text('Ubuntu'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
