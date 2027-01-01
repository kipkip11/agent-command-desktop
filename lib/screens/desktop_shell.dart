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
import '../services/desktop_update_service.dart';
import '../services/freefall_controller.dart';
import '../widgets/account_auth_sheet.dart';
import '../widgets/antigravity_accounts_sheet.dart';
import '../widgets/desktop_command_palette.dart';
import '../widgets/desktop_group_inspector_pane.dart';
import '../widgets/desktop_inspector_pane.dart';
import '../widgets/desktop_pairing_dialog.dart';
import '../widgets/desktop_update_banner.dart';
import '../widgets/fleet_clusters_sheet.dart';
import '../widgets/freefall_control_sheet.dart';
import '../widgets/machine_picker_sheet.dart';
import '../widgets/model_quota_sheet.dart';
import '../widgets/new_session_sheet.dart';
import '../widgets/t3_theme.dart';
import '../widgets/voice_conversation_sheet.dart';
import 'group_workspace_view.dart';
import 'hosts_settings_view.dart';
import 'studio_aios_view.dart';
import 'studio_flow_view.dart';
import 'studio_hub_view.dart';
import 'studio_second_brain_view.dart';
import 'thread_screen.dart';

enum _DesktopNavSection {
  threads,
  agents,
  groups,
  studio,
  brain,
  flow,
  aios,
  links,
  schedules,
  settings,
}

enum _ConversationFilter { all, threads, groups }

class _NewThreadIntent extends Intent {
  const _NewThreadIntent();
}

class _OpenCommandPaletteIntent extends Intent {
  const _OpenCommandPaletteIntent();
}

class _ToggleSidebarIntent extends Intent {
  const _ToggleSidebarIntent();
}

class _ToggleInspectorIntent extends Intent {
  const _ToggleInspectorIntent();
}

class _ToggleFocusModeIntent extends Intent {
  const _ToggleFocusModeIntent();
}

class _SyncAllIntent extends Intent {
  const _SyncAllIntent();
}

class _OpenSettingsIntent extends Intent {
  const _OpenSettingsIntent();
}

