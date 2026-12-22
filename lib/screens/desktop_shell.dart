import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/desktop_notifications.dart';
import '../core/desktop_preferences.dart';
import '../models/agent_models.dart';
import '../services/agent_state.dart';
import '../widgets/account_auth_sheet.dart';
import '../widgets/antigravity_accounts_sheet.dart';
import '../widgets/desktop_pairing_dialog.dart';
import '../widgets/group_war_room_sheet.dart';
import '../widgets/machine_picker_sheet.dart';
import '../widgets/model_quota_sheet.dart';
import '../widgets/new_session_sheet.dart';
import '../widgets/t3_theme.dart';
import 'hosts_settings_view.dart';
import 'thread_screen.dart';

class _NewThreadIntent extends Intent {
  const _NewThreadIntent();
}

class _FocusSearchIntent extends Intent {
  const _FocusSearchIntent();
}

class _ToggleSidebarIntent extends Intent {
  const _ToggleSidebarIntent();
}

class _SyncAllIntent extends Intent {
  const _SyncAllIntent();
}

class _OpenSettingsIntent extends Intent {
  const _OpenSettingsIntent();
}

/// Native Desktop split-view shell designed for macOS and Windows.
/// Implements Apple HIG desktop patterns (`designing-for-macos.md`, `split-views.md`,
/// `sidebars.md`, `the-menu-bar.md`, `keyboards.md`).
class AgentDesktopShell extends StatefulWidget {
  const AgentDesktopShell({
    super.key,
    required this.state,
    required this.prefs,
  });

  final AgentState state;
  final DesktopPreferences prefs;

  @override
  State<AgentDesktopShell> createState() => _AgentDesktopShellState();
}

