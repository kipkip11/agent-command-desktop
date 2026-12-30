import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/desktop_preferences.dart';
import '../services/agent_state.dart';
import 'account_auth_sheet.dart';
import 'fleet_clusters_sheet.dart';
import 'freefall_control_sheet.dart';
import 'group_war_room_sheet.dart';
import 'machine_picker_sheet.dart';
import 'model_quota_sheet.dart';
import 't3_theme.dart';
import 'voice_conversation_sheet.dart';

/// Shows the Sequoia Glass Command Palette (`⌘K` / `Ctrl+K`) for instant navigation
/// across sessions, machines, Group War Room, Voice Conversation, and quick actions.
Future<void> showDesktopCommandPalette(
  BuildContext context, {
  required AgentState state,
  required DesktopPreferences prefs,
  required VoidCallback onNewThread,
  required VoidCallback onOpenSettings,
  required VoidCallback onSelectSessionView,
  VoidCallback? onOpenGroupWorkspace,
  VoidCallback? onOpenAgentsAndGroups,
  VoidCallback? onOpenStudioVault,
  VoidCallback? onOpenLinks,
  VoidCallback? onOpenSchedules,
}) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (dialogCtx) => _DesktopCommandPaletteDialog(
      state: state,
      prefs: prefs,
      hostContext: context,
      onNewThread: onNewThread,
      onOpenSettings: onOpenSettings,
      onSelectSessionView: onSelectSessionView,
      onOpenGroupWorkspace: onOpenGroupWorkspace,
      onOpenAgentsAndGroups: onOpenAgentsAndGroups,
      onOpenStudioVault: onOpenStudioVault,
      onOpenLinks: onOpenLinks,
      onOpenSchedules: onOpenSchedules,
    ),
  );
}

class _PaletteAction {
  const _PaletteAction({
    required this.section,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onRun,
    this.shortcut,
    this.accentColor,
  });

  final String section;
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onRun;
  final String? shortcut;
  final Color? accentColor;
}

class _DesktopCommandPaletteDialog extends StatefulWidget {
  const _DesktopCommandPaletteDialog({
    required this.state,
    required this.prefs,
    required this.hostContext,
    required this.onNewThread,
    required this.onOpenSettings,
    required this.onSelectSessionView,
    this.onOpenGroupWorkspace,
    this.onOpenAgentsAndGroups,
    this.onOpenStudioVault,
    this.onOpenLinks,
    this.onOpenSchedules,
  });

  final AgentState state;
  final DesktopPreferences prefs;
  final BuildContext hostContext;
  final VoidCallback onNewThread;
  final VoidCallback onOpenSettings;
  final VoidCallback onSelectSessionView;
  final VoidCallback? onOpenGroupWorkspace;
  final VoidCallback? onOpenAgentsAndGroups;
  final VoidCallback? onOpenStudioVault;
  final VoidCallback? onOpenLinks;
  final VoidCallback? onOpenSchedules;

  @override
  State<_DesktopCommandPaletteDialog> createState() =>
      _DesktopCommandPaletteDialogState();
}

