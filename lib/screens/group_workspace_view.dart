import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import '../widgets/machine_picker_sheet.dart';
import '../widgets/t3_theme.dart';
import '../widgets/voice_conversation_sheet.dart';

/// Clean Desktop dialog for creating or editing a Unified AI Group
/// (functions as BOTH a Multi-Machine Group Chat Room and an automatic cross-machine collaboration group).
Future<AgentGroupRoom?> showCreateOrEditGroupDialog(
  BuildContext context, {
  required AgentState state,
  AgentGroupRoom? existingRoom,
}) async {
  unawaited(state.refreshFleetOverview(silent: true));
  final allMachines =
      state.fleetOverview?.machines ?? state.relayMachines;
  final nameCtrl = TextEditingController(text: existingRoom?.name ?? '');
  final selected = Set<String>.from(
    existingRoom != null
        ? existingRoom.memberMachineIds
        : allMachines.where((m) => m.connected).map((m) => m.machineId),
  );
  if (selected.isEmpty && allMachines.isNotEmpty) {
    selected.add(allMachines.first.machineId);
  }
  String leadId = existingRoom?.leadMachineId ??
      (selected.contains('hub')
          ? 'hub'
          : (selected.isNotEmpty ? selected.first : 'hub'));
  String dispatchMode = existingRoom?.dispatchMode ?? 'lead_auto';
  bool saving = false;
  String? errMsg;
  AgentGroupRoom? result;

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final machines = state.fleetOverview?.machines ?? allMachines;
          final selectedMachines = machines
              .where((m) => selected.contains(m.machineId))
              .toList();
          if (selectedMachines.isNotEmpty &&
              !selectedMachines.any((m) => m.machineId == leadId)) {
            leadId = selectedMachines.first.machineId;
          }
          final accent = T3Colors.accent(ctx);

          return AlertDialog(
            backgroundColor: T3Colors.surface(ctx),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            title: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: T3Colors.activeWash(ctx),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    CupertinoIcons.person_3_fill,
                    size: 16,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    existingRoom == null
                        ? 'Tạo Nhóm AI đa máy'
                        : 'Chỉnh sửa Nhóm AI',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: T3Colors.ink(ctx),
                    ),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.24),
                          width: 0.75,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            CupertinoIcons.sparkles,
                            size: 14,
                            color: accent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Các máy trong cùng Nhóm AI sẽ vừa chat phối hợp chung, vừa tự động hỗ trợ biên dịch / ủy quyền chéo cho nhau.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.38,
                                color: T3Colors.ink(ctx),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: nameCtrl,
                      autofocus: true,
                      style: TextStyle(
                        fontSize: 14,
                        color: T3Colors.ink(ctx),
                      ),
                      decoration: InputDecoration(
                        labelText: 'Tên Nhóm (VD: Đội Build Mac + Windows)',
                        filled: true,
                        fillColor: T3Colors.elevated(ctx),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Chế độ điều phối mặc định',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: T3Colors.inkSecondary(ctx),
                      ),
                    ),
                    const SizedBox(height: 6),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: 'lead_auto',
                          label: Text('Trưởng nhóm chia'),
                        ),
                        ButtonSegment(
                          value: 'broadcast',
                          label: Text('Gọi tất cả'),
                        ),
                        ButtonSegment(
                          value: 'mention_only',
                          label: Text('Chỉ @tag'),
                        ),
                      ],
                      selected: {dispatchMode},
                      onSelectionChanged: (s) {
                        if (s.isNotEmpty) {
                          setModalState(() => dispatchMode = s.first);
                        }
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Chọn các máy thành viên (${selected.length} đã chọn)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: T3Colors.inkSecondary(ctx),
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (machines.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Chưa phát hiện máy nào đang kết nối. Vui lòng kết nối Gateway trước.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: T3Colors.inkSecondary(ctx),
                          ),
                        ),
                      )
                    else
                      for (final m in machines) ...[
                        CheckboxListTile(
                          value: selected.contains(m.machineId),
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          tileColor: T3Colors.elevated(ctx),
                          secondary: Icon(
                            iconForAgentOs(m.os),
                            size: 17,
                            color: m.connected
                                ? T3Colors.greenOf(ctx)
                                : T3Colors.inkMuted(ctx),
                          ),
                          title: Text(
                            '${m.name}${m.os.isNotEmpty ? ' (${m.os})' : ''}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: T3Colors.ink(ctx),
                            ),
                          ),
                          subtitle: Text(
                            '${m.connected ? 'Online' : 'Offline'} · ${m.collabModeLabel}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: m.collabMode == 'standalone'
                                  ? T3Colors.amberOf(ctx)
                                  : T3Colors.inkSecondary(ctx),
                            ),
                          ),
                          onChanged: (v) {
                            setModalState(() {
                              if (v == true) {
                                selected.add(m.machineId);
                              } else {
                                selected.remove(m.machineId);
                              }
                            });
                          },
                        ),
                        const SizedBox(height: 6),
                      ],
                    if (selectedMachines.length >= 2) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: leadId,
                        decoration: InputDecoration(
                          labelText: 'Máy Trưởng nhóm (chia việc & tổng hợp)',
                          filled: true,
                          fillColor: T3Colors.elevated(ctx),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        items: selectedMachines
                            .map(
                              (m) => DropdownMenuItem(
                                value: m.machineId,
                                child: Text('${m.name} (${m.os})'),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setModalState(() => leadId = v);
                        },
                      ),
                    ],
                    if (errMsg != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errMsg!,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: T3Colors.redOf(ctx),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Hủy'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: T3Colors.onAccent(ctx),
                ),
                onPressed: saving
                    ? null
                    : () async {
                        final name = nameCtrl.text.trim();
                        if (name.isEmpty) {
                          setModalState(
                            () => errMsg = 'Vui lòng nhập tên Nhóm AI.',
                          );
                          return;
                        }
                        if (selected.isEmpty) {
                          setModalState(
                            () => errMsg = 'Chọn ít nhất 1 máy tham gia Nhóm.',
                          );
                          return;
                        }
                        setModalState(() {
                          saving = true;
                          errMsg = null;
                        });
                        try {
                          if (existingRoom == null) {
                            result = await state.createGroupRoom(
                              name: name,
                              memberMachineIds: selected.toList(),
                              leadMachineId: leadId,
                              dispatchMode: dispatchMode,
                            );
                          } else {
                            result = await state.updateGroupRoom(
                              existingRoom.roomId,
                              name: name,
                              memberMachineIds: selected.toList(),
                              leadMachineId: leadId,
                              dispatchMode: dispatchMode,
                            );
                          }
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        } catch (e) {
                          setModalState(() {
                            saving = false;
                            errMsg = e.toString();
                          });
                        }
                      },
                child: saving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(existingRoom == null ? 'Tạo Nhóm AI' : 'Lưu thay đổi'),
              ),
            ],
          );
        },
      );
    },
  );
  nameCtrl.dispose();
  return result;
}

