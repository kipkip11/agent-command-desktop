import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/agent_models.dart';
import '../services/agent_gateway_client.dart';
import '../services/agent_state.dart';
import 'machine_picker_sheet.dart';
import 't3_theme.dart';

/// Unified Multi-User Account, Cross-Device Sync & Admin User Management modal.
/// Works identically across iOS (modal sheet) and macOS/Windows Desktop (centered dialog).
Future<void> showAccountAuthSheet(
  BuildContext context, {
  required AgentState state,
  bool startInRegister = false,
  bool startInAdminTab = false,
}) async {
  final isWide = MediaQuery.sizeOf(context).width >= 720;
  if (isWide) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: T3Colors.surface(ctx),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580, maxHeight: 740),
          child: _AccountAuthBody(
            state: state,
            startInRegister: startInRegister,
            startInAdminTab: startInAdminTab,
          ),
        ),
      ),
    );
  } else {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: T3Colors.surface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.88,
        minChildSize: 0.55,
        maxChildSize: 0.95,
        expand: false,
        builder: (_, __) => _AccountAuthBody(
          state: state,
          startInRegister: startInRegister,
          startInAdminTab: startInAdminTab,
        ),
      ),
    );
  }
}

class _AccountAuthBody extends StatefulWidget {
  const _AccountAuthBody({
    required this.state,
    this.startInRegister = false,
    this.startInAdminTab = false,
  });

  final AgentState state;
  final bool startInRegister;
  final bool startInAdminTab;

  @override
  State<_AccountAuthBody> createState() => _AccountAuthBodyState();
}

class _AccountAuthBodyState extends State<_AccountAuthBody> {
  late final TextEditingController _hubUrlCtrl;
  final TextEditingController _usernameCtrl = TextEditingController();
  final TextEditingController _displayNameCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _confirmPwdCtrl = TextEditingController();

  // Change password controllers
  final TextEditingController _curPwdCtrl = TextEditingController();
  final TextEditingController _newPwdCtrl = TextEditingController();

  // Admin create user controllers
  final TextEditingController _adminUserCtrl = TextEditingController();
  final TextEditingController _adminNameCtrl = TextEditingController();
  final TextEditingController _adminPwdCtrl = TextEditingController();
  String _adminNewRole = 'user';

  bool _isRegisterMode = false;
  bool _obscurePwd = true;
  bool _busy = false;
  bool _showChangePwd = false;
  bool _showCreateUser = false;
  int _activeTab = 0; // 0 = Login/Account, 1 = Admin Users

  AgentAuthStatus? _authStatus;
  String? _errorMsg;
  String? _successMsg;

  @override
  void initState() {
    super.initState();
    final hubRoot = AgentGatewayClient.hubRootFromUrl(widget.state.baseUrl);
    _hubUrlCtrl = TextEditingController(
      text: hubRoot.isNotEmpty ? hubRoot : AgentState.defaultPublicUrl,
    );
    _isRegisterMode = widget.startInRegister;
    if (widget.startInAdminTab && widget.state.isAccountAdmin) {
      _activeTab = 1;
    }
    unawaited(_probeHubStatus());
    if (widget.state.isAccountAdmin) {
      unawaited(_loadAdminUsers());
    }
  }

  @override
  void dispose() {
    _hubUrlCtrl.dispose();
    _usernameCtrl.dispose();
    _displayNameCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPwdCtrl.dispose();
    _curPwdCtrl.dispose();
    _newPwdCtrl.dispose();
    _adminUserCtrl.dispose();
    _adminNameCtrl.dispose();
    _adminPwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _probeHubStatus() async {
    final st = await widget.state.fetchAuthStatus(hubUrl: _hubUrlCtrl.text.trim());
    if (!mounted) return;
    setState(() {
      _authStatus = st;
      if (st != null && st.needsSetup) {
        _isRegisterMode = true;
      }
    });
  }

  Future<void> _loadAdminUsers() async {
    try {
      await widget.state.loadAdminUsers();
    } catch (_) {}
  }

  Future<void> _submitAuth() async {
    final hubUrl = _hubUrlCtrl.text.trim();
    final username = _usernameCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (hubUrl.isEmpty || username.isEmpty || password.isEmpty) {
      setState(() => _errorMsg = 'Vui lòng nhập đầy đủ Hub URL, Tên đăng nhập và Mật khẩu.');
      return;
    }
    if (_isRegisterMode) {
      if (password.length < 6) {
        setState(() => _errorMsg = 'Mật khẩu phải có ít nhất 6 ký tự.');
        return;
      }
      if (password != _confirmPwdCtrl.text) {
        setState(() => _errorMsg = 'Mật khẩu nhập lại không khớp.');
        return;
      }
    }

    setState(() {
      _busy = true;
      _errorMsg = null;
      _successMsg = null;
    });

    try {
      if (_isRegisterMode) {
        await widget.state.registerWithAccount(
          hubUrl: hubUrl,
          username: username,
          password: password,
          displayName: _displayNameCtrl.text.trim(),
        );
      } else {
        await widget.state.loginWithAccount(
          hubUrl: hubUrl,
          username: username,
          password: password,
        );
      }
      if (!mounted) return;
      _passwordCtrl.clear();
      _confirmPwdCtrl.clear();
      setState(() {
        _busy = false;
        _successMsg = _isRegisterMode
            ? 'Đã tạo tài khoản và đồng bộ thiết bị thành công!'
            : 'Đăng nhập & đồng bộ thiết bị thành công!';
      });
      if (widget.state.isAccountAdmin) {
        unawaited(_loadAdminUsers());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorMsg = e.toString();
      });
    }
  }

