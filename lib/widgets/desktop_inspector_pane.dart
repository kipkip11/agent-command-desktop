import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/agent_state.dart';
import 'browser_live_panel.dart';
import 'fleet_clusters_sheet.dart';
import 'freefall_control_sheet.dart';
import 'group_war_room_sheet.dart';
import 'machine_picker_sheet.dart';
import 'model_quota_sheet.dart';
import 't3_theme.dart';
import 'voice_conversation_sheet.dart';

enum _RightStudioTab { context, browser, memory }

/// Collapsible & Resizable 3-Tab Right Studio Panel (`split-views.md`).
/// Tab 1: Ngữ cảnh (Fleet, Model/Quota, Git, Shared Working State)
/// Tab 2: Trình duyệt (Live CDP Browser & Agent Action View + Take-Over)
/// Tab 3: Bộ nhớ chung (Cross-Agent Shared Facts & Recall)
class DesktopInspectorPane extends StatefulWidget {
  const DesktopInspectorPane({
    super.key,
    required this.state,
    required this.onClose,
    required this.onOpenSettings,
    this.onOpenGroupWorkspace,
  });

  final AgentState state;
  final VoidCallback onClose;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenGroupWorkspace;

  @override
  State<DesktopInspectorPane> createState() => _DesktopInspectorPaneState();
}

class _DesktopInspectorPaneState extends State<DesktopInspectorPane> {
  _RightStudioTab _tab = _RightStudioTab.context;
  double _width = 300;
  bool _userResized = false;