/// Full-canvas Group AI Workspace (matches `ThreadScreen` seamlessly inside the 3-Pane Studio).
class GroupWorkspaceView extends StatefulWidget {
  const GroupWorkspaceView({
    super.key,
    required this.state,
    this.sendOnEnter = true,
    this.leadingWidget,
    this.inspectorOpen = false,
    this.focusMode = false,
    this.onToggleFocusMode,
    this.onToggleInspector,
    this.onOpenCommandPalette,
    this.onCreateGroup,
    this.onEditActiveGroup,
  });

  final AgentState state;
  final bool sendOnEnter;
  final Widget? leadingWidget;
  final bool inspectorOpen;
  final bool focusMode;
  final VoidCallback? onToggleFocusMode;
  final VoidCallback? onToggleInspector;
  final VoidCallback? onOpenCommandPalette;
  final VoidCallback? onCreateGroup;
  final VoidCallback? onEditActiveGroup;

  @override
  State<GroupWorkspaceView> createState() => _GroupWorkspaceViewState();
}

class _GroupWorkspaceViewState extends State<GroupWorkspaceView> {
  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();

  Timer? _pollTimer;
  bool _sending = false;
  bool _inputFocused = false;
  String? _errorText;
  int _lastMsgCount = 0;

  @override
  void initState() {
    super.initState();
    _inputFocus.addListener(_onFocusChange);
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      final active = widget.state.activeGroupDetail;
      if (active != null && active.room.isRunning) {
        unawaited(widget.state.openGroupRoom(active.room.roomId, silent: true));
      }
    });
  }

  void _onFocusChange() {
    if (_inputFocus.hasFocus != _inputFocused && mounted) {
      setState(() => _inputFocused = _inputFocus.hasFocus);
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _inputFocus.removeListener(_onFocusChange);
    _inputCtrl.dispose();
    _inputFocus.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent + 120,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _insertMention(String token) {
    final cur = _inputCtrl.text;
    final prefix = cur.isEmpty || cur.endsWith(' ') ? '' : ' ';
    final next = '$cur$prefix@$token ';
    _inputCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _inputFocus.requestFocus();
  }

  Future<void> _sendMessage(String roomId, {String? overrideText}) async {
    final text = (overrideText ?? _inputCtrl.text).trim();
    if (text.isEmpty || _sending) return;
    HapticFeedback.lightImpact();
    setState(() {
      _sending = true;
      _errorText = null;
    });
    if (overrideText == null) {
      _inputCtrl.clear();
    }
    try {
      await widget.state.sendGroupMessage(roomId, text);
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  Widget _buildHeader(
    BuildContext context, {
    required AgentState st,
    required AgentGroupRoomDetail? detail,
    required Color accent,
  }) {
    final isMac = Platform.isMacOS;
    final mod = isMac ? '⌘' : 'Ctrl+';
    final room = detail?.room;

    return Container(
      height: T3Colors.compactHeaderHeight,
      padding: EdgeInsets.fromLTRB(
        widget.leadingWidget != null ? 6 : 16,
        0,
        10,
        0,
      ),
      decoration: BoxDecoration(
        color: T3Colors.canvas(context),
        border: Border(
          bottom: BorderSide(color: T3Colors.border(context), width: 0.75),
        ),
      ),
      child: Row(
        children: [
          if (widget.leadingWidget != null) ...[
            widget.leadingWidget!,
            const SizedBox(width: 2),
          ],
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: T3Colors.activeWash(context),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              CupertinoIcons.person_3_fill,
              size: 13.5,
              color: accent,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: room != null
                  ? '${detail!.members.length} máy · ${room.dispatchModeLabel}'
                  : 'Chọn một Nhóm AI bên trái hoặc tạo Nhóm mới',
              waitDuration: const Duration(milliseconds: 500),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      room?.name ?? 'Nhóm AI đa máy',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: T3Colors.ink(context),
                      ),
                    ),
                  ),
                  if (room != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: T3Colors.elevated(context),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: T3Colors.border(context),
                          width: 0.7,
                        ),
                      ),
                      child: Text(
                        '${detail!.members.length} máy',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          fontFeatures: T3Colors.tabularDigits,
                          color: T3Colors.inkSecondary(context),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (room != null && room.isRunning) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: T3Colors.redOf(context),
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 28),
                padding: const EdgeInsets.symmetric(horizontal: 9),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
              onPressed: () => unawaited(st.stopGroupRoom(room.roomId)),
              icon: const Icon(CupertinoIcons.stop_fill, size: 11),
              label: const Text('Dừng', style: TextStyle(fontSize: 11.5)),
            ),
            const SizedBox(width: 4),
          ] else if (room != null) ...[
            IconButton(
              tooltip: 'Chỉnh sửa thành viên & cấu hình Nhóm',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              padding: EdgeInsets.zero,
              onPressed: widget.onEditActiveGroup,
              icon: Icon(
                CupertinoIcons.slider_horizontal_3,
                size: 15.5,
                color: T3Colors.inkSecondary(context),
              ),
            ),
          ],
          if (widget.onOpenCommandPalette != null)
            IconButton(
              tooltip: 'Bảng lệnh nhanh ($mod${'K'})',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              padding: EdgeInsets.zero,
              onPressed: widget.onOpenCommandPalette,
              icon: Icon(
                CupertinoIcons.search,
                size: 15.5,
                color: T3Colors.inkSecondary(context),
              ),
            ),
          if (widget.onToggleFocusMode != null)
            IconButton(
              tooltip: widget.focusMode
                  ? 'Thoát chế độ Tập trung ($mod⇧F)'
                  : 'Chế độ Tập trung ($mod⇧F)',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                backgroundColor: widget.focusMode
                    ? T3Colors.activeWash(context)
                    : Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
              onPressed: widget.onToggleFocusMode,
              icon: Icon(
                widget.focusMode
                    ? CupertinoIcons.arrow_down_right_arrow_up_left
                    : CupertinoIcons.arrow_up_left_arrow_down_right,
                size: 14.5,
                color: widget.focusMode
                    ? accent
                    : T3Colors.inkSecondary(context),
              ),
            ),
          if (widget.onToggleInspector != null)
            IconButton(
              tooltip: widget.inspectorOpen
                  ? 'Ẩn Bảng thành viên & Tiến độ ($mod${'I'})'
                  : 'Hiện Bảng thành viên & Tiến độ ($mod${'I'})',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                backgroundColor: widget.inspectorOpen
                    ? T3Colors.activeWash(context)
                    : Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
              onPressed: widget.onToggleInspector,
              icon: Icon(
                CupertinoIcons.sidebar_right,
                size: 15.5,
                color: widget.inspectorOpen
                    ? accent
                    : T3Colors.inkSecondary(context),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMemberStrip(
    BuildContext context,
    AgentGroupRoomDetail detail,
    Color accent,
  ) {
    final latestTaskByMachine = <String, AgentGroupTask>{};
    for (final t in detail.tasks) {
      latestTaskByMachine.putIfAbsent(t.machineId, () => t);
    }

    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: T3Colors.canvas(context),
        border: Border(
          bottom: BorderSide(color: T3Colors.border(context), width: 0.75),
        ),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: [
          _MentionChip(
            icon: CupertinoIcons.speaker_2_fill,
            label: '@all',
            dotColor: accent,
            onTap: () => _insertMention('all'),
          ),
          const SizedBox(width: 6),
          for (final m in detail.members) ...[
            Builder(
              builder: (ctx) {
                final task = latestTaskByMachine[m.machineId];
                final isRunning = task?.status == 'running';
                final isLead = m.machineId == detail.room.leadMachineId;
                final dotColor = !m.connected
                    ? T3Colors.inkMuted(ctx)
                    : (isRunning
                        ? T3Colors.amberOf(ctx)
                        : T3Colors.greenOf(ctx));
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _MentionChip(
                    icon: iconForAgentOs(m.os),
                    label:
                        '${isLead ? '★ ' : ''}${m.name}${isRunning ? ' · Đang chạy' : ''}',
                    dotColor: dotColor,
                    spinning: isRunning,
                    onTap: () => _insertMention(m.machineId),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNoGroupSelected(
    BuildContext context,
    AgentState st,
    Color accent,
  ) {
    final hasRooms = st.groupRooms.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 48, 28, 28),
      children: [
        Center(
          child: Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [accent, accent.withValues(alpha: 0.72)],
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.25),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Icon(
              CupertinoIcons.person_3_fill,
              size: 25,
              color: T3Colors.onAccent(context),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          hasRooms
              ? 'Chọn một Nhóm AI để bắt đầu làm việc'
              : 'Nhóm AI đa máy & Hỗ trợ biên dịch tự động',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.45,
            color: T3Colors.ink(context),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Mỗi máy Mac / Windows là 1 AI Agent độc lập. Gom chúng vào 1 Nhóm AI để vừa giao việc song song trong khung chat chung, vừa tự động hỗ trợ biên dịch & chạy lệnh chéo cho nhau.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.5,
            color: T3Colors.inkSecondary(context),
          ),
        ),
        const SizedBox(height: 24),
        Center(
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: T3Colors.onAccent(context),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: widget.onCreateGroup,
                icon: const Icon(CupertinoIcons.plus, size: 16),
                label: const Text(
                  'Tạo Nhóm AI mới',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: T3Colors.ink(context),
                  side: BorderSide(color: T3Colors.border(context)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () =>
                    showVoiceConversationSheet(context, state: st),
                icon: const Icon(CupertinoIcons.waveform, size: 16),
                label: const Text('Hội thoại giọng nói'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyRoomStarters(
    BuildContext context,
    AgentGroupRoomDetail detail,
    Color accent,
  ) {
    final starters = <({IconData icon, Color color, String title, String prompt})>[
      (
        icon: CupertinoIcons.hammer_fill,
        color: accent,
        title: 'Phối hợp biên dịch đa nền tảng',
        prompt:
            'Kiểm tra môi trường build trên từng máy trong nhóm (macOS và Windows), sau đó phân công mỗi máy biên dịch phần phù hợp và báo cáo kết quả.',
      ),
      (
        icon: CupertinoIcons.speaker_2_fill,
        color: T3Colors.greenOf(context),
        title: '@all Báo cáo trạng thái máy',
        prompt:
            '@all Kiểm tra ngắn gọn hệ điều hành, CPU/RAM và các công cụ phát triển (Flutter, Python, Git) hiện có trên máy của bạn.',
      ),
      (
        icon: CupertinoIcons.doc_text_search,
        color: T3Colors.amberOf(context),
        title: 'Chia việc rà soát dự án',
        prompt:
            'Phân công các máy trong nhóm cùng kiểm tra mã nguồn, chạy test và tổng hợp danh sách vấn đề cần xử lý.',
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
      children: [
        Text(
          detail.room.name,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: T3Colors.ink(context),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Nhập 1 yêu cầu tổng để máy Trưởng nhóm tự chia việc cho ${detail.members.length} máy, hoặc bấm chip @all / @TênMáy ở trên để chỉ định đích danh.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.48,
            color: T3Colors.inkSecondary(context),
          ),
        ),
        const SizedBox(height: 24),
        for (final s in starters) ...[
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () =>
                unawaited(_sendMessage(detail.room.roomId, overrideText: s.prompt)),
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: T3Colors.surface(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: T3Colors.border(context), width: 0.75),
                boxShadow: T3Colors.quietShadow(context),
              ),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: s.color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(s.icon, size: 16, color: s.color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.title,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: T3Colors.ink(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.prompt,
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
                  Icon(
                    CupertinoIcons.arrow_up_circle_fill,
                    size: 20,
                    color: accent,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildComposer(
    BuildContext context,
    AgentState st,
    AgentGroupRoomDetail detail,
    Color accent,
  ) {
    final room = detail.room;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: T3Colors.liquidGlass(
        context,
        borderRadius: BorderRadius.circular(14),
        padding: EdgeInsets.zero,
        borderColor: _inputFocused
            ? accent.withValues(alpha: 0.52)
            : (room.isRunning ? accent.withValues(alpha: 0.34) : null),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (room.isRunning) ...[
              if (!reduceMotion)
                SizedBox(
                  height: 2,
                  child: LinearProgressIndicator(
                    backgroundColor: accent.withValues(alpha: 0.12),
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                ),
              Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.08),
                  border: Border(
                    bottom: BorderSide(
                      color: accent.withValues(alpha: 0.16),
                      width: 0.65,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    if (reduceMotion)
                      Icon(CupertinoIcons.sparkles, size: 11.5, color: accent)
                    else
                      SizedBox(
                        width: 10,
                        height: 10,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: accent,
                        ),
                      ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Các máy trong Nhóm AI đang phối hợp xử lý song song…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: T3Colors.ink(context),
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => unawaited(st.stopGroupRoom(room.roomId)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CupertinoIcons.stop_fill,
                              size: 9.5,
                              color: T3Colors.redOf(context),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              'Dừng',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: T3Colors.redOf(context),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Focus(
                    onKeyEvent: (_, event) {
                      if (event is! KeyDownEvent) return KeyEventResult.ignored;
                      final isEnter =
                          event.logicalKey == LogicalKeyboardKey.enter ||
                              event.logicalKey ==
                                  LogicalKeyboardKey.numpadEnter;
                      if (!isEnter) return KeyEventResult.ignored;

                      final pressed =
                          HardwareKeyboard.instance.logicalKeysPressed;
                      final shift =
                          pressed.contains(LogicalKeyboardKey.shiftLeft) ||
                              pressed.contains(LogicalKeyboardKey.shiftRight);
                      final metaOrCtrl =
                          pressed.contains(LogicalKeyboardKey.metaLeft) ||
                              pressed.contains(LogicalKeyboardKey.metaRight) ||
                              pressed.contains(
                                  LogicalKeyboardKey.controlLeft) ||
                              pressed.contains(
                                  LogicalKeyboardKey.controlRight);

                      if (metaOrCtrl || (widget.sendOnEnter && !shift)) {
                        if (!_sending && !room.isRunning) {
                          unawaited(_sendMessage(room.roomId));
                        }
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      controller: _inputCtrl,
                      focusNode: _inputFocus,
                      minLines: 1,
                      maxLines: 5,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: T3Colors.ink(context),
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 5,
                        ),
                        hintText:
                            'Giao việc cho Nhóm "${room.name}" (@all hoặc @tên_máy)…',
                        hintStyle: TextStyle(
                          fontSize: 13.5,
                          color: T3Colors.inkMuted(context),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _insertMention('all'),
                        child: Container(
                          height: 30,
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          decoration: BoxDecoration(
                            color: T3Colors.elevated(context),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '@all',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          '${detail.members.length} máy · ${room.dispatchModeLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: T3Colors.inkSecondary(context),
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (room.isRunning)
                        SizedBox(
                          width: 30,
                          height: 30,
                          child: IconButton.filled(
                            padding: EdgeInsets.zero,
                            style: IconButton.styleFrom(
                              backgroundColor: T3Colors.redOf(context),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            tooltip: 'Dừng nhóm',
                            onPressed: () =>
                                unawaited(st.stopGroupRoom(room.roomId)),
                            icon:
                                const Icon(CupertinoIcons.stop_fill, size: 12.5),
                          ),
                        )
                      else
                        Material(
                          color: accent,
                          borderRadius: BorderRadius.circular(9),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: _sending
                                ? null
                                : () => unawaited(_sendMessage(room.roomId)),
                            child: SizedBox(
                              width: 30,
                              height: 30,
                              child: _sending
                                  ? const Padding(
                                      padding: EdgeInsets.all(7),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Icon(
                                      CupertinoIcons.arrow_up,
                                      size: 15,
                                      color: T3Colors.onAccent(context),
                                    ),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final detail = st.activeGroupDetail;
        final accent = T3Colors.accent(context);

        if (detail != null && detail.messages.length != _lastMsgCount) {
          _lastMsgCount = detail.messages.length;
          _scrollToBottom();
        }

        return Scaffold(
          backgroundColor: T3Colors.canvas(context),
          body: Column(
            children: [
              _buildHeader(context, st: st, detail: detail, accent: accent),
              if (detail != null) _buildMemberStrip(context, detail, accent),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: T3Colors.chatContentMaxWidth,
                    ),
                    child: detail == null
                        ? _buildNoGroupSelected(context, st, accent)
                        : (detail.messages.isEmpty
                            ? _buildEmptyRoomStarters(context, detail, accent)
                            : ListView.separated(
                                controller: _scrollCtrl,
                                padding:
                                    const EdgeInsets.fromLTRB(20, 14, 20, 18),
                                itemCount: detail.messages.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 12),
                                itemBuilder: (ctx, idx) => _GroupMessageBubble(
                                  msg: detail.messages[idx],
                                  accent: accent,
                                ),
                              )),
                  ),
                ),
              ),
              if (_errorText != null)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: T3Colors.chatContentMaxWidth,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
                      child: Text(
                        _errorText!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: T3Colors.redOf(context),
                        ),
                      ),
                    ),
                  ),
                ),
              if (detail != null)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: T3Colors.chatContentMaxWidth,
                    ),
                    child: _buildComposer(context, st, detail, accent),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MentionChip extends StatelessWidget {
  const _MentionChip({
    required this.icon,
    required this.label,
    required this.dotColor,
    required this.onTap,
    this.spinning = false,
  });

  final IconData icon;
  final String label;
  final Color dotColor;
  final VoidCallback onTap;
  final bool spinning;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: T3Colors.elevated(context),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: T3Colors.border(context), width: 0.75),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (spinning)
              SizedBox(
                width: 10,
                height: 10,
                child: CircularProgressIndicator(
                  strokeWidth: 1.6,
                  color: dotColor,
                ),
              )
            else
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dotColor,
                ),
              ),
            const SizedBox(width: 6),
            Icon(icon, size: 12, color: T3Colors.inkSecondary(context)),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: T3Colors.ink(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupMessageBubble extends StatefulWidget {
  const _GroupMessageBubble({required this.msg, required this.accent});

  final AgentGroupMessage msg;
  final Color accent;

  @override
  State<_GroupMessageBubble> createState() => _GroupMessageBubbleState();
}

class _GroupMessageBubbleState extends State<_GroupMessageBubble> {
  bool _copied = false;

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.selectionClick();
    setState(() => _copied = true);
    Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.msg;
    if (msg.senderRole == 'system') {
      return Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: T3Colors.elevated(context),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            msg.content,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: T3Colors.inkSecondary(context),
            ),
          ),
        ),
      );
    }

    final isUser = msg.senderRole == 'user';
    final isLead = msg.senderRole == 'lead';

    if (isUser) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final maxW = (constraints.maxWidth * 0.72).clamp(280.0, 600.0);
          return Align(
            alignment: Alignment.centerRight,
            child: Container(
              constraints: BoxConstraints(maxWidth: maxW),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              decoration: BoxDecoration(
                color: T3Colors.userBubble(context),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(5),
                ),
                border: Border.all(
                  color: T3Colors.userBubbleBorder(context),
                  width: 0.75,
                ),
              ),
              child: SelectableText(
                msg.content,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.5,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
          );
        },
      );
    }

    final badgeColor =
        isLead ? T3Colors.greenOf(context) : widget.accent;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: T3Colors.surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isLead
              ? badgeColor.withValues(alpha: 0.35)
              : T3Colors.border(context),
          width: 0.85,
        ),
        boxShadow: T3Colors.quietShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      iconForAgentOs(msg.senderOs),
                      size: 12.5,
                      color: badgeColor,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${msg.senderName}${msg.senderOs.isNotEmpty ? ' · ${msg.senderOs}' : ''}${isLead ? ' · ★ Trưởng nhóm' : ''}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: badgeColor,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => _copy(msg.content),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _copied
                            ? CupertinoIcons.checkmark_alt
                            : CupertinoIcons.doc_on_doc,
                        size: 12.5,
                        color: _copied
                            ? T3Colors.greenOf(context)
                            : T3Colors.inkMuted(context),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _copied ? 'Đã chép' : 'Sao chép',
                        style: TextStyle(
                          fontSize: 11,
                          color: _copied
                              ? T3Colors.greenOf(context)
                              : T3Colors.inkMuted(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          MarkdownBody(
            data: msg.content,
            selectable: true,
            builders: {'pre': _GroupCodeBlockBuilder()},
            styleSheet:
                MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
              p: TextStyle(
                fontSize: 14,
                height: 1.58,
                color: T3Colors.ink(context),
              ),
              code: TextStyle(
                fontFamily: T3Colors.monoFontFamily,
                fontFamilyFallback: T3Colors.monoFontFallback,
                fontSize: 12.8,
                color: T3Colors.ink(context),
                backgroundColor: T3Colors.codeBg(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupCodeBlockBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    var language = '';
    var code = element.textContent;
    if (element.children != null && element.children!.isNotEmpty) {
      final first = element.children!.first;
      if (first is md.Element && first.tag == 'code') {
        final cls = first.attributes['class'] ?? '';
        if (cls.startsWith('language-')) {
          language = cls.substring('language-'.length).trim();
        }
        code = first.textContent;
      }
    }
    if (code.endsWith('\n')) {
      code = code.substring(0, code.length - 1);
    }
    return _GroupCodeCard(code: code, language: language);
  }
}

class _GroupCodeCard extends StatefulWidget {
  const _GroupCodeCard({required this.code, required this.language});

  final String code;
  final String language;

  @override
  State<_GroupCodeCard> createState() => _GroupCodeCardState();
}

class _GroupCodeCardState extends State<_GroupCodeCard> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: T3Colors.codeBg(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: T3Colors.border(context), width: 0.75),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
            color: T3Colors.codeHeaderBg(context),
            child: Row(
              children: [
                Text(
                  widget.language.isEmpty ? 'code' : widget.language,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: T3Colors.monoFontFamily,
                    fontFamilyFallback: T3Colors.monoFontFallback,
                    fontWeight: FontWeight.w600,
                    color: T3Colors.inkSecondary(context),
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: widget.code));
                    setState(() => _copied = true);
                    Timer(const Duration(milliseconds: 1400), () {
                      if (mounted) setState(() => _copied = false);
                    });
                  },
                  child: Text(
                    _copied ? '✓ Đã chép' : 'Sao chép',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: _copied
                          ? T3Colors.greenOf(context)
                          : T3Colors.inkSecondary(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(11),
            child: SelectableText(
              widget.code,
              style: TextStyle(
                fontFamily: T3Colors.monoFontFamily,
                fontFamilyFallback: T3Colors.monoFontFallback,
                fontSize: 12.5,
                height: 1.5,
                color: T3Colors.ink(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