  Future<void> _submitChangePassword() async {
    if (_curPwdCtrl.text.isEmpty || _newPwdCtrl.text.length < 6) {
      setState(() => _errorMsg = 'Nhập mật khẩu hiện tại và mật khẩu mới (>= 6 ký tự).');
      return;
    }
    setState(() {
      _busy = true;
      _errorMsg = null;
      _successMsg = null;
    });
    try {
      await widget.state.changeAccountPassword(
        currentPassword: _curPwdCtrl.text,
        newPassword: _newPwdCtrl.text,
      );
      if (!mounted) return;
      _curPwdCtrl.clear();
      _newPwdCtrl.clear();
      setState(() {
        _busy = false;
        _showChangePwd = false;
        _successMsg = 'Đã đổi mật khẩu thành công.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorMsg = e.toString();
      });
    }
  }

  Future<void> _submitAdminCreateUser() async {
    final u = _adminUserCtrl.text.trim();
    final p = _adminPwdCtrl.text;
    if (u.length < 3 || p.length < 6) {
      setState(() => _errorMsg = 'Username >= 3 ký tự và mật khẩu >= 6 ký tự.');
      return;
    }
    setState(() {
      _busy = true;
      _errorMsg = null;
      _successMsg = null;
    });
    try {
      await widget.state.createAdminUser(
        username: u,
        password: p,
        displayName: _adminNameCtrl.text.trim(),
        role: _adminNewRole,
      );
      if (!mounted) return;
      _adminUserCtrl.clear();
      _adminNameCtrl.clear();
      _adminPwdCtrl.clear();
      setState(() {
        _busy = false;
        _showCreateUser = false;
        _successMsg = 'Đã tạo tài khoản @$u thành công!';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorMsg = e.toString();
      });
    }
  }