class _DesktopCommandPaletteDialogState
    extends State<_DesktopCommandPaletteDialog> {
  final TextEditingController _queryCtrl = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();

  String _query = '';
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inputFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    _inputFocus.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  List<_PaletteAction> _buildItems(BuildContext context) {
    final st = widget.state;
    final prefs = widget.prefs;
    final hostCtx = widget.hostContext;
    final mod = Platform.isMacOS ? '⌘' : 'Ctrl+';
    final accent = T3Colors.accent(context);
    final q = _query.trim().toLowerCase();

    final items = <_PaletteAction>[
      _PaletteAction(
        section: 'LỆNH NHANH',
        title: 'Tạo phiên làm việc mới',
        subtitle: 'Mở hội thoại AI mới trên ${st.activeHost?.name ?? 'máy hiện tại'}',
        icon: CupertinoIcons.square_pencil,
        shortcut: '${mod}N',
        accentColor: accent,
        onRun: widget.onNewThread,
      ),
      _PaletteAction(
        section: 'LỆNH NHANH',
        title: 'Mở Freefall (Điều khiển màn hình & Giọng nói)',
        subtitle: 'Chụp màn hình trực tiếp, chế độ Dry-run / Guide / Drive & nút Dừng khẩn cấp',
        icon: CupertinoIcons.viewfinder,
        accentColor: accent,
        onRun: () => showFreefallControlSheet(hostCtx, state: st),
      ),
      _PaletteAction(
        section: 'LỆNH NHANH',
        title: 'Hội thoại giọng nói với AI Agent',
        subtitle: 'Nói chuyện trực tiếp 2 chiều, tự động nhận diện giọng nói',
        icon: CupertinoIcons.waveform_circle_fill,
        accentColor: accent,
        onRun: () => showVoiceConversationSheet(hostCtx, state: st),
      ),
      _PaletteAction(
        section: 'LỆNH NHANH',
        title: 'Mở Nhóm AI đa máy',
        subtitle: 'Giao việc nhiều máy Mac & Windows phối hợp trong màn hình chính',
        icon: CupertinoIcons.person_3_fill,
        accentColor: accent,
        onRun: () {
          if (widget.onOpenGroupWorkspace != null) {
            widget.onOpenGroupWorkspace!();
          } else {
            unawaited(showGroupWarRoomSheet(hostCtx, state: st));
          }
        },
      ),
      if (widget.onOpenAgentsAndGroups != null)
        _PaletteAction(
          section: 'LỆNH NHANH',
          title: 'Mở Agent & Group (Điều phối Đa Agent)',
          subtitle: 'Tạo Job Agent theo chuyên môn & ghép Nhóm Multi-Agent',
          icon: CupertinoIcons.person_2_square_stack_fill,
          accentColor: accent,
          onRun: widget.onOpenAgentsAndGroups!,
        ),
      if (widget.onOpenStudioVault != null)
        _PaletteAction(
          section: 'LỆNH NHANH',
          title: 'Mở Kho Studio (Skills · Plugins · Kho Repo)',
          subtitle: 'Quản lý kho tài nguyên dùng chung cho cả 4 Agent Engine',
          icon: CupertinoIcons.layers_alt_fill,
          onRun: widget.onOpenStudioVault!,
        ),
      if (widget.onOpenLinks != null)
        _PaletteAction(
          section: 'LỆNH NHANH',
          title: 'Mở Link (Kết nối Hợp nhất)',
          subtitle: 'Xem & quản lý kênh kết nối của HQ Agent, Hermes và MCP',
          icon: CupertinoIcons.link_circle_fill,
          onRun: widget.onOpenLinks!,
        ),
      if (widget.onOpenSchedules != null)
        _PaletteAction(
          section: 'LỆNH NHANH',
          title: 'Mở Lịch trình (Routines tự động)',
          subtitle: 'Quản lý tác vụ định kỳ trên Hermes Cron và HQ Scheduler',
          icon: CupertinoIcons.clock_fill,
          onRun: widget.onOpenSchedules!,
        ),
      _PaletteAction(
        section: 'LỆNH NHANH',
        title: 'Quyền phối hợp & Nhật ký (Fleet)',
        subtitle: 'Chỉnh Độc lập / Theo nhóm / Toàn bộ và xem lịch sử ủy quyền',
        icon: CupertinoIcons.shield_lefthalf_fill,
        onRun: () => showFleetClustersSheet(hostCtx, state: st),
      ),
      _PaletteAction(
        section: 'LỆNH NHANH',
        title: 'Chọn Model, Engine & Xem Quota',
        subtitle: 'Chuyển đổi giữa Antigravity, Hermes và kiểm tra hạn mức',
        icon: CupertinoIcons.sparkles,
        onRun: () => showModelAndQuotaSheet(hostCtx, state: st, accent: accent),
      ),
      _PaletteAction(
        section: 'LỆNH NHANH',
        title: prefs.inspectorVisible
            ? 'Ẩn Bảng ngữ cảnh (Inspector)'
            : 'Hiện Bảng ngữ cảnh (Inspector)',
        subtitle: 'Đóng hoặc mở cột phải hiển thị Máy chủ, Git & Quota',
        icon: CupertinoIcons.sidebar_right,
        shortcut: '${mod}I',
        onRun: () => unawaited(prefs.toggleInspector()),
      ),
      _PaletteAction(
        section: 'LỆNH NHANH',
        title: T3Colors.isDark(context)
            ? 'Chuyển sang giao diện Sáng'
            : 'Chuyển sang giao diện Tối',
        subtitle: 'Đổi chế độ hiển thị Sáng / Tối ngay lập tức',
        icon: T3Colors.isDark(context)
            ? CupertinoIcons.sun_max_fill
            : CupertinoIcons.moon_fill,
        onRun: () => unawaited(
          prefs.setThemeMode(
            T3Colors.isDark(context) ? ThemeMode.light : ThemeMode.dark,
          ),
        ),
      ),
      _PaletteAction(
        section: 'LỆNH NHANH',
        title: 'Đồng bộ tất cả Engine & Phiên',
        subtitle: 'Cập nhật danh sách phiên, máy và trạng thái mới nhất',
        icon: CupertinoIcons.refresh,
        shortcut: '${mod}R',
        onRun: () => unawaited(st.syncAllEngines()),
      ),
      _PaletteAction(
        section: 'LỆNH NHANH',
        title: 'Tài khoản User & Đồng bộ đa thiết bị',
        subtitle: st.isUserLoggedIn
            ? 'Đang đăng nhập @${st.currentUser!.username}'
            : 'Đăng nhập hoặc tạo tài khoản User đồng bộ iPhone / Mac / PC',
        icon: CupertinoIcons.person_crop_circle,
        onRun: () => showAccountAuthSheet(hostCtx, state: st),
      ),
      _PaletteAction(
        section: 'LỆNH NHANH',
        title: 'Máy chủ & Cài đặt Desktop',
        subtitle: 'Quản lý danh sách Gateway, ghép nối và tùy chỉnh phím tắt',
        icon: CupertinoIcons.slider_horizontal_3,
        shortcut: '$mod,',
        onRun: widget.onOpenSettings,
      ),
    ];

    for (final h in st.hosts) {
      final isActive = h.id == st.activeHostId;
      items.add(
        _PaletteAction(
          section: 'MÁY CHỦ & RELAY',
          title: h.osLabel.isNotEmpty ? '${h.name} (${h.osLabel})' : h.name,
          subtitle: isActive ? 'Đang chọn · ${h.url}' : h.url,
          icon: iconForAgentOs(h.osLabel),
          accentColor: isActive ? T3Colors.greenOf(context) : null,
          onRun: () => unawaited(st.switchHost(h.id)),
        ),
      );
    }

    for (final s in st.sessions.take(16)) {
      items.add(
        _PaletteAction(
          section: 'PHIÊN GẦN ĐÂY',
          title: s.title,
          subtitle: '${s.projectLabel} · ${s.engine.displayName}',
          icon: s.status == 'running'
              ? CupertinoIcons.bolt_fill
              : CupertinoIcons.chat_bubble_text,
          accentColor: s.status == 'running' ? T3Colors.amberOf(context) : null,
          onRun: () {
            widget.onSelectSessionView();
            unawaited(st.openSession(s));
          },
        ),
      );
    }

    if (q.isEmpty) return items;
    return items.where((item) {
      return item.title.toLowerCase().contains(q) ||
          item.subtitle.toLowerCase().contains(q) ||
          item.section.toLowerCase().contains(q);
    }).toList();
  }

  void _execute(_PaletteAction action) {
    Navigator.of(context).pop();
    action.onRun();
  }

  @override
  Widget build(BuildContext context) {
    final items = _buildItems(context);
    final safeIdx =
        items.isEmpty ? 0 : _selectedIndex.clamp(0, items.length - 1);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      alignment: const Alignment(0, -0.35),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 500),
        child: Focus(
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.escape) {
              Navigator.of(context).pop();
              return KeyEventResult.handled;
            }
            if (items.isEmpty) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
              setState(() => _selectedIndex = (safeIdx + 1) % items.length);
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
              setState(
                () => _selectedIndex =
                    (safeIdx - 1 + items.length) % items.length,
              );
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter) {
              _execute(items[safeIdx]);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: T3Colors.liquidGlass(
            context,
            borderRadius: BorderRadius.circular(20),
            blurSigma: 22,
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.search,
                          size: 18,
                          color: T3Colors.accent(context),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _queryCtrl,
                            focusNode: _inputFocus,
                            onChanged: (v) => setState(() {
                              _query = v;
                              _selectedIndex = 0;
                            }),
                            style: TextStyle(
                              fontSize: 15,
                              color: T3Colors.ink(context),
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              hintText:
                                  'Tìm lệnh nhanh, chuyển máy, mở phiên hoặc War Room…',
                              hintStyle: TextStyle(
                                fontSize: 14.5,
                                color: T3Colors.inkMuted(context),
                              ),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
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
                            'ESC',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: T3Colors.inkMuted(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: T3Colors.border(context)),
                  Flexible(
                    child: items.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(28),
                            child: Text(
                              'Không tìm thấy lệnh hoặc phiên khớp "$_query"',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: T3Colors.inkSecondary(context),
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _scrollCtrl,
                            shrinkWrap: true,
                            padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                            itemCount: items.length,
                            itemBuilder: (_, idx) {
                              final item = items[idx];
                              final showHeader = idx == 0 ||
                                  items[idx - 1].section != item.section;
                              final isSelected = idx == safeIdx;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (showHeader)
                                    Padding(
                                      padding: EdgeInsets.fromLTRB(
                                        10,
                                        idx == 0 ? 2 : 10,
                                        10,
                                        4,
                                      ),
                                      child: Text(
                                        item.section,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.6,
                                          color: T3Colors.inkMuted(context),
                                        ),
                                      ),
                                    ),
                                  MouseRegion(
                                    onEnter: (_) =>
                                        setState(() => _selectedIndex = idx),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () => _execute(item),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 9,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? T3Colors.activeWash(context)
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 30,
                                              height: 30,
                                              decoration: BoxDecoration(
                                                color: (item.accentColor ??
                                                        T3Colors.inkSecondary(
                                                          context,
                                                        ))
                                                    .withValues(alpha: 0.12),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Icon(
                                                item.icon,
                                                size: 15,
                                                color: item.accentColor ??
                                                    T3Colors.ink(context),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    item.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color:
                                                          T3Colors.ink(context),
                                                    ),
                                                  ),
                                                  Text(
                                                    item.subtitle,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color:
                                                          T3Colors.inkSecondary(
                                                        context,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (item.shortcut != null)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      T3Colors.elevated(context),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color:
                                                        T3Colors.border(context),
                                                    width: 0.75,
                                                  ),
                                                ),
                                                child: Text(
                                                  item.shortcut!,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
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
                                ],
                              );
                            },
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