class _AgentDesktopShellState extends State<AgentDesktopShell>
    with WidgetsBindingObserver {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final Set<String> _collapsedProjects = <String>{};

  StreamSubscription<DesktopNotice>? _noticeSub;
  DesktopNotice? _activeNotice;
  Timer? _noticeTimer;

  bool _groupByProject = false;
  bool _showingSettings = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _noticeSub = DesktopNotificationService.instance.notices.listen(_onNotice);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.state.syncOnResume());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _noticeSub?.cancel();
    _noticeTimer?.cancel();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onNotice(DesktopNotice notice) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() => _activeNotice = notice);
    _noticeTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _activeNotice = null);
    });
  }

  Future<void> _openNewThread({AgentWorkspaceInfo? workspace}) async {
    if (!widget.state.isConnected) {
      setState(() => _showingSettings = true);
      return;
    }
    final accent = T3Colors.accent(context);
    await showNewSessionSheet(
      context,
      state: widget.state,
      accent: accent,
      initialWorkspace: workspace,
    );
    if (!mounted) return;
    setState(() => _showingSettings = false);
  }

  Future<void> _openPairing() async {
    final payload = await showDesktopPairingDialog(context);
    if (payload == null || !mounted) return;
    await widget.state.saveCredentials(
      url: payload.url,
      token: payload.token,
      createNewHost: true,
    );
  }

  void _focusSearch() {
    if (!widget.prefs.sidebarVisible) {
      unawaited(widget.prefs.setSidebarVisible(true));
    }
    setState(() => _showingSettings = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  List<(String, List<AgentSessionSummary>)> _bucketByTime(
    List<AgentSessionSummary> items,
  ) {
    final running = <AgentSessionSummary>[];
    final today = <AgentSessionSummary>[];
    final yesterday = <AgentSessionSummary>[];
    final earlier = <AgentSessionSummary>[];

    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));

    for (final s in items) {
      if (s.status == 'running') {
        running.add(s);
        continue;
      }
      final dt = DateTime.tryParse(s.updatedAt ?? '')?.toLocal();
      if (dt == null || dt.isBefore(yesterdayStart)) {
        earlier.add(s);
      } else if (!dt.isBefore(todayStart)) {
        today.add(s);
      } else {
        yesterday.add(s);
      }
    }

    return [
      if (running.isNotEmpty) ('ĐANG CHẠY', running),
      if (today.isNotEmpty) ('HÔM NAY', today),
      if (yesterday.isNotEmpty) ('HÔM QUA', yesterday),
      if (earlier.isNotEmpty) ('TRƯỚC ĐÓ', earlier),
    ];
  }

  Widget _wrapWithPlatformMenus({required Widget child}) {
    if (defaultTargetPlatform != TargetPlatform.macOS ||
        !PlatformProvidedMenuItem.hasMenu(PlatformProvidedMenuItemType.about)) {
      return child;
    }
    final st = widget.state;
    final prefs = widget.prefs;

    return PlatformMenuBar(
      menus: [
        PlatformMenu(
          label: 'Agent Command',
          menus: [
            const PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.about,
            ),
            PlatformMenuItemGroup(
              members: [
                PlatformMenuItem(
                  label: 'Cài đặt & Máy chủ…',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.comma,
                    meta: true,
                  ),
                  onSelected: () => setState(() => _showingSettings = true),
                ),
              ],
            ),
            const PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.hide,
            ),
            const PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.hideOtherApplications,
            ),
            const PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.showAllApplications,
            ),
            const PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.quit,
            ),
          ],
        ),
        PlatformMenu(
          label: 'File',
          menus: [
            PlatformMenuItem(
              label: 'Phiên làm việc mới…',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyN,
                meta: true,
              ),
              onSelected: _openNewThread,
            ),
            PlatformMenuItem(
              label: 'Ghép nối máy chủ mới…',
              onSelected: _openPairing,
            ),
            PlatformMenuItem(
              label: 'Đồng bộ tất cả Engine',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyR,
                meta: true,
              ),
              onSelected: () => st.syncAllEngines(),
            ),
          ],
        ),
        PlatformMenu(
          label: 'View',
          menus: [
            PlatformMenuItem(
              label: prefs.sidebarVisible ? 'Ẩn thanh bên' : 'Hiện thanh bên',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyB,
                meta: true,
              ),
              onSelected: () => prefs.toggleSidebar(),
            ),
            PlatformMenuItem(
              label: 'Tìm kiếm phiên…',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyK,
                meta: true,
              ),
              onSelected: _focusSearch,
            ),
            PlatformMenu(
              label: 'Giao diện',
              menus: [
                PlatformMenuItem(
                  label: 'Theo hệ thống',
                  onSelected: () => prefs.setThemeMode(ThemeMode.system),
                ),
                PlatformMenuItem(
                  label: 'Sáng (Warm Alabaster)',
                  onSelected: () => prefs.setThemeMode(ThemeMode.light),
                ),
                PlatformMenuItem(
                  label: 'Tối (Deep Charcoal)',
                  onSelected: () => prefs.setThemeMode(ThemeMode.dark),
                ),
              ],
            ),
          ],
        ),
        PlatformMenu(
          label: 'Agent',
          menus: [
            PlatformMenuItem(
              label: 'Tài khoản & Đồng bộ User…',
              onSelected: () => showAccountAuthSheet(context, state: st),
            ),
            PlatformMenuItem(
              label: 'Chọn máy (Hub Relay)…',
              onSelected: () => showMachinePickerSheet(
                context,
                state: st,
                accent: T3Colors.accent(context),
              ),
            ),
            PlatformMenuItem(
              label: 'Tài khoản Antigravity…',
              onSelected: st.isConnected
                  ? () => showAntigravityAccountsSheet(
                        context,
                        state: st,
                        accent: T3Colors.accent(context),
                      )
                  : null,
            ),
            PlatformMenuItem(
              label: 'Model & Hạn mức Quota…',
              onSelected: st.isConnected
                  ? () => showModelAndQuotaSheet(
                        context,
                        state: st,
                        accent: T3Colors.accent(context),
                      )
                  : null,
            ),
            PlatformMenuItem(
              label: 'Dừng tác vụ đang chạy',
              onSelected: st.isRunning ? () => st.stopActiveRun() : null,
            ),
          ],
        ),
      ],
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final prefs = widget.prefs;
    final isMac = Platform.isMacOS;

    final shortcuts = <ShortcutActivator, Intent>{
      SingleActivator(
        LogicalKeyboardKey.keyN,
        meta: isMac,
        control: !isMac,
      ): const _NewThreadIntent(),
      SingleActivator(
        LogicalKeyboardKey.keyK,
        meta: isMac,
        control: !isMac,
      ): const _FocusSearchIntent(),
      SingleActivator(
        LogicalKeyboardKey.keyB,
        meta: isMac,
        control: !isMac,
      ): const _ToggleSidebarIntent(),
      SingleActivator(
        LogicalKeyboardKey.keyR,
        meta: isMac,
        control: !isMac,
      ): const _SyncAllIntent(),
      SingleActivator(
        LogicalKeyboardKey.comma,
        meta: isMac,
        control: !isMac,
      ): const _OpenSettingsIntent(),
    };

    return ListenableBuilder(
      listenable: Listenable.merge([st, prefs]),
      builder: (context, _) {
        final accent = T3Colors.accent(context);
        final flatItems = st.flatFilteredSessions(query: _query);
        final timeBuckets = _bucketByTime(flatItems);
        final projectGroups = _groupByProject
            ? st.groupedSessions(query: _query)
            : const <AgentProjectGroup>[];
        final activeEngine = st.threadEngineFilter;
        final pendingApprovalsCount = st.pendingApprovals.length;

        final shell = Shortcuts(
          shortcuts: shortcuts,
          child: Actions(
            actions: <Type, Action<Intent>>{
              _NewThreadIntent: CallbackAction<_NewThreadIntent>(
                onInvoke: (_) => _openNewThread(),
              ),
              _FocusSearchIntent: CallbackAction<_FocusSearchIntent>(
                onInvoke: (_) {
                  _focusSearch();
                  return null;
                },
              ),
              _ToggleSidebarIntent: CallbackAction<_ToggleSidebarIntent>(
                onInvoke: (_) => prefs.toggleSidebar(),
              ),
              _SyncAllIntent: CallbackAction<_SyncAllIntent>(
                onInvoke: (_) => st.syncAllEngines(),
              ),
              _OpenSettingsIntent: CallbackAction<_OpenSettingsIntent>(
                onInvoke: (_) {
                  setState(() => _showingSettings = !_showingSettings);
                  return null;
                },
              ),
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                backgroundColor: T3Colors.canvas(context),
                body: Stack(
                  children: [
                    Row(
                      children: [
                        if (prefs.sidebarVisible) ...[
                          SizedBox(
                            width: prefs.sidebarWidth,
                            child: _buildSidebar(
                              context,
                              st: st,
                              prefs: prefs,
                              accent: accent,
                              flatItems: flatItems,
                              timeBuckets: timeBuckets,
                              projectGroups: projectGroups,
                              activeEngine: activeEngine,
                              pendingApprovalsCount: pendingApprovalsCount,
                            ),
                          ),
                          // Draggable thin 1px split-view divider (`split-views.md`)
                          MouseRegion(
                            cursor: SystemMouseCursors.resizeColumn,
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onHorizontalDragUpdate: (details) {
                                prefs.updateSidebarWidthLive(
                                  prefs.sidebarWidth + details.delta.dx,
                                );
                              },
                              onHorizontalDragEnd: (_) =>
                                  prefs.persistSidebarWidth(),
                              child: Container(
                                width: 6,
                                alignment: Alignment.center,
                                child: VerticalDivider(
                                  width: 1,
                                  thickness: 0.75,
                                  color: T3Colors.border(context),
                                ),
                              ),
                            ),
                          ),
                        ],
                        Expanded(
                          child: _showingSettings
                              ? HostsSettingsView(
                                  state: st,
                                  prefs: prefs,
                                  onBackToThreads: () =>
                                      setState(() => _showingSettings = false),
                                )
                              : ThreadScreen(
                                  state: st,
                                  embeddedInTab: true,
                                  sendOnEnter: prefs.sendOnEnter,
                                  leadingWidget: !prefs.sidebarVisible
                                      ? IconButton(
                                          tooltip:
                                              'Hiện thanh bên (${isMac ? "⌘B" : "Ctrl+B"})',
                                          icon: const Icon(
                                            CupertinoIcons.sidebar_left,
                                            size: 19,
                                          ),
                                          onPressed: () => prefs.toggleSidebar(),
                                        )
                                      : null,
                                  onOpenSettings: () =>
                                      setState(() => _showingSettings = true),
                                ),
                        ),
                      ],
                    ),
                    if (_activeNotice != null)
                      Positioned(
                        top: 14,
                        right: 18,
                        child: _InAppNoticeToast(
                          notice: _activeNotice!,
                          onOpen: () {
                            final sid = _activeNotice?.sessionId;
                            setState(() {
                              _activeNotice = null;
                              _showingSettings = false;
                            });
                            if (sid != null && sid.isNotEmpty) {
                              unawaited(st.openSessionById(sid));
                            }
                          },
                          onDismiss: () => setState(() => _activeNotice = null),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );

        return _wrapWithPlatformMenus(child: shell);
      },
    );
  }

  Widget _buildSidebar(
    BuildContext context, {
    required AgentState st,
    required DesktopPreferences prefs,
    required Color accent,
    required List<AgentSessionSummary> flatItems,
    required List<(String, List<AgentSessionSummary>)> timeBuckets,
    required List<AgentProjectGroup> projectGroups,
    required AgentEngineId? activeEngine,
    required int pendingApprovalsCount,
  }) {
    final isMac = Platform.isMacOS;
    final mod = isMac ? '⌘' : 'Ctrl+';

    return Container(
      color: T3Colors.sidebar(context),
      child: Column(
        children: [
          // Top toolbar (critical actions live at top of sidebar per `sidebars.md`)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: MachineSwitcherPill(
                    state: st,
                    accent: accent,
                    onTap: () => showMachinePickerSheet(
                      context,
                      state: st,
                      accent: accent,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Tạo phiên mới (${mod}N)',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                  onPressed: _openNewThread,
                  icon: Icon(
                    CupertinoIcons.square_pencil,
                    size: 18,
                    color: T3Colors.ink(context),
                  ),
                ),
                IconButton(
                  tooltip: 'Đồng bộ (${mod}R)',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                  onPressed: st.isRefreshing ? null : () => st.syncAllEngines(),
                  icon: st.isRefreshing
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: T3Colors.inkMuted(context),
                          ),
                        )
                      : Icon(
                          CupertinoIcons.refresh,
                          size: 16,
                          color: T3Colors.inkSecondary(context),
                        ),
                ),
                IconButton(
                  tooltip: 'Ẩn thanh bên (${mod}B)',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                  onPressed: () => prefs.toggleSidebar(),
                  icon: Icon(
                    CupertinoIcons.sidebar_left,
                    size: 17,
                    color: T3Colors.inkSecondary(context),
                  ),
                ),
              ],
            ),
          ),

          // Account & Cross-Device Sync pill
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => showGroupWarRoomSheet(context, state: st),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: T3Colors.accent(context).withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: T3Colors.accent(context).withValues(alpha: 0.30),
                    width: 0.75,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      CupertinoIcons.person_3_fill,
                      size: 16,
                      color: T3Colors.accent(context),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Phòng Nhóm AI đa máy',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: T3Colors.ink(context),
                        ),
                      ),
                    ),
                    Icon(
                      CupertinoIcons.chevron_right,
                      size: 13,
                      color: T3Colors.inkMuted(context),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Account & Cross-Device Sync pill
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => showAccountAuthSheet(context, state: st),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: T3Colors.surface(context),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: T3Colors.border(context), width: 0.75),
                ),
                child: Row(
                  children: [
                    Icon(
                      st.isUserLoggedIn
                          ? CupertinoIcons.person_crop_circle_fill
                          : CupertinoIcons.person_crop_circle,
                      size: 17,
                      color: st.isUserLoggedIn
                          ? T3Colors.greenOf(context)
                          : T3Colors.inkSecondary(context),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        st.isUserLoggedIn
                            ? '${st.currentUser!.displayName} (@${st.currentUser!.username})'
                            : 'Đăng nhập / Tạo User đồng bộ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: T3Colors.ink(context),
                        ),
                      ),
                    ),
                    if (st.isAccountAdmin)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(
                          CupertinoIcons.shield_lefthalf_fill,
                          size: 13,
                          color: T3Colors.amberOf(context),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

          // Primary navigation shortcuts (Threads vs Settings/Hosts + Approvals pill)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: _SidebarModeChip(
                    icon: CupertinoIcons.chat_bubble_2,
                    label: 'Phiên (${flatItems.length})',
                    selected: !_showingSettings,
                    badgeCount: pendingApprovalsCount,
                    onTap: () => setState(() => _showingSettings = false),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _SidebarModeChip(
                    icon: CupertinoIcons.desktopcomputer,
                    label: 'Máy chủ',
                    selected: _showingSettings,
                    onTap: () => setState(() => _showingSettings = true),
                  ),
                ),
              ],
            ),
          ),

          // Search box
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              controller: _searchCtrl,
              focusNode: _searchFocus,
              onChanged: (v) => setState(() => _query = v),
              style: TextStyle(fontSize: 13.5, color: T3Colors.ink(context)),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: T3Colors.elevated(context),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                hintText: 'Tìm phiên, dự án… (${mod}K)',
                hintStyle: TextStyle(
                  fontSize: 13,
                  color: T3Colors.inkMuted(context),
                ),
                prefixIcon: Icon(
                  CupertinoIcons.search,
                  size: 15,
                  color: T3Colors.inkMuted(context),
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 34),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: Icon(
                          CupertinoIcons.clear_circled_solid,
                          size: 15,
                          color: T3Colors.inkMuted(context),
                        ),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          // Compact Engine filter & Grouping toggle
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: [
                Flexible(
                  child: PopupMenuButton<AgentEngineId?>(
                    tooltip: 'Lọc theo Engine',
                    initialValue: activeEngine,
                    onSelected: (val) => st.setThreadEngineFilter(val),
                    itemBuilder: (_) => [
                      PopupMenuItem<AgentEngineId?>(
                        value: null,
                        child: Text('Tất cả (${st.sessions.length})'),
                      ),
                      for (final engId in AgentEngineId.values)
                        PopupMenuItem<AgentEngineId?>(
                          value: engId,
                          child: Text(
                            '${engId.shortLabel} (${st.sessionsFor(engId).length})',
                          ),
                        ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: T3Colors.elevated(context),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              activeEngine == null
                                  ? 'Tất cả'
                                  : activeEngine.shortLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: T3Colors.ink(context),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            CupertinoIcons.chevron_down,
                            size: 11,
                            color: T3Colors.inkMuted(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () =>
                        setState(() => _groupByProject = !_groupByProject),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _groupByProject
                            ? accent
                            : T3Colors.elevated(context),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _groupByProject ? 'Dự án' : 'Gần đây',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: _groupByProject
                              ? T3Colors.onAccent(context)
                              : T3Colors.inkSecondary(context),
                        ),
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Đổi giao diện Sáng / Tối',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    final next = T3Colors.isDark(context)
                        ? ThemeMode.light
                        : ThemeMode.dark;
                    unawaited(prefs.setThemeMode(next));
                  },
                  icon: Icon(
                    T3Colors.isDark(context)
                        ? CupertinoIcons.sun_max
                        : CupertinoIcons.moon,
                    size: 15,
                    color: T3Colors.inkSecondary(context),
                  ),
                ),
              ],
            ),
          ),

          if (!st.isConnected)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _showingSettings = true),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: T3Colors.amberOf(context).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: T3Colors.amberOf(context).withValues(alpha: 0.35),
                      width: 0.75,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.wifi_exclamationmark,
                        size: 15,
                        color: T3Colors.amberOf(context),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Chưa kết nối Gateway · Bấm để cài đặt',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: T3Colors.ink(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          Divider(height: 1, color: T3Colors.border(context)),

          // Session List
          Expanded(
            child: flatItems.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.chat_bubble_text,
                            size: 28,
                            color: T3Colors.inkMuted(context),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _query.isNotEmpty
                                ? 'Không tìm thấy phiên phù hợp'
                                : 'Chưa có phiên nào',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.tonalIcon(
                            onPressed: _openNewThread,
                            icon: const Icon(CupertinoIcons.plus, size: 15),
                            label: const Text('Tạo phiên mới'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
                    children: [
                      if (!_groupByProject)
                        for (final bucket in timeBuckets) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                            child: Text(
                              bucket.$1,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.6,
                                color: T3Colors.inkMuted(context),
                              ),
                            ),
                          ),
                          for (final s in bucket.$2)
                            _DesktopSessionTile(
                              session: s,
                              isActive: !_showingSettings &&
                                  st.activeSession?.sessionId == s.sessionId,
                              showProject: true,
                              onTap: () {
                                setState(() => _showingSettings = false);
                                unawaited(st.openSession(s));
                              },
                              onDelete: () => st.deleteSession(s),
                            ),
                        ]
                      else
                        for (final group in projectGroups) ...[
                          Builder(
                            builder: (_) {
                              final collapsed =
                                  _collapsedProjects.contains(group.projectKey);
                              final matchingWs = st.workspaces
                                  .where((w) => w.path == group.cwd)
                                  .firstOrNull;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          onTap: () {
                                            setState(() {
                                              if (collapsed) {
                                                _collapsedProjects
                                                    .remove(group.projectKey);
                                              } else {
                                                _collapsedProjects
                                                    .add(group.projectKey);
                                              }
                                            });
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 6,
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  collapsed
                                                      ? CupertinoIcons
                                                          .chevron_right
                                                      : CupertinoIcons
                                                          .chevron_down,
                                                  size: 11,
                                                  color:
                                                      T3Colors.inkMuted(context),
                                                ),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    group.projectName
                                                        .toUpperCase(),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      letterSpacing: 0.5,
                                                      color: T3Colors.inkMuted(
                                                        context,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 5),
                                                Text(
                                                  '${group.sessions.length}',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: T3Colors.inkMuted(
                                                      context,
                                                    ),
                                                    fontFeatures:
                                                        T3Colors.tabularDigits,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip:
                                            'Tạo phiên trong ${group.projectName}',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: st.isConnected
                                            ? () => _openNewThread(
                                                  workspace: matchingWs ??
                                                      (group.cwd.isNotEmpty
                                                          ? AgentWorkspaceInfo(
                                                              name: group
                                                                  .projectName,
                                                              path: group.cwd,
                                                              hasGit: false,
                                                              kind: 'project',
                                                            )
                                                          : null),
                                                )
                                            : null,
                                        icon: Icon(
                                          CupertinoIcons.plus,
                                          size: 14,
                                          color: T3Colors.inkSecondary(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!collapsed)
                                    for (final s in group.sessions)
                                      _DesktopSessionTile(
                                        session: s,
                                        isActive: !_showingSettings &&
                                            st.activeSession?.sessionId ==
                                                s.sessionId,
                                        showProject: false,
                                        onTap: () {
                                          setState(
                                            () => _showingSettings = false,
                                          );
                                          unawaited(st.openSession(s));
                                        },
                                        onDelete: () => st.deleteSession(s),
                                      ),
                                ],
                              );
                            },
                          ),
                        ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _SidebarModeChip extends StatelessWidget {
  const _SidebarModeChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? T3Colors.activeWash(context) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? T3Colors.border(context) : Colors.transparent,
            width: 0.75,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected
                  ? T3Colors.ink(context)
                  : T3Colors.inkSecondary(context),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? T3Colors.ink(context)
                      : T3Colors.inkSecondary(context),
                ),
              ),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: T3Colors.red,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$badgeCount',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DesktopSessionTile extends StatefulWidget {
  const _DesktopSessionTile({
    required this.session,
    required this.isActive,
    required this.showProject,
    required this.onTap,
    required this.onDelete,
  });

  final AgentSessionSummary session;
  final bool isActive;
  final bool showProject;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  State<_DesktopSessionTile> createState() => _DesktopSessionTileState();
}

