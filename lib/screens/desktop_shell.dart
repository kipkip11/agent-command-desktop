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
import '../widgets/account_auth_sheet.dart';
import '../widgets/antigravity_accounts_sheet.dart';
import '../widgets/desktop_command_palette.dart';
import '../widgets/desktop_group_inspector_pane.dart';
import '../widgets/desktop_inspector_pane.dart';
import '../widgets/desktop_pairing_dialog.dart';
import '../widgets/desktop_update_banner.dart';
import '../widgets/fleet_clusters_sheet.dart';
import '../widgets/machine_picker_sheet.dart';
import '../widgets/model_quota_sheet.dart';
import '../widgets/new_session_sheet.dart';
import '../widgets/t3_theme.dart';
import '../widgets/voice_conversation_sheet.dart';
import 'group_workspace_view.dart';
import 'hosts_settings_view.dart';
import 'studio_hub_view.dart';
import 'thread_screen.dart';

enum _DesktopNavSection {
  threads,
  agents,
  groups,
  studio,
  links,
  schedules,
  settings,
}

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
  late final DesktopUpdateService _updateService;

  StreamSubscription<DesktopNotice>? _noticeSub;
  DesktopNotice? _activeNotice;
  Timer? _noticeTimer;

  _DesktopNavSection _section = _DesktopNavSection.threads;
  bool _groupByProject = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _noticeSub = DesktopNotificationService.instance.notices.listen(_onNotice);
    _updateService = DesktopUpdateService(widget.state)..start();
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
                            _section == _DesktopNavSection.agents ||
                            _section == _DesktopNavSection.links ||
                            _section == _DesktopNavSection.schedules;
                    final canShowInspector =
                        _section != _DesktopNavSection.settings &&
                            !isStudioFullSection &&
                            prefs.inspectorVisible &&
                            constraints.maxWidth >= 1140;

                    return Stack(
                      children: [
                        Row(
                          children: [
                            // 1. Primary Studio Navigation Rail (Outer Tabs)
                            _buildNavigationRail(
                              context,
                              st: st,
                              prefs: prefs,
                              accent: accent,
                              pendingApprovalsCount: pendingApprovalsCount,
                              runningGroupsCount: runningGroupsCount,
                            ),
                            VerticalDivider(
                              width: 1,
                              thickness: 0.75,
                              color: T3Colors.border(context),
                            ),

                            // 2. Adaptive Sidebar (Sessions List OR AI Groups List)
                            if (prefs.sidebarVisible &&
                                !isStudioFullSection) ...[
                              SizedBox(
                                width: prefs.sidebarWidth,
                                child: _section == _DesktopNavSection.groups
                                    ? _buildGroupsSidebar(
                                        context,
                                        st: st,
                                        prefs: prefs,
                                        accent: accent,
                                      )
                                    : _buildSessionsSidebar(
                                        context,
                                        st: st,
                                        prefs: prefs,
                                        accent: accent,
                                        flatItems: flatItems,
                                        timeBuckets: timeBuckets,
                                        projectGroups: projectGroups,
                                        activeEngine: activeEngine,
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

                            // 3. Main Content Canvas
                            Expanded(
                              child: switch (_section) {
                                _DesktopNavSection.studio => StudioHubView(
                                    key: const ValueKey('studio_vault'),
                                    state: st,
                                    mode: StudioSectionMode.vault,
                                    onOpenThread: () => setState(
                                      () => _section =
                                          _DesktopNavSection.threads,
                                    ),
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
                                _DesktopNavSection.schedules => StudioHubView(
                                    key: const ValueKey('studio_schedules'),
                                    state: st,
                                    mode: StudioSectionMode.schedules,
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
                                    embeddedInTab: true,
                                    sendOnEnter: prefs.sendOnEnter,
                                    inspectorOpen: canShowInspector,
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

                            // 4. Context-Aware Right Inspector Pane
                            if (canShowInspector)
                              _section == _DesktopNavSection.groups
                                  ? DesktopGroupInspectorPane(
                                      state: st,
                                      onClose: () => unawaited(
                                        prefs.setInspectorVisible(false),
                                      ),
                                      onEditGroup: () {
                                        final active =
                                            st.activeGroupDetail?.room;
                                        if (active != null) {
                                          unawaited(
                                            _openCreateGroup(existing: active),
                                          );
                                        }
                                      },
                                      onOpenSettings: () => setState(
                                        () => _section =
                                            _DesktopNavSection.settings,
                                      ),
                                    )
                                  : DesktopInspectorPane(
                                      state: st,
                                      onClose: () => unawaited(
                                        prefs.setInspectorVisible(false),
                                      ),
                                      onOpenSettings: () => setState(
                                        () => _section =
                                            _DesktopNavSection.settings,
                                      ),
                                      onOpenGroupWorkspace: () =>
                                          unawaited(_openGroupWorkspace()),
                                    ),
                          ],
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

  Widget _buildNavigationRail(
    BuildContext context, {
    required AgentState st,
    required DesktopPreferences prefs,
    required Color accent,
    required int pendingApprovalsCount,
    required int runningGroupsCount,
  }) {
    final isMac = Platform.isMacOS;
    final topInset = isMac ? 38.0 : 12.0;

    return Container(
      width: 86,
      color: T3Colors.rail(context),
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.only(top: topInset, bottom: 8),
              child: Column(
                children: [
                  _RailDestination(
                    icon: _section == _DesktopNavSection.threads
                        ? CupertinoIcons.chat_bubble_2_fill
                        : CupertinoIcons.chat_bubble_2,
                    label: 'Phiên',
                    tooltip: 'Phiên làm việc 1-1 trên từng máy',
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
                  _RailDestination(
                    icon: _section == _DesktopNavSection.agents
                        ? CupertinoIcons.person_2_square_stack_fill
                        : CupertinoIcons.person_2_square_stack,
                    label: 'Agent & Group',
                    tooltip: 'Job Agents chuyên môn & Nhóm Multi-Agent điều phối',
                    selected: _section == _DesktopNavSection.agents,
                    onTap: () =>
                        setState(() => _section = _DesktopNavSection.agents),
                  ),
                  const SizedBox(height: 3),
                  _RailDestination(
                    icon: CupertinoIcons.person_3_fill,
                    label: 'Nhóm AI',
                    tooltip: 'Nhóm AI đa máy & Tự động hỗ trợ biên dịch chéo',
                    selected: _section == _DesktopNavSection.groups,
                    badgeCount: runningGroupsCount,
                    onTap: () => unawaited(_openGroupWorkspace()),
                  ),
                  const SizedBox(height: 3),
                  _RailDestination(
                    icon: _section == _DesktopNavSection.studio
                        ? CupertinoIcons.layers_alt_fill
                        : CupertinoIcons.layers_alt,
                    label: 'Kho Studio',
                    tooltip: 'Kho Skills, Plugins & Kho Repo GitHub dùng chung',
                    selected: _section == _DesktopNavSection.studio,
                    onTap: () =>
                        setState(() => _section = _DesktopNavSection.studio),
                  ),
                  const SizedBox(height: 3),
                  _RailDestination(
                    icon: _section == _DesktopNavSection.links
                        ? CupertinoIcons.link_circle_fill
                        : CupertinoIcons.link,
                    label: 'Kết nối',
                    tooltip: 'Kết nối hợp nhất (HQ Agent · Hermes · MCP)',
                    selected: _section == _DesktopNavSection.links,
                    onTap: () =>
                        setState(() => _section = _DesktopNavSection.links),
                  ),
                  const SizedBox(height: 3),
                  _RailDestination(
                    icon: _section == _DesktopNavSection.schedules
                        ? CupertinoIcons.clock_fill
                        : CupertinoIcons.clock,
                    label: 'Lịch trình',
                    tooltip: 'Lịch trình tự động (Hermes Cron & HQ Scheduler)',
                    selected: _section == _DesktopNavSection.schedules,
                    onTap: () =>
                        setState(() => _section = _DesktopNavSection.schedules),
                  ),
                  const SizedBox(height: 3),
                  _RailDestination(
                    icon: CupertinoIcons.waveform_circle_fill,
                    label: 'Giọng nói',
                    tooltip: 'Hội thoại giọng nói 2 chiều với AI',
                    selected: false,
                    onTap: () => showVoiceConversationSheet(context, state: st),
                  ),
                  const SizedBox(height: 3),
                  _RailDestination(
                    icon: CupertinoIcons.desktopcomputer,
                    label: 'Máy chủ',
                    tooltip: 'Máy chủ, Quyền phối hợp & Cài đặt Desktop',
                    selected: _section == _DesktopNavSection.settings,
                    onTap: () {
                      setState(() => _section = _DesktopNavSection.settings);
                      unawaited(st.refreshFleetOverview(silent: true));
                    },
                  ),
                ],
              ),
            ),
          ),
          // User Sync Avatar button
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Tooltip(
              message: st.isUserLoggedIn
                  ? '${st.currentUser!.displayName} (@${st.currentUser!.username})'
                  : 'Đăng nhập / Tạo User đồng bộ',
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => showAccountAuthSheet(context, state: st),
                child: SizedBox(
                  width: 44,
                  height: 40,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: st.isUserLoggedIn
                              ? accent.withValues(alpha: 0.16)
                              : T3Colors.elevated(context),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: st.isUserLoggedIn
                                ? accent.withValues(alpha: 0.4)
                                : T3Colors.border(context),
                            width: 0.75,
                          ),
                        ),
                        child: Icon(
                          st.isUserLoggedIn
                              ? CupertinoIcons.person_fill
                              : CupertinoIcons.person_add,
                          size: 15,
                          color: st.isUserLoggedIn
                              ? accent
                              : T3Colors.inkSecondary(context),
                        ),
                      ),
                      if (st.isUserLoggedIn)
                        Positioned(
                          right: 5,
                          bottom: 4,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: T3Colors.greenOf(context),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: T3Colors.rail(context),
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Theme Quick Switch
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: IconButton(
              tooltip: T3Colors.isDark(context)
                  ? 'Chuyển sang giao diện Sáng'
                  : 'Chuyển sang giao diện Tối',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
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
                size: 16,
                color: T3Colors.inkSecondary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Sidebar view when the user is in the "Nhóm AI" workspace — mirrors the
  /// exact visual polish of the Sessions sidebar so groups feel first-class.
  Widget _buildGroupsSidebar(
    BuildContext context, {
    required AgentState st,
    required DesktopPreferences prefs,
    required Color accent,
  }) {
    final isMac = Platform.isMacOS;
    final mod = isMac ? '⌘' : 'Ctrl+';
    final topPad = isMac ? 30.0 : 12.0;
    final q = _query.trim().toLowerCase();
    final filteredRooms = st.groupRooms.where((r) {
      if (q.isEmpty) return true;
      return r.name.toLowerCase().contains(q) ||
          r.dispatchModeLabel.toLowerCase().contains(q);
    }).toList();
    final activeRoomId = st.activeGroupDetail?.room.roomId;

    return Container(
      color: T3Colors.sidebar(context),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(14, topPad, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Nhóm AI đa máy',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: T3Colors.ink(context),
                        ),
                      ),
                      Text(
                        '${st.groupRooms.length} nhóm · Tự hỗ trợ biên dịch',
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
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Tạo Nhóm AI mới (${mod}N)',
                  child: Material(
                    color: accent,
                    borderRadius: BorderRadius.circular(10),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => unawaited(_openCreateGroup()),
                      child: SizedBox(
                        width: 34,
                        height: 34,
                        child: Icon(
                          CupertinoIcons.plus,
                          size: 17,
                          color: T3Colors.onAccent(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Filter Groups input
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              controller: _searchCtrl,
              focusNode: _searchFocus,
              onChanged: (v) => setState(() => _query = v),
              style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: T3Colors.elevated(context),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                hintText: 'Lọc Nhóm AI…',
                hintStyle: TextStyle(
                  fontSize: 12.5,
                  color: T3Colors.inkMuted(context),
                ),
                prefixIcon: Icon(
                  CupertinoIcons.search,
                  size: 14,
                  color: T3Colors.inkMuted(context),
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 32),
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
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: T3Colors.surface(context),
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
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          // Utility row: Refresh & Collapse Sidebar
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
            child: Row(
              children: [
                Text(
                  'DANH SÁCH NHÓM',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.65,
                    color: T3Colors.inkMuted(context),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Làm mới danh sách Nhóm',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    unawaited(st.refreshGroupRooms());
                    unawaited(st.refreshFleetOverview(silent: true));
                  },
                  icon: Icon(
                    CupertinoIcons.refresh,
                    size: 14.5,
                    color: T3Colors.inkSecondary(context),
                  ),
                ),
                IconButton(
                  tooltip: 'Ẩn thanh bên (${mod}B)',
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

          Divider(height: 1, color: T3Colors.border(context)),

          Expanded(
            child: filteredRooms.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.person_3,
                            size: 28,
                            color: T3Colors.inkMuted(context),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _query.isNotEmpty
                                ? 'Không tìm thấy Nhóm khớp bộ lọc'
                                : 'Chưa có Nhóm AI nào',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.tonalIcon(
                            onPressed: () => unawaited(_openCreateGroup()),
                            icon: const Icon(CupertinoIcons.plus, size: 14),
                            label: const Text('Tạo Nhóm AI mới'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
                    itemCount: filteredRooms.length,
                    itemBuilder: (_, idx) {
                      final r = filteredRooms[idx];
                      return _DesktopGroupTile(
                        room: r,
                        isActive: r.roomId == activeRoomId,
                        onTap: () => unawaited(st.openGroupRoom(r.roomId)),
                        onEdit: () => unawaited(_openCreateGroup(existing: r)),
                        onDelete: () => unawaited(st.deleteGroupRoom(r.roomId)),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionsSidebar(
    BuildContext context, {
    required AgentState st,
    required DesktopPreferences prefs,
    required Color accent,
    required List<AgentSessionSummary> flatItems,
    required List<(String, List<AgentSessionSummary>)> timeBuckets,
    required List<AgentProjectGroup> projectGroups,
    required AgentEngineId? activeEngine,
  }) {
    final isMac = Platform.isMacOS;
    final mod = isMac ? '⌘' : 'Ctrl+';
    final topPad = isMac ? 30.0 : 12.0;

    return Container(
      color: T3Colors.sidebar(context),
      child: Column(
        children: [
          // Row 1: Compact Machine Selector + Primary New Thread CTA
          Padding(
            padding: EdgeInsets.fromLTRB(12, topPad, 10, 8),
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
                      onOpenGroupWorkspace: () =>
                          unawaited(_openGroupWorkspace()),
                      onOpenSettings: () =>
                          setState(() => _section = _DesktopNavSection.settings),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Tạo phiên mới (${mod}N)',
                  child: Material(
                    color: accent,
                    borderRadius: BorderRadius.circular(10),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _openNewThread,
                      child: SizedBox(
                        width: 34,
                        height: 34,
                        child: Icon(
                          CupertinoIcons.plus,
                          size: 17,
                          color: T3Colors.onAccent(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Row 2: Live Filter Input with Command Palette shortcut pill
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              controller: _searchCtrl,
              focusNode: _searchFocus,
              onChanged: (v) => setState(() => _query = v),
              style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: T3Colors.elevated(context),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                hintText: 'Lọc phiên, dự án…',
                hintStyle: TextStyle(
                  fontSize: 12.5,
                  color: T3Colors.inkMuted(context),
                ),
                prefixIcon: Icon(
                  CupertinoIcons.search,
                  size: 14,
                  color: T3Colors.inkMuted(context),
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 32),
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
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: T3Colors.surface(context),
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
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          // Row 3: Compact Engine Filter + Grouping + Sync + Collapse
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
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
                        horizontal: 9,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: T3Colors.elevated(context),
                        borderRadius: BorderRadius.circular(8),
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
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: T3Colors.ink(context),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            CupertinoIcons.chevron_down,
                            size: 10,
                            color: T3Colors.inkMuted(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () =>
                      setState(() => _groupByProject = !_groupByProject),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4.5,
                    ),
                    decoration: BoxDecoration(
                      color: _groupByProject
                          ? T3Colors.activeWash(context)
                          : T3Colors.elevated(context),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _groupByProject ? 'Dự án' : 'Gần đây',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _groupByProject
                            ? accent
                            : T3Colors.inkSecondary(context),
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Đồng bộ (${mod}R)',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  onPressed: st.isRefreshing ? null : () => st.syncAllEngines(),
                  icon: st.isRefreshing
                      ? SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.7,
                            color: accent,
                          ),
                        )
                      : Icon(
                          CupertinoIcons.refresh,
                          size: 14.5,
                          color: T3Colors.inkSecondary(context),
                        ),
                ),
                IconButton(
                  tooltip: 'Ẩn thanh phiên (${mod}B)',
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

          if (!st.isConnected)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () =>
                    setState(() => _section = _DesktopNavSection.settings),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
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
                            size: 26,
                            color: T3Colors.inkMuted(context),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _query.isNotEmpty
                                ? 'Không tìm thấy phiên phù hợp'
                                : 'Chưa có phiên nào',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.tonalIcon(
                            onPressed: _openNewThread,
                            icon: const Icon(CupertinoIcons.plus, size: 14),
                            label: const Text('Tạo phiên mới'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
                    children: [
                      if (!_groupByProject)
                        for (final bucket in timeBuckets) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 8, 8, 4),
                            child: Text(
                              bucket.$1,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.65,
                                color: T3Colors.inkMuted(context),
                              ),
                            ),
                          ),
                          for (final s in bucket.$2)
                            _DesktopSessionTile(
                              session: s,
                              isActive: _section == _DesktopNavSection.threads &&
                                  st.activeSession?.sessionId == s.sessionId,
                              showProject: true,
                              onTap: () {
                                setState(
                                  () => _section = _DesktopNavSection.threads,
                                );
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
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      letterSpacing: 0.55,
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
                                                    fontSize: 10.5,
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
                                          size: 13.5,
                                          color: T3Colors.inkSecondary(context),
                                        ),
                                      ),
                                    ],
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

class _RailDestination extends StatefulWidget {
  const _RailDestination({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  State<_RailDestination> createState() => _RailDestinationState();
}

class _RailDestinationState extends State<_RailDestination> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final accent = T3Colors.accent(context);
    final fg = widget.selected
        ? accent
        : (_hovered ? T3Colors.ink(context) : T3Colors.inkSecondary(context));

    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: widget.label,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: widget.onTap,
            child: Container(
              width: 78,
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
              decoration: BoxDecoration(
                color: widget.selected
                    ? T3Colors.activeWash(context)
                    : (_hovered
                        ? T3Colors.hoverWash(context)
                        : Colors.transparent),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(widget.icon, size: 18.5, color: fg),
                      if (widget.badgeCount > 0)
                        Positioned(
                          right: -8,
                          top: -5,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4.5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: T3Colors.redOf(context),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${widget.badgeCount}',
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3.5),
                  Text(
                    widget.label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    softWrap: true,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.2,
                      fontWeight:
                          widget.selected ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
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
    final accent = T3Colors.accent(context);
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
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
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
                        if (running) ...[
                          Icon(
                            CupertinoIcons.bolt_fill,
                            size: 11,
                            color: T3Colors.amberOf(context),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            s.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: widget.isActive
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: widget.isActive
                                  ? T3Colors.ink(context)
                                  : T3Colors.ink(context)
                                      .withValues(alpha: 0.92),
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
                        fontSize: 11,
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
