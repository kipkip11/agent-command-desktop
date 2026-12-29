import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/desktop_preferences.dart';
import '../services/agent_gateway_client.dart';
import '../services/agent_state.dart';
import '../services/desktop_update_service.dart';
import '../widgets/account_auth_sheet.dart';
import '../widgets/antigravity_accounts_sheet.dart';
import '../widgets/desktop_pairing_dialog.dart';
import '../widgets/fleet_clusters_sheet.dart';
import '../widgets/host_setup_sheet.dart';
import '../widgets/machine_picker_sheet.dart';
import '../widgets/model_quota_sheet.dart';
import '../widgets/rename_host_sheet.dart';
import '../widgets/t3_theme.dart';

class HostsSettingsView extends StatefulWidget {
  const HostsSettingsView({
    super.key,
    required this.state,
    required this.prefs,
    this.updateService,
    this.onBackToThreads,
    this.onOpenGroupWorkspace,
  });

  final AgentState state;
  final DesktopPreferences prefs;
  final DesktopUpdateService? updateService;
  final VoidCallback? onBackToThreads;
  final VoidCallback? onOpenGroupWorkspace;

  @override
  State<HostsSettingsView> createState() => _HostsSettingsViewState();
}

class _HostsSettingsViewState extends State<HostsSettingsView> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _tokenCtrl = TextEditingController();

  bool _obscureToken = true;
  bool _saving = false;
  bool _discoveringLocal = false;
  String? _statusMessage;
  String? _syncedHostId;

  @override
  void initState() {
    super.initState();
    _syncControllersFromState();
  }

  @override
  void didUpdateWidget(covariant HostsSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_syncedHostId != widget.state.activeHostId) {
      _syncControllersFromState();
    }
  }

  void _syncControllersFromState() {
    final active = widget.state.activeHost;
    _syncedHostId = widget.state.activeHostId;
    _nameCtrl.text = active?.name ?? '';
    _urlCtrl.text = widget.state.baseUrl;
    _tokenCtrl.text = widget.state.token;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveCurrentHost({bool createNew = false}) async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      setState(() => _statusMessage = 'Vui lòng nhập URL Gateway.');
      return;
    }
    setState(() {
      _saving = true;
      _statusMessage = null;
    });
    await widget.state.saveCredentials(
      url: url,
      token: _tokenCtrl.text.trim(),
      name: _nameCtrl.text.trim().isEmpty ? null : _nameCtrl.text.trim(),
      createNewHost: createNew,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      _statusMessage = widget.state.isConnected
          ? 'Đã kết nối thành công tới ${widget.state.activeHost?.name ?? url}.'
          : (widget.state.lastConnectionError ?? 'Không kết nối được tới máy chủ.');
    });
  }

  Future<void> _openPairingDialog({bool createNew = false}) async {
    final payload = await showDesktopPairingDialog(context);
    if (payload == null || !mounted) return;
    _urlCtrl.text = payload.url;
    _tokenCtrl.text = payload.token;
    await _saveCurrentHost(createNew: createNew);
  }

  Future<void> _autoDiscoverLocal({bool preferLoopback = false}) async {
    setState(() {
      _discoveringLocal = true;
      _statusMessage = null;
    });
    final (_, msg) = await widget.state.discoverAndApplyLocalGateway(
      preferLoopback: preferLoopback,
    );
    if (!mounted) return;
    _syncControllersFromState();
    setState(() {
      _discoveringLocal = false;
      _statusMessage = msg;
    });
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final prefs = widget.prefs;
    final accent = T3Colors.accent(context);
    final relayMachines = st.relayMachines;
    final isMac = Platform.isMacOS;

    return ListenableBuilder(
      listenable: Listenable.merge([
        st,
        prefs,
        if (widget.updateService != null) widget.updateService!,
      ]),
      builder: (context, _) {
        if (_syncedHostId != st.activeHostId && !_saving) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(_syncControllersFromState);
            }
          });
        }

        return Scaffold(
          backgroundColor: T3Colors.canvas(context),
          appBar: AppBar(
            backgroundColor: T3Colors.canvas(context),
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
            toolbarHeight: isMac ? 66 : 56,
            leading: widget.onBackToThreads != null
                ? Padding(
                    padding: EdgeInsets.only(top: isMac ? 14 : 0),
                    child: IconButton(
                      tooltip: 'Quay lại phiên làm việc',
                      icon: const Icon(CupertinoIcons.chevron_left),
                      onPressed: widget.onBackToThreads,
                    ),
                  )
                : null,
            title: Padding(
              padding: EdgeInsets.only(top: isMac ? 14 : 0),
              child: Text(
                'Máy chủ & Cài đặt Desktop',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
            actions: [
              Padding(
                padding: EdgeInsets.only(top: isMac ? 14 : 0),
                child: TextButton.icon(
                  onPressed: st.isRefreshing ? null : () => st.refreshAll(),
                  icon: st.isRefreshing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(CupertinoIcons.refresh, size: 15),
                  label: const Text('Làm mới'),
                ),
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
                children: [
                  // 0. User Account & Cross-Device Sync
                  _SectionCard(
                    title: 'Tài khoản User & Đồng bộ đa thiết bị',
                    subtitle: st.isUserLoggedIn
                        ? 'Đang đăng nhập: ${st.currentUser!.displayName} (@${st.currentUser!.username}) · Tự đồng bộ iPhone, macOS & Windows'
                        : 'Đăng nhập hoặc tạo tài khoản User để tự đồng bộ máy chủ & cài đặt giữa iPhone, macOS và Windows PC',
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: T3Colors.onAccent(context),
                          ),
                          onPressed: () =>
                              showAccountAuthSheet(context, state: st),
                          icon: Icon(
                            st.isUserLoggedIn
                                ? CupertinoIcons.person_crop_circle_fill
                                : CupertinoIcons.person_add,
                            size: 16,
                          ),
                          label: Text(
                            st.isUserLoggedIn
                                ? 'Hồ sơ @${st.currentUser!.username} & Thiết bị'
                                : 'Đăng nhập / Tạo tài khoản',
                          ),
                        ),
                        if (st.isAccountAdmin)
                          FilledButton.tonalIcon(
                            onPressed: () => showAccountAuthSheet(
                              context,
                              state: st,
                              startInAdminTab: true,
                            ),
                            icon: const Icon(CupertinoIcons.person_2, size: 16),
                            label: const Text('Quản lý User (Admin)'),
                          ),
                        if (st.isUserLoggedIn)
                          OutlinedButton.icon(
                            onPressed: st.isSyncingAccount
                                ? null
                                : () async {
                                    await st.pushSyncProfile();
                                    await st.syncAccountFromHub(
                                      applyRemotePrefs: true,
                                    );
                                  },
                            icon: const Icon(
                              CupertinoIcons.cloud_download,
                              size: 16,
                            ),
                            label: const Text('Đồng bộ ngay'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 1. Appearance & Desktop UX Preferences
                  _SectionCard(
                    title: 'Giao diện & Thao tác Desktop',
                    subtitle:
                        'Tùy chỉnh chế độ Sáng/Tối và cách gửi lệnh bằng bàn phím trên ${isMac ? "macOS" : "Windows"}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            Text(
                              'Chế độ hiển thị',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: T3Colors.ink(context),
                              ),
                            ),
                            SegmentedButton<ThemeMode>(
                              segments: const [
                                ButtonSegment(
                                  value: ThemeMode.system,
                                  label: Text('Hệ thống'),
                                  icon: Icon(CupertinoIcons.device_desktop, size: 15),
                                ),
                                ButtonSegment(
                                  value: ThemeMode.light,
                                  label: Text('Sáng'),
                                  icon: Icon(CupertinoIcons.sun_max, size: 15),
                                ),
                                ButtonSegment(
                                  value: ThemeMode.dark,
                                  label: Text('Tối'),
                                  icon: Icon(CupertinoIcons.moon, size: 15),
                                ),
                              ],
                              selected: {prefs.themeMode},
                              onSelectionChanged: (set) {
                                if (set.isNotEmpty) {
                                  unawaited(prefs.setThemeMode(set.first));
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Divider(height: 1, color: T3Colors.border(context)),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Nhấn Enter để gửi lệnh',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            prefs.sendOnEnter
                                ? 'Enter: gửi ngay · Shift+Enter: xuống dòng'
                                : 'Enter: xuống dòng · ${isMac ? "Cmd" : "Ctrl"}+Enter: gửi ngay',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: T3Colors.inkSecondary(context),
                            ),
                          ),
                          value: prefs.sendOnEnter,
                          onChanged: (v) => prefs.setSendOnEnter(v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 1b. Software Version & Automatic Updates
                  if (widget.updateService != null) ...[
                    Builder(
                      builder: (ctx) {
                        final upd = widget.updateService!;
                        final info = upd.availableUpdate;
                        return _SectionCard(
                          title: 'Phiên bản & Cập nhật tự động',
                          subtitle:
                              'Đang chạy HQ AI Studio v${upd.currentVersion} (${isMac ? "macOS" : (Platform.isLinux ? "Ubuntu/Linux" : "Windows")})${upd.latestGatewayVersion != null ? " · Gateway mới nhất: v${upd.latestGatewayVersion}" : ""}',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (upd.isDownloading || upd.isInstalling) ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    value: upd.isInstalling
                                        ? null
                                        : upd.progress,
                                    minHeight: 6,
                                    color: accent,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  upd.statusMessage ?? 'Đang cập nhật…',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: T3Colors.inkSecondary(ctx),
                                  ),
                                ),
                              ] else ...[
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: [
                                    if (info != null)
                                      FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: accent,
                                          foregroundColor:
                                              T3Colors.onAccent(ctx),
                                        ),
                                        onPressed: () => unawaited(
                                          upd.downloadAndInstallUpdate(),
                                        ),
                                        icon: const Icon(
                                          CupertinoIcons.arrow_down_circle_fill,
                                          size: 16,
                                        ),
                                        label: Text(
                                          'Cập nhật lên v${info.version} (${info.sizeLabel})',
                                        ),
                                      ),
                                    OutlinedButton.icon(
                                      onPressed: upd.isChecking
                                          ? null
                                          : () => unawaited(
                                                upd.checkForUpdates(
                                                  force: true,
                                                ),
                                              ),
                                      icon: upd.isChecking
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(
                                              CupertinoIcons.refresh,
                                              size: 15,
                                            ),
                                      label: const Text('Kiểm tra cập nhật'),
                                    ),
                                  ],
                                ),
                                if (upd.statusMessage != null) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    upd.statusMessage!,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: info != null
                                          ? accent
                                          : T3Colors.greenOf(ctx),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                                if (upd.errorMessage != null) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    upd.errorMessage!,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: T3Colors.redOf(ctx),
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 2. Quick Tools: Antigravity Accounts, Model Quotas, Approval Mode
                  _SectionCard(
                    title: 'Điều khiển AI Agent & Phê duyệt',
                    subtitle: 'Áp dụng cho máy đang chọn: ${st.activeHost?.name ?? "Chưa kết nối"}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: st.isConnected
                                  ? () {
                                      if (widget.onOpenGroupWorkspace != null) {
                                        widget.onOpenGroupWorkspace!();
                                      } else {
                                        unawaited(
                                          showFleetClustersSheet(
                                            context,
                                            state: st,
                                          ),
                                        );
                                      }
                                    }
                                  : null,
                              icon: const Icon(
                                CupertinoIcons.person_3_fill,
                                size: 16,
                              ),
                              label: Text(
                                'Nhóm AI đa máy (${st.groupRooms.length})',
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: st.isConnected
                                  ? () => showFleetClustersSheet(
                                        context,
                                        state: st,
                                        initialTab: 2,
                                      )
                                  : null,
                              icon: const Icon(
                                CupertinoIcons.time,
                                size: 16,
                              ),
                              label: const Text('Nhật ký ủy quyền & Fleet nâng cao'),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: st.isConnected
                                  ? () => showAntigravityAccountsSheet(
                                        context,
                                        state: st,
                                        accent: accent,
                                      )
                                  : null,
                              icon: const Icon(CupertinoIcons.person_2, size: 16),
                              label: Text(
                                'Tài khoản Antigravity (${st.antigravityProfiles.length})',
                              ),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: st.isConnected
                                  ? () => showModelAndQuotaSheet(
                                        context,
                                        state: st,
                                        accent: accent,
                                      )
                                  : null,
                              icon: const Icon(CupertinoIcons.gauge, size: 16),
                              label: const Text('Model & Hạn mức Quota'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => showHostSetupSheet(
                                context,
                                state: st,
                              ),
                              icon: const Icon(CupertinoIcons.doc_text, size: 16),
                              label: const Text('Hướng dẫn cài Gateway Mac / Windows / Ubuntu'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Divider(height: 1, color: T3Colors.border(context)),
                        const SizedBox(height: 12),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Chế độ phê duyệt lệnh (Tool Approval)',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: T3Colors.ink(context),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  st.approvalMode == 'auto'
                                      ? 'Tự động duyệt lệnh an toàn để Agent chạy liên tục.'
                                      : 'Hỏi xác nhận trước khi Agent thực thi lệnh/công cụ.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: T3Colors.inkSecondary(context),
                                  ),
                                ),
                              ],
                            ),
                            SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(value: 'auto', label: Text('Tự động')),
                                ButtonSegment(value: 'manual', label: Text('Hỏi duyệt')),
                              ],
                              selected: {
                                st.approvalMode == 'manual' ? 'manual' : 'auto',
                              },
                              onSelectionChanged: st.isConnected && !st.isUpdatingApprovalMode
                                  ? (set) {
                                      if (set.isNotEmpty) {
                                        unawaited(st.setApprovalMode(set.first));
                                      }
                                    }
                                  : null,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 2b. Unified Machine Collaboration Policies (Standalone / Group / Mesh)
                  if ((st.fleetOverview?.machines ?? const []).isNotEmpty) ...[
                    _SectionCard(
                      title: 'Quyền phối hợp giữa các máy (Độc lập / Theo nhóm / Toàn bộ)',
                      subtitle:
                          'Khi chọn "Theo nhóm", chỉ cần các máy cùng nằm trong 1 Nhóm AI là tự động hỗ trợ biên dịch & chạy lệnh chéo cho nhau',
                      child: Column(
                        children: [
                          for (var i = 0;
                              i < st.fleetOverview!.machines.length;
                              i++) ...[
                            if (i > 0)
                              Divider(
                                height: 18,
                                color: T3Colors.border(context),
                              ),
                            Builder(
                              builder: (ctx) {
                                final fm = st.fleetOverview!.machines[i];
                                return Row(
                                  children: [
                                    Icon(
                                      iconForAgentOs(fm.os),
                                      size: 17,
                                      color: fm.connected
                                          ? T3Colors.greenOf(ctx)
                                          : T3Colors.inkMuted(ctx),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${fm.name}${fm.os.isNotEmpty ? ' (${fm.os})' : ''}',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                              color: T3Colors.ink(ctx),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            fm.clusterNames.isNotEmpty
                                                ? '${fm.connected ? "Online" : "Offline"} · Nhóm: ${fm.clusterNames.join(", ")}'
                                                : '${fm.connected ? "Online" : "Offline"} · ${fm.collabModeLabel}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color:
                                                  T3Colors.inkSecondary(ctx),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    SegmentedButton<String>(
                                      showSelectedIcon: false,
                                      segments: const [
                                        ButtonSegment(
                                          value: 'standalone',
                                          label: Text('Độc lập'),
                                        ),
                                        ButtonSegment(
                                          value: 'group',
                                          label: Text('Theo nhóm'),
                                        ),
                                        ButtonSegment(
                                          value: 'mesh',
                                          label: Text('Toàn bộ'),
                                        ),
                                      ],
                                      selected: {fm.collabMode},
                                      onSelectionChanged: (sel) {
                                        if (sel.isNotEmpty &&
                                            sel.first != fm.collabMode) {
                                          unawaited(
                                            st.updateMachineFleetPolicy(
                                              fm.machineId,
                                              collabMode: sel.first,
                                            ),
                                          );
                                        }
                                      },
                                    ),
                                  ],
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 3. Online Hub Relay Machines
                  if (relayMachines.isNotEmpty) ...[
                    _SectionCard(
                      title: 'Máy online qua Hub Relay (${relayMachines.length})',
                      subtitle: 'Chạm để kết nối ngay qua 1 Tunnel duy nhất — không cần cài cloudflared trên máy phụ',
                      child: Column(
                        children: [
                          for (var i = 0; i < relayMachines.length; i++) ...[
                            if (i > 0)
                              Divider(height: 1, color: T3Colors.border(context)),
                            Builder(
                              builder: (_) {
                                final m = relayMachines[i];
                                final label = st.displayNameForRelayMachine(m);
                                final isCurrent = AgentGatewayClient.relayMachineIdFromUrl(
                                      st.baseUrl,
                                    ) ==
                                    m.machineId;
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    iconForAgentOs(m.os),
                                    color: isCurrent
                                        ? T3Colors.greenOf(context)
                                        : T3Colors.inkSecondary(context),
                                  ),
                                  title: Text(
                                    label,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text(
                                    '${m.connected ? "Online" : "Offline"} · ${m.os} · ${m.hostname}${m.ownerUsername.isNotEmpty ? " · @${m.ownerUsername}" : ""}',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: m.connected
                                          ? T3Colors.inkSecondary(context)
                                          : T3Colors.inkMuted(context),
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Đổi tên máy',
                                        icon: const Icon(CupertinoIcons.pencil, size: 16),
                                        onPressed: () => showRenameHostSheet(
                                          context,
                                          currentName: label,
                                          originalName: m.fallbackName,
                                          osLabel: m.os,
                                          identifier: m.hostname,
                                          canReset: m.isCustomName,
                                          onSave: (newName) => st.renameRelayMachine(
                                            m,
                                            newName,
                                          ),
                                          onReset: () => st.renameRelayMachine(
                                            m,
                                            '',
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Xóa máy khỏi danh sách',
                                        icon: Icon(
                                          CupertinoIcons.trash,
                                          size: 16,
                                          color: T3Colors.redOf(context),
                                        ),
                                        onPressed: () async {
                                          final ok = await showDialog<bool>(
                                            context: context,
                                            builder: (dlgCtx) => AlertDialog(
                                              title: const Text('Xóa máy kết nối?'),
                                              content: Text(
                                                'Xóa "$label" (${m.machineId}) khỏi danh sách máy Relay? Máy sẽ bị ngắt kết nối và cần gắn lại nếu muốn dùng tiếp.',
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed: () =>
                                                      Navigator.of(dlgCtx).pop(false),
                                                  child: const Text('Hủy'),
                                                ),
                                                FilledButton(
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor:
                                                        T3Colors.redOf(dlgCtx),
                                                  ),
                                                  onPressed: () =>
                                                      Navigator.of(dlgCtx).pop(true),
                                                  child: const Text('Xóa máy'),
                                                ),
                                              ],
                                            ),
                                          );
                                          if (ok == true) {
                                            await st.removeEnrolledDevice(m.machineId);
                                          }
                                        },
                                      ),
                                      FilledButton.tonal(
                                        onPressed: isCurrent
                                            ? null
                                            : () => st.connectRelayMachine(m),
                                        child: Text(isCurrent ? 'Đang nối' : 'Kết nối'),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 4. Saved Hosts & Direct Connection Editor
                  _SectionCard(
                    title: 'Danh sách máy đã lưu & Kết nối Gateway',
                    subtitle: 'Quản lý máy Mac, PC Windows, Ubuntu Server hoặc tự nạp Gateway cục bộ',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final host in st.hosts)
                              InputChip(
                                selected: host.id == st.activeHostId,
                                avatar: Icon(
                                  iconForAgentOs(host.osLabel),
                                  size: 16,
                                ),
                                label: Text(host.name),
                                onPressed: () => st.switchHost(host.id),
                                onDeleted: st.hosts.length > 1
                                    ? () => st.deleteHost(host.id)
                                    : null,
                              ),
                            ActionChip(
                              avatar: const Icon(CupertinoIcons.link, size: 15),
                              label: const Text('Dán chuỗi ghép nối…'),
                              onPressed: () => _openPairingDialog(createNew: true),
                            ),
                            ActionChip(
                              avatar: _discoveringLocal
                                  ? const SizedBox(
                                      width: 12,
                                      height: 12,
                                      child: CircularProgressIndicator(strokeWidth: 1.8),
                                    )
                                  : const Icon(CupertinoIcons.sparkles, size: 15),
                              label: const Text('Tự phát hiện Gateway trên máy này'),
                              onPressed: _discoveringLocal
                                  ? null
                                  : () => _autoDiscoverLocal(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: _nameCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Tên hiển thị máy',
                                  hintText: 'Mac mini / PC Windows',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 4,
                              child: TextField(
                                controller: _urlCtrl,
                                autocorrect: false,
                                decoration: const InputDecoration(
                                  labelText: 'Gateway URL',
                                  hintText: 'https://agent.hoangquoc.click hoặc http://127.0.0.1:8765',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _tokenCtrl,
                          obscureText: _obscureToken,
                          autocorrect: false,
                          decoration: InputDecoration(
                            labelText: 'Gateway API Token (GATEWAY_API_TOKEN)',
                            border: const OutlineInputBorder(),
                            isDense: true,
                            suffixIcon: IconButton(
                              tooltip: _obscureToken ? 'Hiện token' : 'Ẩn token',
                              icon: Icon(
                                _obscureToken
                                    ? CupertinoIcons.eye
                                    : CupertinoIcons.eye_slash,
                                size: 18,
                              ),
                              onPressed: () =>
                                  setState(() => _obscureToken = !_obscureToken),
                            ),
                          ),
                        ),
                        if (_statusMessage != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            _statusMessage!,
                            style: TextStyle(
                              fontSize: 13,
                              color: st.isConnected
                                  ? T3Colors.greenOf(context)
                                  : T3Colors.amberOf(context),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: T3Colors.onAccent(context),
                              ),
                              onPressed: _saving ? null : () => _saveCurrentHost(),
                              icon: _saving
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(CupertinoIcons.checkmark_alt, size: 16),
                              label: const Text('Lưu & Kết nối'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _saving
                                  ? null
                                  : () => _saveCurrentHost(createNew: true),
                              icon: const Icon(CupertinoIcons.plus, size: 15),
                              label: const Text('Thêm thành máy mới'),
                            ),
                            if (st.activeHost != null)
                              TextButton.icon(
                                onPressed: () {
                                  final h = st.activeHost!;
                                  unawaited(
                                    showRenameHostSheet(
                                      context,
                                      currentName: h.name,
                                      originalName: st.activeHostInfo?.displayName ?? h.name,
                                      osLabel: h.osLabel,
                                      identifier: h.url,
                                      canReset: h.isCustomName,
                                      onSave: (newName) =>
                                          st.renameHost(h.id, newName),
                                      onReset: () => st.renameHost(h.id, ''),
                                    ),
                                  );
                                },
                                icon: const Icon(CupertinoIcons.pencil, size: 15),
                                label: const Text('Đổi tên máy'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 5. Engines status on active machine
                  if (st.engines.isNotEmpty)
                    _SectionCard(
                      title: 'Trạng thái AI Engines trên máy hiện tại',
                      subtitle: 'Antigravity IDE/CLI, Hermes Agent và DeepSeek Harness',
                      child: Column(
                        children: [
                          for (var i = 0; i < st.engines.length; i++) ...[
                            if (i > 0)
                              Divider(height: 1, color: T3Colors.border(context)),
                            Builder(
                              builder: (_) {
                                final eng = st.engines[i];
                                final ok = eng.available;
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    ok
                                        ? CupertinoIcons.checkmark_circle_fill
                                        : CupertinoIcons.exclamationmark_circle,
                                    color: ok
                                        ? T3Colors.greenOf(context)
                                        : T3Colors.inkMuted(context),
                                  ),
                                  title: Text(
                                    eng.id.displayName,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text(
                                    ok
                                        ? '${eng.models.length} model sẵn sàng${eng.protocol.isNotEmpty ? " · ${eng.protocol}" : ""}'
                                        : (eng.details.isNotEmpty
                                            ? eng.details
                                            : 'Chưa kích hoạt trên máy này'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: T3Colors.inkSecondary(context),
                                    ),
                                  ),
                                  trailing: TextButton(
                                    onPressed: st.isReconnectingEngine
                                        ? null
                                        : () => st.reconnectEngine(eng.id),
                                    child: const Text('Kết nối lại'),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: T3Colors.surface(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: T3Colors.border(context), width: 0.75),
        boxShadow: T3Colors.quietShadow(context),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: T3Colors.ink(context),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 12.5,
                color: T3Colors.inkSecondary(context),
              ),
            ),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}