/// Sequoia Glass × Command Studio 3-Pane Desktop Shell for macOS and Windows.
/// Unifies single-machine Threads and multi-machine AI Groups into the same
/// native 3-pane workspace (Navigation Rail · Sidebar · Main Canvas · Inspector).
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
  final Set<AgentEngineId> _collapsedEngines = <AgentEngineId>{};
  final Set<AgentEngineId> _expandedEngineHistory = <AgentEngineId>{};
  late final DesktopUpdateService _updateService;
  late final FreefallController _freefallController;

  StreamSubscription<DesktopNotice>? _noticeSub;
  DesktopNotice? _activeNotice;
  Timer? _noticeTimer;

  _DesktopNavSection _section = _DesktopNavSection.threads;
  _ConversationFilter _convFilter = _ConversationFilter.all;
  bool _groupByProject = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _noticeSub = DesktopNotificationService.instance.notices.listen(_onNotice);
    _updateService = DesktopUpdateService(widget.state)..start();
    _freefallController = FreefallController(state: widget.state);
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
    _updateService.dispose();
    _freefallController.dispose();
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
      setState(() => _section = _DesktopNavSection.settings);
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
    setState(() => _section = _DesktopNavSection.threads);
  }

  Future<void> _openGroupWorkspace({String? roomId}) async {
    setState(() {
      _section = _DesktopNavSection.groups;
      _query = '';
      _searchCtrl.clear();
    });
    if (!widget.prefs.sidebarVisible) {
      unawaited(widget.prefs.setSidebarVisible(true));
    }
    unawaited(widget.state.refreshFleetOverview(silent: true));
    await widget.state.refreshGroupRooms(silent: true);
    if (!mounted) return;
    if (roomId != null && roomId.isNotEmpty) {
      unawaited(widget.state.openGroupRoom(roomId));
    } else if (widget.state.activeGroupDetail == null &&
        widget.state.groupRooms.isNotEmpty) {
      unawaited(widget.state.openGroupRoom(widget.state.groupRooms.first.roomId));
    }
  }

  Future<void> _openCreateGroup({AgentGroupRoom? existing}) async {
    if (!widget.state.isConnected) {
      setState(() => _section = _DesktopNavSection.settings);
      return;
    }
    final createdOrUpdated = await showCreateOrEditGroupDialog(
      context,
      state: widget.state,
      existingRoom: existing,
    );
    if (!mounted || createdOrUpdated == null) return;
    setState(() => _section = _DesktopNavSection.groups);
    if (!widget.prefs.sidebarVisible) {
      unawaited(widget.prefs.setSidebarVisible(true));
    }
    unawaited(widget.state.openGroupRoom(createdOrUpdated.roomId));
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

  void _openCommandPalette() {
    unawaited(
      showDesktopCommandPalette(
        context,
        state: widget.state,
        prefs: widget.prefs,
        onNewThread: () => unawaited(_openNewThread()),
        onOpenGroupWorkspace: () => unawaited(_openGroupWorkspace()),
        onOpenAgentsAndGroups: () =>
            setState(() => _section = _DesktopNavSection.agents),
        onOpenStudioVault: () =>
            setState(() => _section = _DesktopNavSection.studio),
        onOpenLinks: () => setState(() => _section = _DesktopNavSection.links),
        onOpenSchedules: () =>
            setState(() => _section = _DesktopNavSection.schedules),
        onOpenSettings: () =>
            setState(() => _section = _DesktopNavSection.settings),
        onSelectSessionView: () =>
            setState(() => _section = _DesktopNavSection.threads),
      ),
    );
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
          label: 'HQ AI Studio',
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
                  onSelected: () =>
                      setState(() => _section = _DesktopNavSection.settings),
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
              label: 'Tạo Nhóm AI đa máy mới…',
              onSelected: () => unawaited(_openCreateGroup()),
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
              label: prefs.inspectorVisible
                  ? 'Ẩn Bảng ngữ cảnh'
                  : 'Hiện Bảng ngữ cảnh',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyI,
                meta: true,
              ),
              onSelected: () => prefs.toggleInspector(),
            ),
            PlatformMenuItem(
              label: prefs.focusMode
                  ? 'Thoát chế độ Tập trung'
                  : 'Chế độ Tập trung (toàn vùng làm việc)',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyF,
                meta: true,
                shift: true,
              ),
              onSelected: () => prefs.toggleFocusMode(),
            ),
            PlatformMenuItem(
              label: 'Bảng lệnh nhanh (Command Palette)…',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyK,
                meta: true,
              ),
              onSelected: _openCommandPalette,
            ),
            PlatformMenu(
              label: 'Giao diện',
              menus: [
                PlatformMenuItem(
                  label: 'Theo hệ thống',
                  onSelected: () => prefs.setThemeMode(ThemeMode.system),
                ),
                PlatformMenuItem(
                  label: 'Sáng (Sequoia Light)',
                  onSelected: () => prefs.setThemeMode(ThemeMode.light),
                ),
                PlatformMenuItem(
                  label: 'Tối (Studio Dark)',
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
              label: 'Agent & Group (Điều phối Đa Agent)',
              onSelected: () =>
                  setState(() => _section = _DesktopNavSection.agents),
            ),
            PlatformMenuItem(
              label: 'Nhóm AI đa máy',
              onSelected: () => unawaited(_openGroupWorkspace()),
            ),
            PlatformMenuItem(
              label: 'Kho Studio (Skills · Plugins · Repo)',
              onSelected: () =>
                  setState(() => _section = _DesktopNavSection.studio),
            ),
            PlatformMenuItem(
              label: 'Link (Kết nối Hợp nhất)',
              onSelected: () =>
                  setState(() => _section = _DesktopNavSection.links),
            ),
            PlatformMenuItem(
              label: 'Lịch trình (Routines tự động)',
              onSelected: () =>
                  setState(() => _section = _DesktopNavSection.schedules),
            ),
            PlatformMenuItem(
              label: 'Freefall · Điều khiển màn hình…',
              onSelected: () => showFreefallControlSheet(
                context,
                state: st,
                controller: _freefallController,
              ),
            ),
            PlatformMenuItem(
              label: 'Hội thoại giọng nói với AI…',
              onSelected: () => showVoiceConversationSheet(context, state: st),
            ),
            PlatformMenuItem(
              label: 'Quyền phối hợp & Nhật ký (Fleet)…',
              onSelected: () => showFleetClustersSheet(context, state: st),
            ),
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
                onOpenGroupWorkspace: () => unawaited(_openGroupWorkspace()),
                onOpenSettings: () =>
                    setState(() => _section = _DesktopNavSection.settings),
              ),
            ),
            PlatformMenuItem(
              label: 'Kiểm tra cập nhật phần mềm…',
              onSelected: () =>
                  unawaited(_updateService.checkForUpdates(force: true)),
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
      ): const _OpenCommandPaletteIntent(),
      SingleActivator(
        LogicalKeyboardKey.keyB,
        meta: isMac,
        control: !isMac,
      ): const _ToggleSidebarIntent(),
      SingleActivator(
        LogicalKeyboardKey.keyI,
        meta: isMac,
        control: !isMac,
      ): const _ToggleInspectorIntent(),
      SingleActivator(
        LogicalKeyboardKey.keyF,
        meta: isMac,
        control: !isMac,
        shift: true,
      ): const _ToggleFocusModeIntent(),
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
      listenable: Listenable.merge([st, prefs, _updateService]),
      builder: (context, _) {
        final accent = T3Colors.accent(context);
        final flatItems = st.flatFilteredSessions(query: _query);
        final timeBuckets = _bucketByTime(flatItems);
        final projectGroups = _groupByProject
            ? st.groupedSessions(query: _query)
            : const <AgentProjectGroup>[];
        final activeEngine = st.threadEngineFilter;
        final pendingApprovalsCount = st.pendingApprovals.length;
        final runningGroupsCount =
            st.groupRooms.where((r) => r.isRunning).length;

        final shell = Shortcuts(
          shortcuts: shortcuts,
          child: Actions(
            actions: <Type, Action<Intent>>{
              _NewThreadIntent: CallbackAction<_NewThreadIntent>(
                onInvoke: (_) => _section == _DesktopNavSection.groups
                    ? _openCreateGroup()
                    : _openNewThread(),
              ),
              _OpenCommandPaletteIntent:
                  CallbackAction<_OpenCommandPaletteIntent>(
                onInvoke: (_) {
                  _openCommandPalette();
                  return null;
                },
              ),
              _ToggleSidebarIntent: CallbackAction<_ToggleSidebarIntent>(
                onInvoke: (_) => prefs.toggleSidebar(),
              ),
              _ToggleInspectorIntent: CallbackAction<_ToggleInspectorIntent>(
                onInvoke: (_) => prefs.toggleInspector(),
              ),
              _ToggleFocusModeIntent: CallbackAction<_ToggleFocusModeIntent>(
                onInvoke: (_) => prefs.toggleFocusMode(),
              ),
              _SyncAllIntent: CallbackAction<_SyncAllIntent>(
                onInvoke: (_) => st.syncAllEngines(),
              ),
              _OpenSettingsIntent: CallbackAction<_OpenSettingsIntent>(
                onInvoke: (_) {
                  setState(() {
                    _section = _section == _DesktopNavSection.settings
                        ? _DesktopNavSection.threads
                        : _DesktopNavSection.settings;
                  });
                  return null;
                },
              ),
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                backgroundColor: T3Colors.canvas(context),
                body: LayoutBuilder(
                  builder: (context, constraints) {
                    final isStudioFullSection =
                        _section == _DesktopNavSection.studio ||
                            _section == _DesktopNavSection.brain ||
                            _section == _DesktopNavSection.flow ||
                            _section == _DesktopNavSection.aios ||
                            _section == _DesktopNavSection.agents ||
                            _section == _DesktopNavSection.links ||
                            _section == _DesktopNavSection.schedules;
                    final canShowInspector =
                        _section != _DesktopNavSection.settings &&
                            !isStudioFullSection &&
                            prefs.inspectorVisible;
                    final dockInspectorSideBySide =
                        canShowInspector && constraints.maxWidth >= 1520;
                    final overlayInspector =
                        canShowInspector && !dockInspectorSideBySide;

                    Widget buildInspectorWidget() =>
                        _section == _DesktopNavSection.groups
                            ? DesktopGroupInspectorPane(
                                state: st,
                                onClose: () => unawaited(
                                  prefs.setInspectorVisible(false),
                                ),
                                onEditGroup: () {
                                  final active = st.activeGroupDetail?.room;
                                  if (active != null) {
                                    unawaited(
                                      _openCreateGroup(existing: active),
                                    );
                                  }
                                },
                                onOpenSettings: () => setState(
                                  () => _section = _DesktopNavSection.settings,
                                ),
                              )
                            : DesktopInspectorPane(
                                state: st,
                                onClose: () => unawaited(
                                  prefs.setInspectorVisible(false),
                                ),
                                onOpenSettings: () => setState(
                                  () => _section = _DesktopNavSection.settings,
                                ),
                                onOpenGroupWorkspace: () =>
                                    unawaited(_openGroupWorkspace()),
                              );

                    final isConversationSection =
                        _section == _DesktopNavSection.threads ||
                            _section == _DesktopNavSection.groups;
                    final showPrimaryRail = !prefs.focusMode;
                    final railExpanded = constraints.maxWidth >= 1220;
                    final showSessionPane =
                        prefs.sidebarVisible && isConversationSection;

                    return Stack(
                      children: [
                        Row(
                          children: [
                            // 1. Primary Studio Navigation Rail (Expanded >= 1220px, Compact < 1220px)
                            if (showPrimaryRail) ...[
                              SizedBox(
                                width: railExpanded
                                    ? T3Colors.railWidthExpanded
                                    : T3Colors.railWidthCompact,
                                child: _buildPrimaryNavRail(
                                  context,
                                  st: st,
                                  prefs: prefs,
                                  accent: accent,
                                  expanded: railExpanded,
                                  pendingApprovalsCount: pendingApprovalsCount,
                                  runningGroupsCount: runningGroupsCount,
                                ),
                              ),
                              VerticalDivider(
                                width: 1,
                                thickness: 0.75,
                                color: T3Colors.border(context),
                              ),
                            ],

                            // 2. Middle Conversation List Pane (Threads & Groups)
                            if (showSessionPane) ...[
                              SizedBox(
                                width: prefs.sidebarWidth,
                                child: _buildUnifiedSidebar(
                                  context,
                                  st: st,
                                  prefs: prefs,
                                  accent: accent,
                                  flatItems: flatItems,
                                  timeBuckets: timeBuckets,
                                  projectGroups: projectGroups,
                                  activeEngine: activeEngine,
                                  pendingApprovalsCount: pendingApprovalsCount,
                                  runningGroupsCount: runningGroupsCount,
                                ),
                              ),
                              // Draggable thin 1pt split-view divider (`split-views.md`)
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
                                    width: 5,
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

                            // 2. Main Content Canvas
                            Expanded(
                              child: switch (_section) {
                                _DesktopNavSection.aios => StudioAiosView(
                                    key: const ValueKey('studio_aios'),
                                    state: st,
                                  ),
                                _DesktopNavSection.brain =>
                                  StudioSecondBrainView(
                                    key: const ValueKey('studio_second_brain'),
                                    state: st,
                                  ),
                                _DesktopNavSection.studio => StudioHubView(
                                    key: const ValueKey('studio_vault'),
                                    state: st,
                                    mode: StudioSectionMode.vault,
                                    onOpenThread: () => setState(
                                      () => _section =
                                          _DesktopNavSection.threads,
                                    ),
                                  ),
                                _DesktopNavSection.flow ||
                                _DesktopNavSection.schedules =>
                                  Column(
                                    children: [
                                      Container(
                                        height: 44,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 20,
                                        ),
                                        decoration: BoxDecoration(
                                          color: T3Colors.canvas(context),
                                          border: Border(
                                            bottom: BorderSide(
                                              color: T3Colors.border(context),
                                              width: 0.75,
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Text(
                                              'Tự động hóa',
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                                color: T3Colors.ink(context),
                                              ),
                                            ),
                                            const SizedBox(width: 16),
                                            Container(
                                              width: 240,
                                              padding: const EdgeInsets.all(2),
                                              decoration: BoxDecoration(
                                                color:
                                                    T3Colors.elevated(context),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Row(
                                                children: [
                                                  _ConversationSegment(
                                                    label: 'Sơ đồ luồng',
                                                    selected: _section ==
                                                        _DesktopNavSection.flow,
                                                    onTap: () => setState(
                                                      () => _section =
                                                          _DesktopNavSection
                                                              .flow,
                                                    ),
                                                  ),
                                                  _ConversationSegment(
                                                    label: 'Lịch trình',
                                                    selected: _section ==
                                                        _DesktopNavSection
                                                            .schedules,
                                                    onTap: () => setState(
                                                      () => _section =
                                                          _DesktopNavSection
                                                              .schedules,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        child: _section ==
                                                _DesktopNavSection.flow
                                            ? StudioFlowView(
                                                key: const ValueKey(
                                                  'studio_flow',
                                                ),
                                                state: st,
                                                onNavigateTarget: (target) {
                                                  switch (target) {
                                                    case 'studio':
                                                      setState(() => _section =
                                                          _DesktopNavSection
                                                              .studio);
                                                    case 'aios':
                                                      setState(() => _section =
                                                          _DesktopNavSection
                                                              .aios);
                                                    case 'links':
                                                      setState(() => _section =
                                                          _DesktopNavSection
                                                              .links);
                                                    case 'schedules':
                                                      setState(() => _section =
                                                          _DesktopNavSection
                                                              .schedules);
                                                    case 'groups':
                                                      unawaited(
                                                        _openGroupWorkspace(),
                                                      );
                                                    case 'settings':
                                                      setState(() => _section =
                                                          _DesktopNavSection
                                                              .settings);
                                                    default:
                                                      setState(() => _section =
                                                          _DesktopNavSection
                                                              .threads);
                                                  }
                                                },
                                              )
                                            : StudioHubView(
                                                key: const ValueKey(
                                                  'studio_schedules',
                                                ),
                                                state: st,
                                                mode: StudioSectionMode
                                                    .schedules,
                                                onOpenThread: () => setState(
                                                  () => _section =
                                                      _DesktopNavSection
                                                          .threads,
                                                ),
                                              ),
                                      ),
                                    ],
                                  ),
                                _DesktopNavSection.agents => StudioHubView(
                                    key: const ValueKey('studio_agents'),
                                    state: st,
                                    mode: StudioSectionMode.agents,
                                    onOpenThread: () => setState(
                                      () => _section =
                                          _DesktopNavSection.threads,
                                    ),
                                  ),
                                _DesktopNavSection.links => StudioHubView(
                                    key: const ValueKey('studio_links'),
                                    state: st,
                                    mode: StudioSectionMode.links,
                                    onOpenThread: () => setState(
                                      () => _section =
                                          _DesktopNavSection.threads,
                                    ),
                                  ),
                                _DesktopNavSection.settings => HostsSettingsView(
                                    state: st,
                                    prefs: prefs,
                                    updateService: _updateService,
                                    onBackToThreads: () => setState(
                                      () => _section =
                                          _DesktopNavSection.threads,
                                    ),
                                    onOpenGroupWorkspace: () =>
                                        unawaited(_openGroupWorkspace()),
                                  ),
                                _DesktopNavSection.groups => GroupWorkspaceView(
                                    state: st,
                                    sendOnEnter: prefs.sendOnEnter,
                                    inspectorOpen: canShowInspector,
                                    focusMode: prefs.focusMode,
                                    onToggleFocusMode: () =>
                                        unawaited(prefs.toggleFocusMode()),
                                    onToggleInspector: () =>
                                        unawaited(prefs.toggleInspector()),
                                    onOpenCommandPalette: _openCommandPalette,
                                    onCreateGroup: () =>
                                        unawaited(_openCreateGroup()),
                                    onEditActiveGroup: st.activeGroupDetail !=
                                            null
                                        ? () => unawaited(
                                              _openCreateGroup(
                                                existing:
                                                    st.activeGroupDetail!.room,
                                              ),
                                            )
                                        : null,
                                    leadingWidget: !prefs.sidebarVisible
                                        ? IconButton(
                                            tooltip:
                                                'Hiện danh sách Nhóm (${isMac ? "⌘B" : "Ctrl+B"})',
                                            icon: const Icon(
                                              CupertinoIcons.sidebar_left,
                                              size: 18,
                                            ),
                                            onPressed: () =>
                                                prefs.toggleSidebar(),
                                          )
                                        : null,
                                  ),
                                _DesktopNavSection.threads => ThreadScreen(
                                    state: st,
                                    freefallController: _freefallController,
                                    embeddedInTab: true,
                                    sendOnEnter: prefs.sendOnEnter,
                                    inspectorOpen: canShowInspector,
                                    focusMode: prefs.focusMode,
                                    onToggleFocusMode: () =>
                                        unawaited(prefs.toggleFocusMode()),
                                    onToggleInspector: () =>
                                        unawaited(prefs.toggleInspector()),
                                    onOpenCommandPalette: _openCommandPalette,
                                    onOpenGroupWorkspace: () =>
                                        unawaited(_openGroupWorkspace()),
                                    leadingWidget: !prefs.sidebarVisible
                                        ? IconButton(
                                            tooltip:
                                                'Hiện thanh phiên (${isMac ? "⌘B" : "Ctrl+B"})',
                                            icon: const Icon(
                                              CupertinoIcons.sidebar_left,
                                              size: 18,
                                            ),
                                            onPressed: () =>
                                                prefs.toggleSidebar(),
                                          )
                                        : null,
                                    onOpenSettings: () => setState(
                                      () => _section =
                                          _DesktopNavSection.settings,
                                    ),
                                  ),
                              },
                            ),

                            // 4. Context-Aware Right Inspector Pane (Docked on ultra-wide >= 1520px)
                            if (dockInspectorSideBySide) buildInspectorWidget(),
                          ],
                        ),
                        // Overlay Right Inspector Drawer on standard laptops (< 1520px)
                        // so opening Context/Browser/Memory never crushes the AI working canvas.
                        if (overlayInspector) ...[
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onTap: () => unawaited(
                                prefs.setInspectorVisible(false),
                              ),
                              child: Container(
                                color: Colors.black.withValues(
                                  alpha: T3Colors.isDark(context) ? 0.28 : 0.10,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 0,
                            right: 0,
                            bottom: 0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha:
                                          T3Colors.isDark(context) ? 0.45 : 0.16,
                                    ),
                                    blurRadius: 28,
                                    offset: const Offset(-6, 0),
                                  ),
                                ],
                              ),
                              child: buildInspectorWidget(),
                            ),
                          ),
                        ],
                        if (!prefs.sidebarVisible &&
                            (isStudioFullSection ||
                                _section == _DesktopNavSection.settings))
                          Positioned(
                            top: isMac ? 34 : 10,
                            left: 10,
                            child: Tooltip(
                              message:
                                  'Hiện thanh bên (${isMac ? "⌘B" : "Ctrl+B"})',
                              child: Material(
                                color: T3Colors.surface(context),
                                borderRadius: BorderRadius.circular(8),
                                elevation: 1,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => prefs.toggleSidebar(),
                                  child: Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: T3Colors.border(context),
                                        width: 0.75,
                                      ),
                                    ),
                                    child: Icon(
                                      CupertinoIcons.sidebar_left,
                                      size: 16,
                                      color: T3Colors.ink(context),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          right: 18,
                          bottom: _updateService.showBanner ? 84 : 18,
                          child: FreefallFloatingHud(
                            controller: _freefallController,
                            onOpenSheet: () => showFreefallControlSheet(
                              context,
                              state: st,
                              controller: _freefallController,
                            ),
                          ),
                        ),
                        if (_updateService.showBanner)
                          Positioned(
                            right: 18,
                            bottom: 18,
                            child: DesktopUpdateBanner(
                              updateService: _updateService,
                            ),
                          ),
                        if (_activeNotice != null)
                          Positioned(
                            top: isMac ? 38 : 14,
                            right: 18,
                            child: _InAppNoticeToast(
                              notice: _activeNotice!,
                              onOpen: () {
                                final sid = _activeNotice?.sessionId;
                                setState(() {
                                  _activeNotice = null;
                                  _section = _DesktopNavSection.threads;
                                });
                                if (sid != null && sid.isNotEmpty) {
                                  unawaited(st.openSessionById(sid));
                                }
                              },
                              onDismiss: () =>
                                  setState(() => _activeNotice = null),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );

        return _wrapWithPlatformMenus(child: shell);
      },
    );
  }

  Widget _buildPrimaryNavRail(
    BuildContext context, {
    required AgentState st,
    required DesktopPreferences prefs,
    required Color accent,
    required bool expanded,
    required int pendingApprovalsCount,
    required int runningGroupsCount,
  }) {
    final isMac = Platform.isMacOS;
    final topPad = isMac ? 36.0 : 14.0;
    final isStudioVaultActive = _section == _DesktopNavSection.studio ||
        _section == _DesktopNavSection.links ||
        _section == _DesktopNavSection.agents;
    final isAutomationActive = _section == _DesktopNavSection.flow ||
        _section == _DesktopNavSection.schedules;

    Widget buildRailItem({
      required IconData icon,
      required IconData activeIcon,
      required String label,
      required bool selected,
      required VoidCallback onTap,
      int badgeCount = 0,
    }) {
      return _StudioRailItem(
        icon: selected ? activeIcon : icon,
        label: label,
        selected: selected,
        expanded: expanded,
        badgeCount: badgeCount,
        onTap: onTap,
      );
    }

    final hostName = st.activeHost?.name ?? 'Chưa kết nối';
    final userName =
        st.isUserLoggedIn ? st.currentUser!.displayName : 'Tài khoản Studio';
    final userSub = st.isUserLoggedIn
        ? '@${st.currentUser!.username}'
        : (st.isConnected ? 'Đã kết nối' : 'Chưa đăng nhập');

    return Container(
      color: T3Colors.rail(context),
      child: Column(
        crossAxisAlignment:
            expanded ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
        children: [
          // Brand Header
          Padding(
            padding: EdgeInsets.fromLTRB(
              expanded ? 14 : 0,
              topPad,
              expanded ? 12 : 0,
              14,
            ),
            child: Row(
              mainAxisAlignment:
                  expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: T3Colors.brandGradient(context),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.28),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'HQ',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (expanded) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'HQ AI Studio',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: T3Colors.ink(context),
                          ),
                        ),
                        Text(
                          'Trợ lý AI đa máy',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: T3Colors.inkMuted(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Primary Navigation Sections
          Expanded(
            child: ListView(
              padding: EdgeInsets.symmetric(horizontal: expanded ? 10 : 8),
              children: [
                buildRailItem(
                  icon: CupertinoIcons.chat_bubble_2,
                  activeIcon: CupertinoIcons.chat_bubble_2_fill,
                  label: 'Trò chuyện',
                  selected: _section == _DesktopNavSection.threads,
                  badgeCount: pendingApprovalsCount,
                  onTap: () {
                    setState(() => _section = _DesktopNavSection.threads);
                    if (!prefs.sidebarVisible) {
                      unawaited(prefs.setSidebarVisible(true));
                    }
                  },
                ),
                const SizedBox(height: 3),
                buildRailItem(
                  icon: CupertinoIcons.person_3,
                  activeIcon: CupertinoIcons.person_3_fill,
                  label: 'Nhóm AI',
                  selected: _section == _DesktopNavSection.groups,
                  badgeCount: runningGroupsCount,
                  onTap: () => unawaited(_openGroupWorkspace()),
                ),
                const SizedBox(height: 3),
                buildRailItem(
                  icon: CupertinoIcons.shield,
                  activeIcon: CupertinoIcons.shield_lefthalf_fill,
                  label: 'AI-OS PRO',
                  selected: _section == _DesktopNavSection.aios,
                  onTap: () =>
                      setState(() => _section = _DesktopNavSection.aios),
                ),
                const SizedBox(height: 3),
                buildRailItem(
                  icon: CupertinoIcons.layers_alt,
                  activeIcon: CupertinoIcons.layers_alt_fill,
                  label: 'Kho Studio',
                  selected: isStudioVaultActive,
                  onTap: () =>
                      setState(() => _section = _DesktopNavSection.studio),
                ),
                const SizedBox(height: 3),
                buildRailItem(
                  icon: CupertinoIcons.book,
                  activeIcon: CupertinoIcons.book_fill,
                  label: 'Second Brain',
                  selected: _section == _DesktopNavSection.brain,
                  onTap: () =>
                      setState(() => _section = _DesktopNavSection.brain),
                ),
                const SizedBox(height: 3),
                buildRailItem(
                  icon: CupertinoIcons.arrow_branch,
                  activeIcon: CupertinoIcons.graph_circle_fill,
                  label: 'Tự động hóa',
                  selected: isAutomationActive,
                  onTap: () =>
                      setState(() => _section = _DesktopNavSection.flow),
                ),
                const SizedBox(height: 3),
                buildRailItem(
                  icon: CupertinoIcons.gear,
                  activeIcon: CupertinoIcons.gear_solid,
                  label: 'Cài đặt',
                  selected: _section == _DesktopNavSection.settings,
                  onTap: () {
                    setState(() => _section = _DesktopNavSection.settings);
                    unawaited(st.refreshFleetOverview(silent: true));
                  },
                ),
              ],
            ),
          ),

          // Compact Functional Footer: Gateway Host + Profile + Theme Toggle
          Divider(height: 1, color: T3Colors.border(context)),
          Padding(
            padding: EdgeInsets.fromLTRB(
              expanded ? 10 : 8,
              8,
              expanded ? 10 : 8,
              10,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: 'Máy chủ: $hostName (${st.isConnected ? 'Trực tuyến' : 'Ngoại tuyến'})',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => showMachinePickerSheet(
                      context,
                      state: st,
                      accent: accent,
                      onOpenGroupWorkspace: () =>
                          unawaited(_openGroupWorkspace()),
                      onOpenSettings: () => setState(
                        () => _section = _DesktopNavSection.settings,
                      ),
                    ),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: expanded ? 9 : 0,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: T3Colors.surface(context),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: T3Colors.border(context),
                          width: 0.75,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: expanded
                            ? MainAxisAlignment.start
                            : MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: st.isConnected
                                  ? T3Colors.greenOf(context)
                                  : T3Colors.amberOf(context),
                            ),
                          ),
                          if (expanded) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                hostName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: T3Colors.ink(context),
                                ),
                              ),
                            ),
                            Icon(
                              CupertinoIcons.chevron_up_chevron_down,
                              size: 11,
                              color: T3Colors.inkMuted(context),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: expanded
                      ? MainAxisAlignment.start
                      : MainAxisAlignment.center,
                  children: [
                    Expanded(
                      flex: expanded ? 1 : 0,
                      child: Tooltip(
                        message: st.isUserLoggedIn
                            ? '${st.currentUser!.displayName} (@${st.currentUser!.username})'
                            : 'Đăng nhập / Đồng bộ tài khoản',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () =>
                              showAccountAuthSheet(context, state: st),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: expanded ? 4 : 2,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize:
                                  expanded ? MainAxisSize.max : MainAxisSize.min,
                              children: [
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: T3Colors.activePillBg(context),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    st.isUserLoggedIn
                                        ? CupertinoIcons.person_fill
                                        : CupertinoIcons.person,
                                    size: 14,
                                    color: T3Colors.activePillFg(context),
                                  ),
                                ),
                                if (expanded) ...[
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          userName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: T3Colors.ink(context),
                                          ),
                                        ),
                                        Text(
                                          userSub,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: T3Colors.inkMuted(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (expanded)
                      IconButton(
                        tooltip: T3Colors.isDark(context)
                            ? 'Chuyển sang giao diện Sáng'
                            : 'Chuyển sang giao diện Tối',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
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
                          size: 14.5,
                          color: T3Colors.inkSecondary(context),
                        ),
                      ),
                  ],
                ),
                if (!expanded) ...[
                  const SizedBox(height: 2),
                  IconButton(
                    tooltip: T3Colors.isDark(context)
                        ? 'Chuyển sang giao diện Sáng'
                        : 'Chuyển sang giao diện Tối',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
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
                      size: 14.5,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnifiedSidebar(
    BuildContext context, {
    required AgentState st,
    required DesktopPreferences prefs,
    required Color accent,
    required List<AgentSessionSummary> flatItems,
    required List<(String, List<AgentSessionSummary>)> timeBuckets,
    required List<AgentProjectGroup> projectGroups,
    required AgentEngineId? activeEngine,
    required int pendingApprovalsCount,
    required int runningGroupsCount,
  }) {
    final isMac = Platform.isMacOS;
    final mod = isMac ? '⌘' : 'Ctrl+';
    final topPad = isMac ? 14.0 : 12.0;
    final q = _query.trim().toLowerCase();
    final filteredRooms = st.groupRooms.where((r) {
      if (q.isEmpty) return true;
      return r.name.toLowerCase().contains(q) ||
          r.dispatchModeLabel.toLowerCase().contains(q);
    }).toList();
    final activeRoomId = st.activeGroupDetail?.room.roomId;

    final showGroups = _convFilter != _ConversationFilter.threads;
    final showThreads = _convFilter != _ConversationFilter.groups;
    final hasAnyListItems =
        (showGroups && filteredRooms.isNotEmpty) ||
        (showThreads && flatItems.isNotEmpty);

    return Container(
      color: T3Colors.sidebar(context),
      child: Column(
        children: [
          // 1. Top Search Row + "+ Mới" + Collapse
          Padding(
            padding: EdgeInsets.fromLTRB(12, topPad, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    focusNode: _searchFocus,
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: T3Colors.surface(context),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      hintText: 'Tìm kiếm cuộc hội thoại…',
                      hintStyle: TextStyle(
                        fontSize: 12.5,
                        color: T3Colors.inkMuted(context),
                      ),
                      prefixIcon: Icon(
                        CupertinoIcons.search,
                        size: 14,
                        color: T3Colors.inkMuted(context),
                      ),
                      prefixIconConstraints: const BoxConstraints(minWidth: 30),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              tooltip: 'Xóa bộ lọc',
                              icon: Icon(
                                CupertinoIcons.clear_circled_solid,
                                size: 14,
                                color: T3Colors.inkMuted(context),
                              ),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                            )
                          : Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: _openCommandPalette,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: T3Colors.elevated(context),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: T3Colors.border(context),
                                      width: 0.75,
                                    ),
                                  ),
                                  child: Text(
                                    '${mod}K',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: T3Colors.inkSecondary(context),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      suffixIconConstraints: const BoxConstraints(minHeight: 24),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: T3Colors.border(context),
                          width: 0.75,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: accent.withValues(alpha: 0.65),
                          width: 1,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                PopupMenuButton<String>(
                  tooltip: 'Tạo cuộc trò chuyện mới (${mod}N)',
                  position: PopupMenuPosition.under,
                  offset: const Offset(0, 8),
                  constraints: const BoxConstraints(
                    minWidth: 276,
                    maxWidth: 304,
                  ),
                  onSelected: (value) {
                    if (value == 'thread') {
                      unawaited(_openNewThread());
                    } else if (value == 'group') {
                      unawaited(_openCreateGroup());
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem<String>(
                      enabled: false,
                      height: 24,
                      padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
                      child: Text(
                        'TẠO MỚI',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                          color: T3Colors.inkMuted(ctx),
                        ),
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'thread',
                      height: 54,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: _StudioCreateMenuTile(
                        icon: CupertinoIcons.chat_bubble_2_fill,
                        iconBg: T3Colors.activePillBg(ctx),
                        iconFg: T3Colors.activePillFg(ctx),
                        title: 'Phiên 1-1 mới',
                        subtitle: 'Chat trực tiếp với 1 AI Agent',
                        shortcut: '${mod}N',
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'group',
                      height: 54,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: _StudioCreateMenuTile(
                        icon: CupertinoIcons.person_3_fill,
                        iconBg: T3Colors.greenOf(ctx).withValues(alpha: 0.13),
                        iconFg: T3Colors.greenOf(ctx),
                        title: 'Nhóm AI đa máy',
                        subtitle: 'Phối hợp nhiều Agent & AI-OS PRO',
                      ),
                    ),
                  ],
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      gradient: T3Colors.brandGradient(context),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.24),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Icon(
                      CupertinoIcons.plus,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  tooltip: 'Ẩn danh sách phiên (${mod}B)',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  onPressed: () => prefs.toggleSidebar(),
                  icon: Icon(
                    CupertinoIcons.sidebar_left,
                    size: 15,
                    color: T3Colors.inkSecondary(context),
                  ),
                ),
              ],
            ),
          ),

          // 2. 1-Click Engine Filter Pills Row (Tất cả · HQ · AGV · Hermes · Harness) + Options
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _QuickFilterPill(
                          label: 'Tất cả (${st.sessions.length})',
                          selected: activeEngine == null &&
                              _convFilter != _ConversationFilter.groups,
                          onTap: () {
                            st.setThreadEngineFilter(null);
                            setState(
                              () => _convFilter = _ConversationFilter.all,
                            );
                          },
                        ),
                        const SizedBox(width: 5),
                        for (final engId in AgentEngineId.values) ...[
                          _QuickFilterPill(
                            label: switch (engId) {
                              AgentEngineId.hq => 'HQ',
                              AgentEngineId.antigravity => 'AGV',
                              AgentEngineId.hermes => 'Hermes',
                              AgentEngineId.harness => 'DSH',
                            },
                            dotColor: T3Colors.engineBadgeColor(context, engId),
                            selected: activeEngine == engId &&
                                _convFilter != _ConversationFilter.groups,
                            onTap: () {
                              st.setThreadEngineFilter(
                                activeEngine == engId ? null : engId,
                              );
                              setState(
                                () => _convFilter = _ConversationFilter.threads,
                              );
                            },
                          ),
                          const SizedBox(width: 5),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                PopupMenuButton<String>(
                  tooltip: 'Tùy chọn hiển thị & Lọc nâng cao',
                  position: PopupMenuPosition.under,
                  offset: const Offset(0, 6),
                  padding: EdgeInsets.zero,
                  onSelected: (val) {
                    if (val == 'filter_all') {
                      setState(() => _convFilter = _ConversationFilter.all);
                    } else if (val == 'filter_threads') {
                      setState(() => _convFilter = _ConversationFilter.threads);
                    } else if (val == 'filter_groups') {
                      setState(() => _convFilter = _ConversationFilter.groups);
                    } else if (val == 'group_agent') {
                      setState(() => _groupByProject = false);
                    } else if (val == 'group_project') {
                      setState(() => _groupByProject = true);
                    } else if (val == 'toggle_collapse_all') {
                      setState(() {
                        if (_collapsedEngines.length ==
                            AgentEngineId.values.length) {
                          _collapsedEngines.clear();
                        } else {
                          _collapsedEngines.addAll(AgentEngineId.values);
                        }
                      });
                    } else if (val == 'sync') {
                      unawaited(st.syncAllEngines());
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem<String>(
                      enabled: false,
                      height: 24,
                      child: Text(
                        'CHẾ ĐỘ LỌC',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: T3Colors.inkMuted(context),
                        ),
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'filter_all',
                      height: 32,
                      child: Row(
                        children: [
                          Icon(
                            _convFilter == _ConversationFilter.all
                                ? CupertinoIcons.checkmark_alt
                                : CupertinoIcons.layers,
                            size: 14,
                            color: _convFilter == _ConversationFilter.all
                                ? accent
                                : T3Colors.inkSecondary(context),
                          ),
                          const SizedBox(width: 8),
                          const Text('Tất cả (1-1 & Nhóm)', style: TextStyle(fontSize: 12.5)),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'filter_threads',
                      height: 32,
                      child: Row(
                        children: [
                          Icon(
                            _convFilter == _ConversationFilter.threads
                                ? CupertinoIcons.checkmark_alt
                                : CupertinoIcons.chat_bubble_2,
                            size: 14,
                            color: _convFilter == _ConversationFilter.threads
                                ? accent
                                : T3Colors.inkSecondary(context),
                          ),
                          const SizedBox(width: 8),
                          const Text('Chỉ phiên 1-1', style: TextStyle(fontSize: 12.5)),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'filter_groups',
                      height: 32,
                      child: Row(
                        children: [
                          Icon(
                            _convFilter == _ConversationFilter.groups
                                ? CupertinoIcons.checkmark_alt
                                : CupertinoIcons.person_3,
                            size: 14,
                            color: _convFilter == _ConversationFilter.groups
                                ? accent
                                : T3Colors.inkSecondary(context),
                          ),
                          const SizedBox(width: 8),
                          const Text('Chỉ Nhóm AI', style: TextStyle(fontSize: 12.5)),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(height: 8),
                    PopupMenuItem<String>(
                      enabled: false,
                      height: 24,
                      child: Text(
                        'NHÓM LỊCH SỬ',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: T3Colors.inkMuted(context),
                        ),
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'group_agent',
                      height: 32,
                      child: Row(
                        children: [
                          Icon(
                            !_groupByProject
                                ? CupertinoIcons.checkmark_alt
                                : CupertinoIcons.square_stack_3d_up,
                            size: 14,
                            color: !_groupByProject
                                ? accent
                                : T3Colors.inkSecondary(context),
                          ),
                          const SizedBox(width: 8),
                          const Text('Theo 4 Agent', style: TextStyle(fontSize: 12.5)),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'group_project',
                      height: 32,
                      child: Row(
                        children: [
                          Icon(
                            _groupByProject
                                ? CupertinoIcons.checkmark_alt
                                : CupertinoIcons.folder,
                            size: 14,
                            color: _groupByProject
                                ? accent
                                : T3Colors.inkSecondary(context),
                          ),
                          const SizedBox(width: 8),
                          const Text('Theo Dự án', style: TextStyle(fontSize: 12.5)),
                        ],
                      ),
                    ),
                    if (!_groupByProject)
                      PopupMenuItem<String>(
                        value: 'toggle_collapse_all',
                        height: 32,
                        child: Row(
                          children: [
                            Icon(
                              _collapsedEngines.length ==
                                      AgentEngineId.values.length
                                  ? CupertinoIcons.chevron_down_square
                                  : CupertinoIcons.chevron_up_square,
                              size: 14,
                              color: T3Colors.inkSecondary(context),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _collapsedEngines.length ==
                                      AgentEngineId.values.length
                                  ? 'Mở rộng tất cả Agent'
                                  : 'Thu gọn tất cả Agent',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                    PopupMenuItem<String>(
                      value: 'sync',
                      height: 32,
                      child: Row(
                        children: [
                          Icon(
                            CupertinoIcons.refresh,
                            size: 14,
                            color: T3Colors.inkSecondary(context),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Đồng bộ tất cả (${mod}R)',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: (_groupByProject ||
                              _convFilter == _ConversationFilter.groups)
                          ? T3Colors.activePillBg(context)
                          : T3Colors.elevated(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      st.isRefreshing
                          ? CupertinoIcons.arrow_2_circlepath
                          : CupertinoIcons.ellipsis,
                      size: 14,
                      color: (_groupByProject ||
                              _convFilter == _ConversationFilter.groups)
                          ? T3Colors.activePillFg(context)
                          : T3Colors.inkSecondary(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: T3Colors.border(context)),

          if (!st.isConnected)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: () =>
                    setState(() => _section = _DesktopNavSection.settings),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: T3Colors.amberOf(context).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: T3Colors.amberOf(context).withValues(alpha: 0.35),
                      width: 0.75,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.wifi_exclamationmark,
                        size: 14,
                        color: T3Colors.amberOf(context),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'Chưa kết nối Gateway · Bấm để cài đặt',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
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

          // 4. Unified Conversations List (Nhóm AI + Phiên 1-1)
          Expanded(
            child: !hasAnyListItems
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.chat_bubble_2,
                            size: 26,
                            color: T3Colors.inkMuted(context),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _query.isNotEmpty
                                ? 'Không tìm thấy cuộc trò chuyện'
                                : 'Chưa có cuộc trò chuyện nào',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.tonalIcon(
                            onPressed: _convFilter == _ConversationFilter.groups
                                ? () => unawaited(_openCreateGroup())
                                : _openNewThread,
                            icon: const Icon(CupertinoIcons.plus, size: 14),
                            label: Text(
                              _convFilter == _ConversationFilter.groups
                                  ? 'Tạo Nhóm AI'
                                  : 'Tạo phiên mới',
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
                    children: [
                      if (showGroups && filteredRooms.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 4, 8, 4),
                          child: Text(
                            'NHÓM AI (${filteredRooms.length})',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.65,
                              color: T3Colors.inkMuted(context),
                            ),
                          ),
                        ),
                        for (final r in filteredRooms)
                          _DesktopGroupTile(
                            room: r,
                            isActive: _section == _DesktopNavSection.groups &&
                                activeRoomId == r.roomId,
                            onTap: () {
                              setState(
                                () => _section = _DesktopNavSection.groups,
                              );
                              unawaited(st.openGroupRoom(r.roomId));
                            },
                            onEdit: () =>
                                unawaited(_openCreateGroup(existing: r)),
                            onDelete: () =>
                                unawaited(st.deleteGroupRoom(r.roomId)),
                          ),
                        if (showThreads && flatItems.isNotEmpty)
                          const SizedBox(height: 6),
                      ],
                      if (showThreads && flatItems.isNotEmpty) ...[
                        if (!_groupByProject)
                          for (final engId in AgentEngineId.values)
                            Builder(
                              builder: (_) {
                                if (activeEngine != null &&
                                    activeEngine != engId) {
                                  return const SizedBox.shrink();
                                }
                                final engineSessions = flatItems
                                    .where((s) => s.engine == engId)
                                    .toList();
                                if (engineSessions.isEmpty) {
                                  return const SizedBox.shrink();
                                }
                                final collapsed =
                                    _collapsedEngines.contains(engId);
                                final expandedAll =
                                    _expandedEngineHistory.contains(engId) ||
                                        activeEngine == engId ||
                                        _query.isNotEmpty;
                                const int defaultLimit = 5;
                                final visibleCount = expandedAll
                                    ? engineSessions.length
                                    : engineSessions.length
                                        .clamp(0, defaultLimit);
                                final hasRunning = engineSessions
                                    .any((s) => s.status == 'running');
                                final engColor = T3Colors.engineBadgeColor(
                                  context,
                                  engId,
                                );

                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        4,
                                        6,
                                        2,
                                        2,
                                      ),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () {
                                          setState(() {
                                            if (collapsed) {
                                              _collapsedEngines.remove(engId);
                                            } else {
                                              _collapsedEngines.add(engId);
                                            }
                                          });
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 5,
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
                                                color: T3Colors.inkMuted(
                                                  context,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Container(
                                                width: 7,
                                                height: 7,
                                                decoration: BoxDecoration(
                                                  color: engColor,
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: Text(
                                                  engId.displayName,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: T3Colors.ink(
                                                      context,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              if (hasRunning) ...[
                                                Icon(
                                                  CupertinoIcons.bolt_fill,
                                                  size: 10.5,
                                                  color: T3Colors.amberOf(
                                                    context,
                                                  ),
                                                ),
                                                const SizedBox(width: 5),
                                              ],
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 1,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: T3Colors.elevated(
                                                    context,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                    999,
                                                  ),
                                                ),
                                                child: Text(
                                                  '${engineSessions.length}',
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    fontFeatures:
                                                        T3Colors.tabularDigits,
                                                    color:
                                                        T3Colors.inkSecondary(
                                                      context,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (!collapsed) ...[
                                      for (var i = 0; i < visibleCount; i++)
                                        _DesktopSessionTile(
                                          session: engineSessions[i],
                                          isActive: _section ==
                                                  _DesktopNavSection.threads &&
                                              st.activeSession?.sessionId ==
                                                  engineSessions[i].sessionId,
                                          showProject: true,
                                          showEngineInSubtitle: false,
                                          onTap: () {
                                            setState(
                                              () => _section =
                                                  _DesktopNavSection.threads,
                                            );
                                            unawaited(
                                              st.openSession(engineSessions[i]),
                                            );
                                          },
                                          onDelete: () => st.deleteSession(
                                            engineSessions[i],
                                          ),
                                        ),
                                      if (!expandedAll &&
                                          engineSessions.length > defaultLimit)
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            22,
                                            2,
                                            8,
                                            4,
                                          ),
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(7),
                                            onTap: () => setState(
                                              () => _expandedEngineHistory
                                                  .add(engId),
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 4,
                                              ),
                                              child: Text(
                                                'Xem thêm ${engineSessions.length - defaultLimit} phiên…',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w500,
                                                  color: accent,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ],
                                );
                              },
                            )
                        else
                          for (final group in projectGroups) ...[
                            Builder(
                              builder: (_) {
                                final collapsed = _collapsedProjects
                                    .contains(group.projectKey);
                                final matchingWs = st.workspaces
                                    .where((w) => w.path == group.cwd)
                                    .firstOrNull;
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Padding(
                                      padding:
                                          const EdgeInsets.fromLTRB(4, 6, 2, 2),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              onTap: () {
                                                setState(() {
                                                  if (collapsed) {
                                                    _collapsedProjects.remove(
                                                        group.projectKey);
                                                  } else {
                                                    _collapsedProjects
                                                        .add(group.projectKey);
                                                  }
                                                });
                                              },
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 5,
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
                                                      color: T3Colors.inkMuted(
                                                          context),
                                                    ),
                                                    const SizedBox(width: 5),
                                                    Icon(
                                                      CupertinoIcons.folder,
                                                      size: 13,
                                                      color: T3Colors
                                                          .inkSecondary(
                                                              context),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Expanded(
                                                      child: Text(
                                                        group.projectName,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: T3Colors.ink(
                                                              context),
                                                        ),
                                                      ),
                                                    ),
                                                    Text(
                                                      '${group.sessions.length}',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        color:
                                                            T3Colors.inkMuted(
                                                                context),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (matchingWs != null)
                                            IconButton(
                                              tooltip:
                                                  'Mở phiên mới trong ${group.projectName}',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              constraints:
                                                  const BoxConstraints(
                                                minWidth: 26,
                                                minHeight: 26,
                                              ),
                                              padding: EdgeInsets.zero,
                                              onPressed: () => _openNewThread(
                                                workspace: matchingWs,
                                              ),
                                              icon: Icon(
                                                CupertinoIcons.plus,
                                                size: 13,
                                                color: T3Colors.inkSecondary(
                                                    context),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (!collapsed)
                                      for (final s in group.sessions)
                                        _DesktopSessionTile(
                                          session: s,
                                          isActive: _section ==
                                                  _DesktopNavSection.threads &&
                                              st.activeSession?.sessionId ==
                                                  s.sessionId,
                                          showProject: false,
                                          onTap: () {
                                            setState(
                                              () => _section =
                                                  _DesktopNavSection.threads,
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
                    ],
                  ),
          ),

        ],
      ),
    );
  }

}

class _DesktopGroupTile extends StatefulWidget {
  const _DesktopGroupTile({
    required this.room,
    required this.isActive,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final AgentGroupRoom room;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  State<_DesktopGroupTile> createState() => _DesktopGroupTileState();
}

class _DesktopGroupTileState extends State<_DesktopGroupTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final r = widget.room;
    final accent = T3Colors.accent(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 1.5),
          padding: const EdgeInsets.fromLTRB(8, 9, 8, 9),
          decoration: BoxDecoration(
            color: widget.isActive
                ? T3Colors.activeWash(context)
                : (_hovered ? T3Colors.hoverWash(context) : Colors.transparent),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 28,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: widget.isActive ? accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (r.isRunning) ...[
                          Icon(
                            CupertinoIcons.bolt_fill,
                            size: 11,
                            color: T3Colors.amberOf(context),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            r.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: widget.isActive
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: T3Colors.ink(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${r.memberMachineIds.length} máy · ${r.dispatchModeLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: r.isRunning
                            ? T3Colors.amberOf(context)
                            : T3Colors.inkSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (_hovered) ...[
                IconButton(
                  tooltip: 'Sửa Nhóm',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 24, minHeight: 24),
                  onPressed: widget.onEdit,
                  icon: Icon(
                    CupertinoIcons.pencil,
                    size: 13,
                    color: T3Colors.inkMuted(context),
                  ),
                ),
                IconButton(
                  tooltip: 'Xóa Nhóm',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 24, minHeight: 24),
                  onPressed: widget.onDelete,
                  icon: Icon(
                    CupertinoIcons.trash,
                    size: 13,
                    color: T3Colors.inkMuted(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ConversationSegment extends StatelessWidget {
  const _ConversationSegment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? T3Colors.surface(context) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected
                        ? T3Colors.ink(context)
                        : T3Colors.inkSecondary(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudioRailItem extends StatefulWidget {
  const _StudioRailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.expanded,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool expanded;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  State<_StudioRailItem> createState() => _StudioRailItemState();
}

class _StudioRailItemState extends State<_StudioRailItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final pillBg = T3Colors.activePillBg(context);
    final pillFg = T3Colors.activePillFg(context);
    final accent = T3Colors.accent(context);
    final fg = widget.selected
        ? pillFg
        : (_hovered ? T3Colors.ink(context) : T3Colors.inkSecondary(context));

    final tile = Semantics(
      button: true,
      selected: widget.selected,
      excludeSemantics: true,
      label: widget.label,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: widget.onTap,
          child: Container(
            height: 36,
            padding: EdgeInsets.symmetric(horizontal: widget.expanded ? 11 : 0),
            decoration: BoxDecoration(
              color: widget.selected
                  ? pillBg
                  : (_hovered
                      ? T3Colors.hoverWash(context)
                      : Colors.transparent),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: widget.expanded
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                Icon(widget.icon, size: 16.5, color: fg),
                if (widget.expanded) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: widget.selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: widget.selected
                            ? pillFg
                            : T3Colors.inkSecondary(context),
                      ),
                    ),
                  ),
                  if (widget.badgeCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${widget.badgeCount}',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          fontFeatures: T3Colors.tabularDigits,
                          color: T3Colors.onAccent(context),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    return widget.expanded ? tile : Tooltip(message: widget.label, child: tile);
  }
}

class _StudioCreateMenuTile extends StatelessWidget {
  const _StudioCreateMenuTile({
    required this.icon,
    required this.iconBg,
    required this.iconFg,
    required this.title,
    required this.subtitle,
    this.shortcut,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconFg;
  final String title;
  final String subtitle;
  final String? shortcut;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 16, color: iconFg),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: T3Colors.ink(context),
                ),
              ),
              const SizedBox(height: 1.5),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w400,
                  color: T3Colors.inkSecondary(context),
                ),
              ),
            ],
          ),
        ),
        if (shortcut != null && shortcut!.isNotEmpty) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
            decoration: BoxDecoration(
              color: T3Colors.elevated(context),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: T3Colors.border(context),
                width: 0.75,
              ),
            ),
            child: Text(
              shortcut!,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                fontFeatures: T3Colors.tabularDigits,
                color: T3Colors.inkSecondary(context),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _QuickFilterPill extends StatelessWidget {
  const _QuickFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.dotColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final pillBg = T3Colors.activePillBg(context);
    final pillFg = T3Colors.activePillFg(context);
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? pillBg : T3Colors.surface(context),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? pillFg.withValues(alpha: 0.25)
                : T3Colors.border(context),
            width: 0.75,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                fontFeatures: T3Colors.tabularDigits,
                color: selected ? pillFg : T3Colors.inkSecondary(context),
              ),
            ),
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
    this.showEngineInSubtitle = true,
    required this.onTap,
    required this.onDelete,
  });

  final AgentSessionSummary session;
  final bool isActive;
  final bool showProject;
  final bool showEngineInSubtitle;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  State<_DesktopSessionTile> createState() => _DesktopSessionTileState();
}

class _DesktopSessionTileState extends State<_DesktopSessionTile> {
  bool _hovered = false;

  IconData _engineIcon(AgentEngineId eng) => switch (eng) {
        AgentEngineId.hq => CupertinoIcons.sparkles,
        AgentEngineId.antigravity => CupertinoIcons.chevron_left_slash_chevron_right,
        AgentEngineId.hermes => CupertinoIcons.bolt_horizontal_fill,
        AgentEngineId.harness => Icons.terminal_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final running = s.status == 'running';
    final rel = T3Colors.relativeTime(s.updatedAt);
    final accent = T3Colors.accent(context);
    final engColor = T3Colors.engineBadgeColor(context, s.engine);
    final subtitle = widget.showProject
        ? (widget.showEngineInSubtitle
            ? '${s.projectLabel} · ${s.engine.shortLabel}'
            : s.projectLabel)
        : s.engine.displayName;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
          decoration: BoxDecoration(
            color: widget.isActive
                ? T3Colors.activePillBg(context)
                : (_hovered ? T3Colors.hoverWash(context) : Colors.transparent),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.isActive
                  ? accent.withValues(alpha: 0.25)
                  : Colors.transparent,
              width: 0.85,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: widget.isActive
                      ? T3Colors.surface(context)
                      : engColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: Alignment.center,
                child: Icon(
                  running ? CupertinoIcons.bolt_fill : _engineIcon(s.engine),
                  size: 14,
                  color: running ? T3Colors.amberOf(context) : engColor,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.8,
                        fontWeight:
                            widget.isActive ? FontWeight.w700 : FontWeight.w600,
                        color: widget.isActive
                            ? T3Colors.activePillFg(context)
                            : T3Colors.ink(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: T3Colors.inkSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              if (_hovered)
                IconButton(
                  tooltip: 'Xóa phiên',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 26, minHeight: 26),
                  onPressed: widget.onDelete,
                  icon: Icon(
                    CupertinoIcons.trash,
                    size: 13.5,
                    color: T3Colors.inkMuted(context),
                  ),
                )
              else if (rel.isNotEmpty)
                Text(
                  rel,
                  style: TextStyle(
                    fontSize: 10.5,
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
