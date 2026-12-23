import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import 't3_theme.dart';

/// Modal sheet for managing isolated Antigravity ACP Google accounts
/// (add account, remote Google OAuth sign-in via `agy acp --login`, switch, logout, delete).
Future<void> showAntigravityAccountsSheet(
  BuildContext context, {
  required AgentState state,
  required Color accent,
}) async {
  unawaited(state.refreshAntigravityProfiles());
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: T3Colors.surface(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) => _AntigravityAccountsSheetBody(
      state: state,
      accent: accent,
    ),
  );
}

class _AntigravityAccountsSheetBody extends StatefulWidget {
  const _AntigravityAccountsSheetBody({
    required this.state,
    required this.accent,
  });

  final AgentState state;
  final Color accent;

  @override
  State<_AntigravityAccountsSheetBody> createState() =>
      _AntigravityAccountsSheetBodyState();
}

class _AntigravityAccountsSheetBodyState
    extends State<_AntigravityAccountsSheetBody> {
  final TextEditingController _codeCtrl = TextEditingController();

  bool _startingLogin = false;
  bool _completingLogin = false;
  bool _isStagedNewLogin = false;
  AntigravityLoginFlow? _activeFlow;
  String? _activeFlowProfileName;
  String? _inlineError;
  String? _inlineSuccess;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onStateChanged);
    final danglingFlow = _activeFlow;
    if (danglingFlow != null && danglingFlow.flowId.isNotEmpty) {
      unawaited(widget.state.cancelAntigravityLogin(danglingFlow.flowId));
    }
    _codeCtrl.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  /// Login-first ACP OAuth flow: no upfront name required.
  /// Profile is only created after Google sign-in succeeds, defaulting name to Google email.
  Future<void> _startNewAccountLogin() async {
    setState(() {
      _inlineError = null;
      _inlineSuccess = null;
      _startingLogin = true;
    });
    try {
      final flow = await widget.state.startNewAntigravityLogin();
      if (!mounted) return;
      _codeCtrl.clear();
      setState(() {
        _activeFlow = flow;
        _isStagedNewLogin = true;
        _activeFlowProfileName = 'tài khoản Google mới';
      });
      unawaited(_openGoogleLoginUrl(auto: true));
    } catch (e) {
      if (mounted) {
        final msg = e.toString();
        setState(() {
          _inlineError = msg.contains('(404)') || msg.contains('(405)')
              ? 'Máy "${widget.state.activeHost?.name ?? widget.state.baseUrl}" đang chạy Gateway cũ, cần cập nhật Bộ cài 1-Click v2.3.2 để dùng đăng nhập Google trực tiếp.'
              : msg;
        });
      }
    } finally {
      if (mounted) setState(() => _startingLogin = false);
    }
  }

  Future<void> _startLoginForProfile(AntigravityProfileInfo profile) async {
    setState(() {
      _inlineError = null;
      _inlineSuccess = null;
      _startingLogin = true;
    });
    try {
      final flow = await widget.state.startAntigravityLogin(profile.id);
      if (!mounted) return;
      _codeCtrl.clear();
      setState(() {
        _activeFlow = flow;
        _isStagedNewLogin = false;
        _activeFlowProfileName = profile.name;
      });
      unawaited(_openGoogleLoginUrl(auto: true));
    } catch (e) {
      if (mounted) setState(() => _inlineError = e.toString());
    } finally {
      if (mounted) setState(() => _startingLogin = false);
    }
  }

  Future<void> _openGoogleLoginUrl({bool auto = false}) async {
    final urlStr = _activeFlow?.authorizationUrl ?? '';
    final uri = Uri.tryParse(urlStr);
    if (uri == null) return;
    if (!auto) HapticFeedback.selectionClick();
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        await Clipboard.setData(ClipboardData(text: urlStr));
        setState(
          () => _inlineSuccess =
              'Trình duyệt không tự mở được — đã tự động chép liên kết Google vào Clipboard để bạn dán lên trình duyệt.',
        );
      }
    } catch (_) {
      if (mounted) {
        await Clipboard.setData(ClipboardData(text: urlStr));
        setState(
          () => _inlineSuccess =
              'Đã chép liên kết Google vào Clipboard — hãy dán vào trình duyệt để đăng nhập.',
        );
      }
    }
  }

  Future<void> _copyGoogleLoginUrl() async {
    final urlStr = _activeFlow?.authorizationUrl ?? '';
    if (urlStr.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: urlStr));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    setState(() => _inlineSuccess = 'Đã chép liên kết đăng nhập Google ACP.');
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final txt = data?.text?.trim() ?? '';
    if (txt.isEmpty || !mounted) return;
    _codeCtrl.text = txt;
    setState(() => _inlineError = null);
  }

  Future<void> _completeLogin() async {
    final flow = _activeFlow;
    if (flow == null) return;
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) {
      setState(
        () => _inlineError = 'Dán mã xác nhận (hoặc URL trang đích) từ Google.',
      );
      return;
    }
    setState(() {
      _completingLogin = true;
      _inlineError = null;
      _inlineSuccess = null;
    });
    try {
      String finalName;
      if (_isStagedNewLogin || flow.profileId.isEmpty) {
        final created = await widget.state.completeNewAntigravityLogin(
          flowId: flow.flowId,
          code: code,
        );
        finalName = created?.name ?? created?.email ?? 'tài khoản mới';
      } else {
        await widget.state.completeAntigravityLogin(
          profileId: flow.profileId,
          flowId: flow.flowId,
          code: code,
        );
        finalName = _activeFlowProfileName ?? 'tài khoản';
      }
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      _codeCtrl.clear();
      setState(() {
        _activeFlow = null;
        _isStagedNewLogin = false;
        _activeFlowProfileName = null;
        _inlineSuccess =
            'Đã đăng nhập ACP & kích hoạt "$finalName". Bấm biểu tượng bút chì nếu muốn đặt lại tên gợi nhớ.';
      });
    } catch (e) {
      if (mounted) setState(() => _inlineError = e.toString());
    } finally {
      if (mounted) setState(() => _completingLogin = false);
    }
  }

  Future<void> _cancelLogin() async {
    final flow = _activeFlow;
    setState(() {
      _activeFlow = null;
      _isStagedNewLogin = false;
      _activeFlowProfileName = null;
      _inlineError = null;
    });
    if (flow != null && flow.flowId.isNotEmpty) {
      await widget.state.cancelAntigravityLogin(flow.flowId);
    }
  }

  Future<void> _showRenameDialog(AntigravityProfileInfo profile) async {
    final ctrl = TextEditingController(text: profile.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: const Text('Đổi tên tài khoản ACP'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 60,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.of(dlgCtx).pop(v),
          decoration: InputDecoration(
            labelText: 'Tên hiển thị',
            hintText: profile.email ?? 'Nhập tên gợi nhớ…',
            helperText: 'Để trống để quay về mặc định theo địa chỉ email.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(null),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dlgCtx).pop(ctrl.text),
            child: const Text('Lưu tên'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName == null || !mounted) return;
    try {
      final updated =
          await widget.state.renameAntigravityProfile(profile.id, newName);
      if (mounted) {
        setState(() {
          _inlineError = null;
          _inlineSuccess =
              'Đã đổi tên thành "${updated?.name ?? newName.trim()}".';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _inlineError = e.toString());
    }
  }

  Future<void> _confirmDelete(AntigravityProfileInfo profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: const Text('Xóa tài khoản ACP?'),
        content: Text(
          'Xóa "${profile.name}" sẽ xóa phiên đăng nhập riêng của tài khoản này trên máy chủ (không ảnh hưởng Antigravity IDE).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: T3Colors.red),
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.state.deleteAntigravityProfile(profile.id);
    if (mounted) {
      setState(() => _inlineSuccess = 'Đã xóa tài khoản "${profile.name}".');
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final profiles = st.antigravityProfiles;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final accent = T3Colors.accent(context);
    final onAccent = T3Colors.onAccent(context);
    final busy =
        st.isManagingAntigravityProfile || _startingLogin || _completingLogin;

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
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tài khoản Antigravity ACP',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: T3Colors.ink(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Máy đích: ${st.activeHost?.name ?? st.baseUrl} · Mỗi tài khoản lưu tách biệt, không ảnh hưởng Antigravity IDE.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: T3Colors.inkSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Xong'),
                  ),
                ],
              ),
              if (_inlineError != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: T3Colors.redOf(context).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _inlineError!,
                    style: TextStyle(
                      fontSize: 13,
                      color: T3Colors.redOf(context),
                    ),
                  ),
                ),
              ],
              if (_inlineSuccess != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: T3Colors.greenOf(context).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _inlineSuccess!,
                    style: TextStyle(
                      fontSize: 13,
                      color: T3Colors.greenOf(context),
                    ),
                  ),
                ),
              ],
              if (_activeFlow != null) ...[
                const SizedBox(height: 14),
                _buildRemoteLoginCard(context, accent, onAccent),
              ],
              const SizedBox(height: 14),
              if (!st.supportsAntigravityProfiles && profiles.isEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: T3Colors.amberOf(context).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Máy "${st.activeHost?.name ?? st.baseUrl}" đang chạy Gateway phiên bản cũ, chưa hỗ trợ đa tài khoản ACP. Hãy cập nhật Bộ cài 1-Click mới nhất từ update.hoangquoc.click.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: T3Colors.ink(context),
                    ),
                  ),
                )
              else if (profiles.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Chưa có tài khoản Antigravity nào được cấu hình trên máy này.',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                )
              else
                for (var i = 0; i < profiles.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _buildProfileTile(context, profiles[i], busy),
                ],
              const SizedBox(height: 14),
              if (_activeFlow == null && st.supportsAntigravityProfiles)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: busy ? null : _startNewAccountLogin,
                  icon: _startingLogin
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(CupertinoIcons.person_add, size: 18),
                  label: Text(
                    _startingLogin
                        ? 'Đang tạo liên kết Google ACP…'
                        : 'Thêm tài khoản Antigravity ACP (Google)',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProfileTile(
    BuildContext context,
    AntigravityProfileInfo p,
    bool busy,
  ) {
    final isActive = p.id == widget.state.activeAntigravityProfileId || p.isActive;
    final subtitleText = p.email != null && p.email!.isNotEmpty
        ? (p.tier != null && p.tier!.isNotEmpty ? '${p.email} · ${p.tier}' : p.email!)
        : (p.signedIn
            ? 'Đã đăng nhập Google'
            : (p.isDefault ? 'Dùng phiên Antigravity IDE hiện tại' : 'Chưa đăng nhập — bấm để kết nối Google'));

    return Material(
      color: isActive ? T3Colors.activeWash(context) : T3Colors.elevated(context),
      borderRadius: BorderRadius.circular(16),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: isActive
                ? T3Colors.accent(context).withValues(alpha: 0.35)
                : Colors.transparent,
          ),
        ),
        leading: CircleAvatar(
          backgroundColor: T3Colors.surface(context),
          child: Icon(
            p.signedIn || p.isDefault
                ? CupertinoIcons.person_crop_circle_fill
                : CupertinoIcons.person_crop_circle_badge_exclam,
            size: 20,
            color: isActive
                ? T3Colors.accent(context)
                : (p.signedIn || p.isDefault
                    ? T3Colors.ink(context)
                    : T3Colors.amberOf(context)),
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                p.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
            if (isActive)
              Container(
                margin: const EdgeInsets.only(left: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: T3Colors.greenOf(context).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Đang dùng',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: T3Colors.greenOf(context),
                  ),
                ),
              ),
          ],
        ),
        subtitle: Text(
          subtitleText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            color: (!p.signedIn && !p.isDefault)
                ? T3Colors.amberOf(context)
                : T3Colors.inkSecondary(context),
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!p.isDefault)
              IconButton(
                tooltip: 'Đổi tên ${p.name}',
                constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
                icon: Icon(
                  CupertinoIcons.pencil,
                  size: 16,
                  color: T3Colors.inkSecondary(context),
                ),
                onPressed: busy ? null : () => _showRenameDialog(p),
              ),
            if (!p.isDefault)
              IconButton(
                tooltip: p.signedIn ? 'Đăng nhập lại ${p.name}' : 'Đăng nhập Google cho ${p.name}',
                constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
                icon: Icon(
                  CupertinoIcons.link,
                  size: 17,
                  color: T3Colors.accent(context),
                ),
                onPressed: busy ? null : () => _startLoginForProfile(p),
              ),
            if (!p.isDefault && p.signedIn)
              IconButton(
                tooltip: 'Đăng xuất ${p.name}',
                constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
                icon: Icon(
                  CupertinoIcons.square_arrow_right,
                  size: 17,
                  color: T3Colors.inkSecondary(context),
                ),
                onPressed: busy
                    ? null
                    : () async {
                        await widget.state.logoutAntigravityProfile(p.id);
                        if (mounted) {
                          setState(
                            () => _inlineSuccess = 'Đã đăng xuất "${p.name}".',
                          );
                        }
                      },
              ),
            if (!p.isDefault)
              IconButton(
                tooltip: 'Xóa ${p.name}',
                constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
                icon: Icon(
                  CupertinoIcons.trash,
                  size: 17,
                  color: T3Colors.redOf(context),
                ),
                onPressed: busy ? null : () => _confirmDelete(p),
              ),
          ],
        ),
        onTap: busy
            ? null
            : () async {
                HapticFeedback.selectionClick();
                if (!p.isDefault && !p.signedIn) {
                  await _startLoginForProfile(p);
                  return;
                }
                final ok = await widget.state.activateAntigravityProfile(p.id);
                if (ok && mounted) {
                  setState(() {
                    _inlineError = null;
                    _inlineSuccess = 'Đã chuyển Antigravity ACP sang "${p.name}".';
                  });
                }
              },
      ),
    );
  }

  Widget _buildRemoteLoginCard(
    BuildContext context,
    Color accent,
    Color onAccent,
  ) {
    final titleText = _isStagedNewLogin
        ? 'Đăng nhập Google cho Antigravity ACP'
        : 'Đăng nhập lại "${_activeFlowProfileName ?? 'tài khoản'}"';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: T3Colors.elevated(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.shield_lefthalf_fill, size: 17, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  titleText,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: T3Colors.ink(context),
                  ),
                ),
              ),
              TextButton(
                onPressed: _completingLogin ? null : _cancelLogin,
                child: const Text('Hủy'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Bước 1: Đăng nhập Google trên trình duyệt (tên tài khoản sẽ tự đặt theo email sau khi hoàn tất), sau đó sao chép mã xác nhận hoặc nguyên URL trang đích.',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: T3Colors.inkSecondary(context),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _completingLogin ? null : _openGoogleLoginUrl,
                  icon: const Icon(CupertinoIcons.arrow_up_right_square, size: 16),
                  label: const Text('Mở đăng nhập Google'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _completingLogin ? null : _copyGoogleLoginUrl,
                icon: const Icon(CupertinoIcons.doc_on_doc, size: 15),
                label: const Text('Chép'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Bước 2: Dán mã xác nhận (hoặc nguyên URL callback) vào ô dưới đây:',
            style: TextStyle(
              fontSize: 12.5,
              color: T3Colors.inkSecondary(context),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _codeCtrl,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _completeLogin(),
            decoration: InputDecoration(
              hintText: 'Dán mã hoặc URL https://antigravity.google/oauth-callback?...',
              filled: true,
              fillColor: T3Colors.surface(context),
              suffixIcon: IconButton(
                tooltip: 'Dán từ Clipboard',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: Icon(
                  CupertinoIcons.doc_on_clipboard,
                  size: 18,
                  color: T3Colors.inkSecondary(context),
                ),
                onPressed: _pasteFromClipboard,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: T3Colors.greenOf(context),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _completingLogin ? null : _completeLogin,
            child: _completingLogin
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    'Hoàn tất & Kích hoạt tài khoản',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
          ),
        ],
      ),
    );
  }
}