class _DesktopSessionTileState extends State<_DesktopSessionTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final running = s.status == 'running';
    final rel = T3Colors.relativeTime(s.updatedAt);
    final subtitle = widget.showProject
        ? '${s.projectLabel} · ${s.engine.shortLabel}'
        : s.engine.displayName;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: widget.isActive
                ? T3Colors.activeWash(context)
                : (_hovered
                    ? T3Colors.elevated(context).withValues(alpha: 0.7)
                    : Colors.transparent),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (running) ...[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: T3Colors.amberOf(context),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            s.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: widget.isActive
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: T3Colors.ink(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: T3Colors.inkSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (_hovered)
                IconButton(
                  tooltip: 'Xóa phiên',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: widget.onDelete,
                  icon: Icon(
                    CupertinoIcons.trash,
                    size: 14,
                    color: T3Colors.inkMuted(context),
                  ),
                )
              else if (rel.isNotEmpty)
                Text(
                  rel,
                  style: TextStyle(
                    fontSize: 11,
                    color: T3Colors.inkMuted(context),
                    fontFeatures: T3Colors.tabularDigits,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InAppNoticeToast extends StatelessWidget {
  const _InAppNoticeToast({
    required this.notice,
    required this.onOpen,
    required this.onDismiss,
  });

  final DesktopNotice notice;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: T3Colors.liquidGlass(
          context,
          borderRadius: BorderRadius.circular(16),
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(
            children: [
              Icon(
                notice.isUrgent
                    ? CupertinoIcons.exclamationmark_shield_fill
                    : CupertinoIcons.checkmark_circle_fill,
                size: 18,
                color: notice.isUrgent
                    ? T3Colors.amberOf(context)
                    : T3Colors.greenOf(context),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: onOpen,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        notice.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: T3Colors.ink(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        notice.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: T3Colors.inkSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  CupertinoIcons.xmark,
                  size: 14,
                  color: T3Colors.inkMuted(context),
                ),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