  void _selectTab(_RightStudioTab next) {
    setState(() {
      _tab = next;
      if (!_userResized) {
        _width = next == _RightStudioTab.browser ? 480 : 300;
      }
    });
    if (next == _RightStudioTab.memory) {
      unawaited(widget.state.refreshSharedMemoryState());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final onClose = widget.onClose;
    final onOpenSettings = widget.onOpenSettings;
    final onOpenGroupWorkspace = widget.onOpenGroupWorkspace;
    final accent = T3Colors.accent(context);
    final activeHost = state.activeHost;
    final activeSession = state.activeSession;
    final git = (activeSession != null && activeSession.cwd.isNotEmpty)
        ? state.gitStatusFor(activeSession.cwd)
        : null;
    final activeEngine = activeSession?.engine ?? state.selectedEngine;
    final engineStatus =
        state.engines.where((e) => e.id == activeEngine).firstOrNull;
    final activeModel = engineStatus?.models
            .where((m) => m.id == state.selectedModelId)
            .firstOrNull
            ?.name ??
        activeEngine.displayName;
    final quotaBadge = state.compactQuotaBadgeLabel;
    final fleetHost =
        activeHost != null ? state.fleetMachineForHost(activeHost) : null;
    final onlineRelayCount = state.relayMachines.length;
    final topPad = Platform.isMacOS ? 30.0 : 12.0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Thin 1pt visual divider with generous 5px drag handle (`split-views.md`)
        MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragUpdate: (d) {
              setState(() {
                _userResized = true;
                _width = (_width - d.delta.dx).clamp(270.0, 760.0);
              });
            },
            child: SizedBox(
              width: 5,
              child: Center(
                child: Container(
                  width: 0.75,
                  color: T3Colors.border(context),
                ),
              ),
            ),
          ),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          width: _width,
          color: T3Colors.sidebar(context),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(10, topPad, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(2.5),
                        decoration: BoxDecoration(
                          color: T3Colors.elevated(context),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Row(
                          children: [
                            _tabButton(
                              context,
                              tab: _RightStudioTab.context,
                              icon: CupertinoIcons.sidebar_right,
                              label: 'Ngữ cảnh',
                            ),
                            _tabButton(
                              context,
                              tab: _RightStudioTab.browser,
                              icon: CupertinoIcons.globe,
                              label: 'Trình duyệt',
                            ),
                            _tabButton(
                              context,
                              tab: _RightStudioTab.memory,
                              icon: CupertinoIcons.layers_alt_fill,
                              label: 'Bộ nhớ',
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Ẩn bảng bên phải',
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 28, minHeight: 28),
                      padding: EdgeInsets.zero,
                      onPressed: onClose,
                      icon: Icon(
                        CupertinoIcons.xmark,
                        size: 14,
                        color: T3Colors.inkMuted(context),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: T3Colors.border(context)),
              Expanded(
                child: switch (_tab) {
                  _RightStudioTab.browser => BrowserLivePanel(state: state),
                  _RightStudioTab.memory => _SharedMemoryTabView(state: state),
                  _RightStudioTab.context => ListView(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
                      children: [
                        // 1. Active Machine & Collaboration Card
                        _InspectorCard(
                          title: 'MÁY CHỦ & PHỐI HỢP',
                          trailing: _MiniLinkButton(
                            label: 'Quyền máy',
                            onTap: onOpenSettings,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                      Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: T3Colors.elevated(context),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Icon(
                              iconForAgentOs(activeHost?.osLabel ?? ''),
                              size: 16,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  activeHost?.name ?? 'Chưa chọn máy',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: T3Colors.ink(context),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Icon(
                                      state.isConnected
                                          ? CupertinoIcons.checkmark_circle_fill
                                          : CupertinoIcons.wifi_exclamationmark,
                                      size: 11.5,
                                      color: state.isConnected
                                          ? T3Colors.greenOf(context)
                                          : T3Colors.amberOf(context),
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        state.isConnected
                                            ? 'Đang kết nối${onlineRelayCount > 0 ? ' · $onlineRelayCount Relay' : ''}'
                                            : 'Chưa kết nối',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: state.isConnected
                                              ? T3Colors.greenOf(context)
                                              : T3Colors.amberOf(context),
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (fleetHost != null) ...[
                        const SizedBox(height: 8),
                        MachineCollabBadge(
                          collabMode: fleetHost.collabMode,
                          clusterNames: fleetHost.clusterNames,
                        ),
                      ],
                      if (state.hosts.length > 1) ...[
                        const SizedBox(height: 10),
                        Divider(height: 1, color: T3Colors.border(context)),
                        const SizedBox(height: 8),
                        for (final h in state.hosts.take(4))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: h.id == state.activeHostId
                                  ? null
                                  : () => unawaited(state.switchHost(h.id)),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: h.id == state.activeHostId
                                      ? T3Colors.activeWash(context)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      iconForAgentOs(h.osLabel),
                                      size: 13.5,
                                      color: h.id == state.activeHostId
                                          ? accent
                                          : T3Colors.inkSecondary(context),
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        h.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: h.id == state.activeHostId
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: T3Colors.ink(context),
                                        ),
                                      ),
                                    ),
                                    if (h.id == state.activeHostId)
                                      Icon(
                                        CupertinoIcons.checkmark_alt,
                                        size: 13,
                                        color: accent,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: _CompactActionBtn(
                              icon: CupertinoIcons.arrow_2_circlepath,
                              label: 'Đổi máy',
                              onTap: () => showMachinePickerSheet(
                                context,
                                state: state,
                                accent: accent,
                                onOpenGroupWorkspace: onOpenGroupWorkspace,
                                onOpenSettings: onOpenSettings,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _CompactActionBtn(
                              icon: CupertinoIcons.gear,
                              label: 'Máy chủ',
                              onTap: onOpenSettings,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 2. Model, Engine & Quota Card
                _InspectorCard(
                  title: 'ENGINE & MODEL',
                  trailing: _MiniLinkButton(
                    label: 'Đổi Model',
                    onTap: () => showModelAndQuotaSheet(
                      context,
                      state: state,
                      accent: accent,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: T3Colors.engineBadgeColor(
                                context,
                                activeEngine,
                              ).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              activeEngine.shortLabel,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: T3Colors.engineBadgeColor(
                                  context,
                                  activeEngine,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              activeModel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: T3Colors.ink(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (quotaBadge != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              CupertinoIcons.gauge,
                              size: 13,
                              color: T3Colors.inkSecondary(context),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Hạn mức: $quotaBadge',
                              style: TextStyle(
                                fontSize: 12,
                                fontFeatures: T3Colors.tabularDigits,
                                color: T3Colors.inkSecondary(context),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 3. Git Workspace Card
                _InspectorCard(
                  title: 'DỰ ÁN & GIT',
                  child: activeSession == null
                      ? Text(
                          'Chọn hoặc tạo phiên để xem nhánh Git và file thay đổi.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: T3Colors.inkSecondary(context),
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  CupertinoIcons.folder_fill,
                                  size: 13.5,
                                  color: accent,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    activeSession.projectLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: T3Colors.ink(context),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (git != null && git.isGit) ...[
                              const SizedBox(height: 7),
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: T3Colors.elevated(context),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '⎇ ${git.branch}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontFamily: T3Colors.monoFontFamily,
                                        fontFamilyFallback:
                                            T3Colors.monoFontFallback,
                                        fontWeight: FontWeight.w600,
                                        color: T3Colors.ink(context),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    git.changedCount > 0
                                        ? '${git.changedCount} thay đổi'
                                        : 'Sạch',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontFeatures: T3Colors.tabularDigits,
                                      color: git.changedCount > 0
                                          ? T3Colors.amberOf(context)
                                          : T3Colors.greenOf(context),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              if (git.files.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                for (final f in git.files.take(6))
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 22,
                                          child: Text(
                                            f.status,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontFamily:
                                                  T3Colors.monoFontFamily,
                                              fontFamilyFallback:
                                                  T3Colors.monoFontFallback,
                                              fontWeight: FontWeight.w700,
                                              color: f.status == 'M'
                                                  ? T3Colors.amberOf(context)
                                                  : (f.status == '??'
                                                      ? T3Colors.greenOf(
                                                          context,
                                                        )
                                                      : accent),
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            f.path,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontFamily:
                                                  T3Colors.monoFontFamily,
                                              fontFamilyFallback:
                                                  T3Colors.monoFontFallback,
                                              color: T3Colors.inkSecondary(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (git.files.length > 6)
                                  Text(
                                    '+ ${git.files.length - 6} file khác',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: T3Colors.inkMuted(context),
                                    ),
                                  ),
                              ],
                            ] else
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  activeSession.cwd.isNotEmpty
                                      ? activeSession.cwd
                                      : 'Không có kho Git cục bộ',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: T3Colors.inkMuted(context),
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 10),

                // 4. Studio Quick Tools Card
                _InspectorCard(
                  title: 'CÔNG CỤ STUDIO',
                  child: Column(
                    children: [
                      _StudioQuickRow(
                        icon: CupertinoIcons.viewfinder,
                        color: T3Colors.accentSecondary(context),
                        title: 'Freefall · Màn hình & Voice',
                        subtitle: 'Quan sát, chỉ dẫn & điều khiển desktop an toàn',
                        onTap: () => showFreefallControlSheet(
                          context,
                          state: state,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _StudioQuickRow(
                        icon: CupertinoIcons.waveform_circle_fill,
                        color: accent,
                        title: 'Hội thoại giọng nói',
                        subtitle: 'Nói trực tiếp 2 chiều với AI',
                        onTap: () => showVoiceConversationSheet(
                          context,
                          state: state,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _StudioQuickRow(
                        icon: CupertinoIcons.person_3_fill,
                        color: T3Colors.greenOf(context),
                        title: 'Nhóm AI đa máy',
                        subtitle: state.groupRooms.isNotEmpty
                            ? '${state.groupRooms.length} nhóm · Tự hỗ trợ chéo'
                            : 'Phối hợp Mac + Windows',
                        onTap: () {
                          if (onOpenGroupWorkspace != null) {
                            onOpenGroupWorkspace();
                          } else {
                            unawaited(
                              showGroupWarRoomSheet(context, state: state),
                            );
                          }
                        },
                      ),
                      const SizedBox(height: 6),
                      _StudioQuickRow(
                        icon: CupertinoIcons.globe,
                        color: T3Colors.accent(context),
                        title: 'Trình duyệt & Agent Live',
                        subtitle: 'Xem trực tiếp Agent thao tác web',
                        onTap: () => _selectTab(_RightStudioTab.browser),
                      ),
                    ],
                  ),
                ),
              ],
            ),
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tabButton(
    BuildContext context, {
    required _RightStudioTab tab,
    required IconData icon,
    required String label,
  }) {
    final selected = _tab == tab;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: () => _selectTab(tab),
        child: Container(
          height: 26,
          decoration: BoxDecoration(
            color: selected ? T3Colors.surface(context) : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 12,
                color: selected
                    ? T3Colors.accent(context)
                    : T3Colors.inkMuted(context),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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

class _SharedMemoryTabView extends StatefulWidget {
  const _SharedMemoryTabView({required this.state});
  final AgentState state;

  @override
  State<_SharedMemoryTabView> createState() => _SharedMemoryTabViewState();
}

class _SharedMemoryTabViewState extends State<_SharedMemoryTabView> {
  final TextEditingController _queryCtrl = TextEditingController();
  final TextEditingController _topicCtrl = TextEditingController();
  final TextEditingController _factCtrl = TextEditingController();
  List<Map<String, dynamic>> _facts = const [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    _topicCtrl.dispose();
    _factCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final s = widget.state.activeSession;
    await widget.state.refreshSharedMemoryState();
    final facts = await widget.state.client.recallSharedMemoryFacts(
      query: _queryCtrl.text.trim(),
      workspaceCwd: s?.cwd ?? '',
      sessionId: s?.sessionId ?? '',
      limit: 15,
    );
    if (!mounted) return;
    setState(() {
      _facts = facts;
      _loading = false;
    });
  }

  Future<void> _addFact() async {
    final topic = _topicCtrl.text.trim();
    final fact = _factCtrl.text.trim();
    if (fact.isEmpty) return;
    final s = widget.state.activeSession;
    await widget.state.client.saveSharedMemoryFact(
      topic: topic.isEmpty ? 'note' : topic,
      fact: fact,
      workspaceCwd: s?.cwd ?? '',
      sessionId: s?.sessionId ?? '',
    );
    _topicCtrl.clear();
    _factCtrl.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final mem = widget.state.activeMemoryState;
    final capsule = (mem?['capsule'] ?? '').toString().trim();
    final capsuleTok = (mem?['capsule_tokens_est'] as num?)?.toInt() ?? 0;
    final muted = T3Colors.inkMuted(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      children: [
        _InspectorCard(
          title: 'WORKING STATE CAPSULE (~$capsuleTok TOK)',
          trailing: _MiniLinkButton(label: 'Làm mới', onTap: _load),
          child: Text(
            capsule.isNotEmpty
                ? capsule
                : 'Chưa có trạng thái nén cho phiên này. Hệ thống tự động cập nhật sau mỗi lượt Agent.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: capsule.isNotEmpty ? T3Colors.ink(context) : muted,
            ),
          ),
        ),
        const SizedBox(height: 10),
        _InspectorCard(
          title: 'GHIM TRI THỨC CHO MỌI AGENT',
          child: Column(
            children: [
              TextField(
                controller: _topicCtrl,
                style: TextStyle(fontSize: 12, color: T3Colors.ink(context)),
                decoration: InputDecoration(
                  hintText: 'Chủ đề (VD: deploy-rule, api-key-path)',
                  hintStyle: TextStyle(fontSize: 11.5, color: muted),
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  filled: true,
                  fillColor: T3Colors.elevated(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _factCtrl,
                maxLines: 2,
                style: TextStyle(fontSize: 12, color: T3Colors.ink(context)),
                decoration: InputDecoration(
                  hintText: 'Nội dung quy tắc / quyết định muốn cả 4 Agent nhớ…',
                  hintStyle: TextStyle(fontSize: 11.5, color: muted),
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  filled: true,
                  fillColor: T3Colors.elevated(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: _addFact,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: const Text('Lưu vào Bộ nhớ chung',
                      style: TextStyle(fontSize: 11.5)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _InspectorCard(
          title: 'KHO FACTS DÙNG CHUNG (${_facts.length})',
          child: Column(
            children: [
              TextField(
                controller: _queryCtrl,
                onSubmitted: (_) => unawaited(_load()),
                style: TextStyle(fontSize: 12, color: T3Colors.ink(context)),
                decoration: InputDecoration(
                  hintText: 'Tìm nhanh (FTS5)…',
                  hintStyle: TextStyle(fontSize: 11.5, color: muted),
                  prefixIcon: Icon(CupertinoIcons.search, size: 13, color: muted),
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  filled: true,
                  fillColor: T3Colors.elevated(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(10),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  ),
                )
              else if (_facts.isEmpty)
                Text(
                  'Chưa có fact nào trong phạm vi này.',
                  style: TextStyle(fontSize: 11.5, color: muted),
                )
              else
                for (final f in _facts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: T3Colors.elevated(context),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  (f['topic'] ?? 'fact').toString(),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: T3Colors.ink(context),
                                  ),
                                ),
                              ),
                              Text(
                                '${f['author_engine'] ?? 'studio'}',
                                style: TextStyle(fontSize: 10, color: muted),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            (f['fact'] ?? '').toString(),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: T3Colors.inkSecondary(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InspectorCard extends StatelessWidget {
  const _InspectorCard({
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: T3Colors.surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: T3Colors.border(context), width: 0.75),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.55,
                    color: T3Colors.inkMuted(context),
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _MiniLinkButton extends StatelessWidget {
  const _MiniLinkButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: T3Colors.accent(context),
          ),
        ),
      ),
    );
  }
}

class _CompactActionBtn extends StatelessWidget {
  const _CompactActionBtn({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: T3Colors.elevated(context),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 13, color: T3Colors.inkSecondary(context)),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudioQuickRow extends StatelessWidget {
  const _StudioQuickRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        decoration: BoxDecoration(
          color: T3Colors.elevated(context),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 15, color: color),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: T3Colors.ink(context),
                    ),
                  ),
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
            Icon(
              CupertinoIcons.chevron_right,
              size: 12,
              color: T3Colors.inkMuted(context),
            ),
          ],
        ),
      ),
    );
  }
}