  Future<void> _promptResetUserPassword(AgentUserAccount user) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: T3Colors.surface(ctx),
        title: Text('Đặt lại mật khẩu cho @${user.username}'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Mật khẩu mới (>= 6 ký tự)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    final newPwd = ctrl.text;
    ctrl.dispose();
    if (ok != true || newPwd.length < 6) return;
    try {
      await widget.state.updateAdminUser(user.userId, newPassword: newPwd);
      if (mounted) {
        setState(() => _successMsg = 'Đã đặt lại mật khẩu cho @${user.username}.');
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final accent = T3Colors.accent(context);

    return ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final isLoggedIn = st.isUserLoggedIn;
        final isAdmin = st.isAccountAdmin;

        return SafeArea(
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
                child: Row(
                  children: [
                    Icon(
                      CupertinoIcons.person_crop_circle,
                      size: 22,
                      color: accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isLoggedIn
                                ? 'Tài khoản & Đồng bộ đa thiết bị'
                                : 'Đăng nhập / Tạo tài khoản AI Agent',
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          Text(
                            'Đồng bộ thiết bị giữa iPhone, macOS & Windows PC',
                            style: TextStyle(
                              fontSize: 12,
                              color: T3Colors.inkSecondary(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Đóng',
                      icon: const Icon(CupertinoIcons.xmark, size: 18),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),

              if (isAdmin)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: SegmentedButton<int>(
                    segments: [
                      ButtonSegment(
                        value: 0,
                        label: Text(isLoggedIn ? 'Tài khoản & Máy' : 'Đăng nhập'),
                        icon: const Icon(CupertinoIcons.person, size: 15),
                      ),
                      ButtonSegment(
                        value: 1,
                        label: Text('Quản lý User (${st.adminUsers.length})'),
                        icon: const Icon(CupertinoIcons.person_2, size: 15),
                      ),
                    ],
                    selected: {_activeTab},
                    onSelectionChanged: (s) {
                      if (s.isEmpty) return;
                      setState(() {
                        _activeTab = s.first;
                        _errorMsg = null;
                        _successMsg = null;
                      });
                      if (_activeTab == 1) {
                        unawaited(_loadAdminUsers());
                      }
                    },
                  ),
                ),

              Divider(height: 1, color: T3Colors.border(context)),

              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    16,
                    20,
                    MediaQuery.viewInsetsOf(context).bottom + 24,
                  ),
                  children: [
                    if (_errorMsg != null) ...[
                      _BannerBox(
                        message: _errorMsg!,
                        color: T3Colors.redOf(context),
                        icon: CupertinoIcons.exclamationmark_triangle_fill,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_successMsg != null) ...[
                      _BannerBox(
                        message: _successMsg!,
                        color: T3Colors.greenOf(context),
                        icon: CupertinoIcons.checkmark_circle_fill,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_activeTab == 1 && isAdmin)
                      _buildAdminUsersTab(context, st, accent)
                    else if (isLoggedIn)
                      _buildSignedInAccountTab(context, st, accent)
                    else
                      _buildLoginRegisterForm(context, accent),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLoginRegisterForm(BuildContext context, Color accent) {
    final allowRegister = _authStatus?.allowSelfRegister ?? true;
    final needsSetup = _authStatus?.needsSetup ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (needsSetup) ...[
          _BannerBox(
            message:
                'Hub chưa có tài khoản nào — tài khoản đầu tiên bạn tạo sẽ tự động là Quản trị viên (Admin).',
            color: T3Colors.amberOf(context),
            icon: CupertinoIcons.sparkles,
          ),
          const SizedBox(height: 12),
        ],
        if (allowRegister || needsSetup) ...[
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Đăng nhập')),
              ButtonSegment(value: true, label: Text('Tạo tài khoản mới')),
            ],
            selected: {_isRegisterMode},
            onSelectionChanged: (s) {
              if (s.isNotEmpty) {
                setState(() {
                  _isRegisterMode = s.first;
                  _errorMsg = null;
                });
              }
            },
          ),
          const SizedBox(height: 14),
        ],
        TextField(
          controller: _hubUrlCtrl,
          autocorrect: false,
          onSubmitted: (_) => _probeHubStatus(),
          decoration: InputDecoration(
            labelText: 'Địa chỉ Hub Gateway',
            hintText: 'https://agent.hoangquoc.click',
            prefixIcon: const Icon(CupertinoIcons.globe, size: 18),
            border: const OutlineInputBorder(),
            isDense: true,
            suffixIcon: IconButton(
              tooltip: 'Kiểm tra Hub',
              icon: const Icon(CupertinoIcons.refresh, size: 16),
              onPressed: _probeHubStatus,
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _usernameCtrl,
          autocorrect: false,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Tên đăng nhập (Username)',
            hintText: 'vd: hoangquoc',
            prefixIcon: Icon(CupertinoIcons.person, size: 18),
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        if (_isRegisterMode) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _displayNameCtrl,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Tên hiển thị (Tùy chọn)',
              hintText: 'vd: Hoàng Quốc',
              prefixIcon: Icon(CupertinoIcons.tag, size: 18),
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _passwordCtrl,
          obscureText: _obscurePwd,
          textInputAction:
              _isRegisterMode ? TextInputAction.next : TextInputAction.done,
          onSubmitted: (_) {
            if (!_isRegisterMode) _submitAuth();
          },
          decoration: InputDecoration(
            labelText: 'Mật khẩu',
            prefixIcon: const Icon(CupertinoIcons.lock, size: 18),
            border: const OutlineInputBorder(),
            isDense: true,
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePwd ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
                size: 18,
              ),
              onPressed: () => setState(() => _obscurePwd = !_obscurePwd),
            ),
          ),
        ),
        if (_isRegisterMode) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _confirmPwdCtrl,
            obscureText: _obscurePwd,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submitAuth(),
            decoration: const InputDecoration(
              labelText: 'Nhập lại mật khẩu',
              prefixIcon: Icon(CupertinoIcons.lock_shield, size: 18),
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: T3Colors.onAccent(context),
            minimumSize: const Size.fromHeight(46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: _busy ? null : _submitAuth,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  _isRegisterMode
                      ? CupertinoIcons.person_add
                      : CupertinoIcons.arrow_right_circle,
                  size: 18,
                ),
          label: Text(
            _isRegisterMode
                ? (needsSetup ? 'Tạo tài khoản Admin & Bắt đầu' : 'Tạo tài khoản & Đăng nhập')
                : 'Đăng nhập & Đồng bộ thiết bị',
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Mẹo: Sau khi đăng nhập, chỉ cần dùng cùng tài khoản này trên iPhone, macOS, Windows PC và trong Bộ cài 1-Click để mọi máy tự động hiển thị đúng vào tài khoản của bạn.',
          style: TextStyle(
            fontSize: 12,
            height: 1.45,
            color: T3Colors.inkSecondary(context),
          ),
        ),
      ],
    );
  }

  Widget _buildSignedInAccountTab(
    BuildContext context,
    AgentState st,
    Color accent,
  ) {
    final user = st.currentUser!;
    final initials = user.displayName.trim().isNotEmpty
        ? user.displayName.trim()[0].toUpperCase()
        : 'U';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Profile summary card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: T3Colors.elevated(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: T3Colors.border(context), width: 0.75),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: accent,
                foregroundColor: T3Colors.onAccent(context),
                child: Text(
                  initials,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            user.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: T3Colors.ink(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: user.isAdmin
                                ? T3Colors.amberOf(context).withValues(alpha: 0.16)
                                : T3Colors.greenOf(context).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            user.isAdmin ? 'Admin' : 'User',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: user.isAdmin
                                  ? T3Colors.amberOf(context)
                                  : T3Colors.greenOf(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '@${user.username} · ${AgentGatewayClient.hubRootFromUrl(st.baseUrl)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: T3Colors.inkSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: st.isSyncingAccount
                  ? null
                  : () async {
                      await st.pushSyncProfile();
                      await st.syncAccountFromHub(applyRemotePrefs: true);
                      if (mounted) {
                        setState(() => _successMsg = 'Đã đồng bộ cấu hình & thiết bị mới nhất!');
                      }
                    },
              icon: st.isSyncingAccount
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(CupertinoIcons.cloud_download, size: 16),
              label: const Text('Đồng bộ ngay'),
            ),
            OutlinedButton.icon(
              onPressed: () => setState(() => _showChangePwd = !_showChangePwd),
              icon: const Icon(CupertinoIcons.lock_rotation, size: 16),
              label: const Text('Đổi mật khẩu'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: T3Colors.redOf(context),
              ),
              onPressed: () async {
                await st.logoutAccount();
                if (mounted) {
                  setState(() => _successMsg = 'Đã đăng xuất khỏi tài khoản.');
                }
              },
              icon: const Icon(CupertinoIcons.square_arrow_right, size: 16),
              label: const Text('Đăng xuất'),
            ),
          ],
        ),

        if (_showChangePwd) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: T3Colors.elevated(context),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _curPwdCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Mật khẩu hiện tại',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _newPwdCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Mật khẩu mới (>= 6 ký tự)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: _busy ? null : _submitChangePassword,
                  child: const Text('Lưu mật khẩu mới'),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 18),
        Text(
          'Thiết bị gắn với tài khoản (${st.relayMachines.length})',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: T3Colors.ink(context),
          ),
        ),
        const SizedBox(height: 6),
        if (st.relayMachines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Chưa có máy Mac/Windows/Ubuntu nào gắn vào tài khoản này. Chạy bộ cài AgentCommand-1Click.zip và đăng nhập "@${user.username}" trên máy tính để máy tự xuất hiện tại đây.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: T3Colors.inkSecondary(context),
              ),
            ),
          )
        else
          for (final m in st.relayMachines)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: T3Colors.elevated(context),
                borderRadius: BorderRadius.circular(14),
              ),
              child: ListTile(
                leading: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      iconForAgentOs(m.os),
                      color: T3Colors.ink(context),
                    ),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: m.connected
                              ? T3Colors.greenOf(context)
                              : T3Colors.inkMuted(context),
                          border: Border.all(
                            color: T3Colors.elevated(context),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                title: Text(
                  st.displayNameForRelayMachine(m),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                subtitle: Text(
                  '${m.connected ? "Online" : "Offline"} · ${m.os}${m.ownerUsername.isNotEmpty && user.isAdmin ? " · @${m.ownerUsername}" : ""}',
                  style: TextStyle(
                    fontSize: 12,
                    color: T3Colors.inkSecondary(context),
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (m.connected)
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                          unawaited(st.connectRelayMachine(m));
                        },
                        child: const Text('Mở'),
                      ),
                    IconButton(
                      tooltip: 'Gỡ thiết bị khỏi tài khoản',
                      icon: Icon(
                        CupertinoIcons.trash,
                        size: 16,
                        color: T3Colors.redOf(context),
                      ),
                      onPressed: () async {
                        try {
                          await st.removeEnrolledDevice(m.machineId);
                        } catch (e) {
                          if (mounted) setState(() => _errorMsg = e.toString());
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildAdminUsersTab(
    BuildContext context,
    AgentState st,
    Color accent,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: T3Colors.elevated(context),
            borderRadius: BorderRadius.circular(14),
          ),
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Cho phép người dùng tự tạo tài khoản',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              st.allowSelfRegister
                  ? 'Nút "Tạo tài khoản mới" đang mở trên app & bộ cài 1-Click.'
                  : 'Chỉ Admin mới có thể tạo user mới.',
              style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context)),
            ),
            value: st.allowSelfRegister,
            onChanged: (v) async {
              try {
                await st.setAllowSelfRegister(v);
              } catch (e) {
                if (mounted) setState(() => _errorMsg = e.toString());
              }
            },
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                'Danh sách User (${st.adminUsers.length})',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: () => setState(() => _showCreateUser = !_showCreateUser),
              icon: Icon(
                _showCreateUser ? CupertinoIcons.xmark : CupertinoIcons.person_add,
                size: 15,
              ),
              label: Text(_showCreateUser ? 'Đóng' : 'Tạo User mới'),
            ),
          ],
        ),
        if (_showCreateUser) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: T3Colors.elevated(context),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _adminUserCtrl,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Tên đăng nhập (Username)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _adminNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên hiển thị',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _adminPwdCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Mật khẩu (>= 6 ký tự)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'user', label: Text('User thường')),
                    ButtonSegment(value: 'admin', label: Text('Quản trị (Admin)')),
                  ],
                  selected: {_adminNewRole},
                  onSelectionChanged: (s) {
                    if (s.isNotEmpty) setState(() => _adminNewRole = s.first);
                  },
                ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: T3Colors.onAccent(context),
                  ),
                  onPressed: _busy ? null : _submitAdminCreateUser,
                  child: const Text('Tạo tài khoản'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (st.adminUsers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'Chưa có tài khoản User nào được tạo. Bấm "Tạo User mới" ở trên để bắt đầu.',
              style: TextStyle(
                fontSize: 12.5,
                color: T3Colors.inkSecondary(context),
              ),
            ),
          )
        else
          for (final u in st.adminUsers)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: T3Colors.elevated(context),
                borderRadius: BorderRadius.circular(14),
              ),
              child: ListTile(
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        u.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '@${u.username}',
                      style: TextStyle(
                        fontSize: 12,
                        color: T3Colors.inkSecondary(context),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  '${u.isAdmin ? "Admin" : "User"} · ${u.deviceCount} thiết bị · ${u.isActive ? "Đang hoạt động" : "Đã khóa"}',
                  style: TextStyle(
                    fontSize: 12,
                    color: u.isActive
                        ? T3Colors.inkSecondary(context)
                        : T3Colors.redOf(context),
                  ),
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (action) async {
                    try {
                      if (action == 'toggle_active') {
                        await st.updateAdminUser(u.userId, isActive: !u.isActive);
                      } else if (action == 'reset_pwd') {
                        await _promptResetUserPassword(u);
                      } else if (action == 'delete') {
                        await st.deleteAdminUser(u.userId);
                      }
                    } catch (e) {
                      if (mounted) setState(() => _errorMsg = e.toString());
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'reset_pwd',
                      child: Text('Đặt lại mật khẩu…'),
                    ),
                    PopupMenuItem(
                      value: 'toggle_active',
                      child: Text(u.isActive ? 'Khóa tài khoản' : 'Mở khóa tài khoản'),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Xóa tài khoản'),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _BannerBox extends StatelessWidget {
  const _BannerBox({
    required this.message,
    required this.color,
    required this.icon,
  });

  final String message;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 0.75),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: T3Colors.ink(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
