import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import 'machine_picker_sheet.dart';
import 't3_theme.dart';

/// Opens the Multi-Machine AI Group War Room sheet (iOS & Desktop).
Future<void> showGroupWarRoomSheet(
  BuildContext context, {
  required AgentState state,
  String? initialRoomId,
  AgentMachineCluster? createFromCluster,
}) async {
  unawaited(state.refreshFleetOverview(silent: true));
  unawaited(state.refreshGroupRooms());
  if (initialRoomId != null && initialRoomId.isNotEmpty) {
    unawaited(state.openGroupRoom(initialRoomId));
  } else {
    state.clearActiveGroupRoom();
  }

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: T3Colors.canvas(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetCtx) {
      return FractionallySizedBox(
        heightFactor: 0.92,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: GroupWarRoomSheet(
              state: state,
              createFromCluster: createFromCluster,
            ),
          ),
        ),
      );
    },
  );
}

class GroupWarRoomSheet extends StatefulWidget {
  const GroupWarRoomSheet({
    super.key,
    required this.state,
    this.createFromCluster,
  });

  final AgentState state;
  final AgentMachineCluster? createFromCluster;

  @override
  State<GroupWarRoomSheet> createState() => _GroupWarRoomSheetState();
}

class _GroupWarRoomSheetState extends State<GroupWarRoomSheet> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  Timer? _pollTimer;
  bool _sending = false;
  String? _errorText;
  int _lastMsgCount = 0;

  @override
  void initState() {
    super.initState();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      final active = widget.state.activeGroupDetail;
      if (active != null && active.room.isRunning) {
        unawaited(widget.state.openGroupRoom(active.room.roomId, silent: true));
      }
    });
    if (widget.createFromCluster != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_openCreateRoomDialog(fromCluster: widget.createFromCluster));
        }
      });
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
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
  }

  Future<void> _sendMessage(String roomId) async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    HapticFeedback.lightImpact();
    setState(() {
      _sending = true;
      _errorText = null;
    });
    _inputCtrl.clear();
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

  Future<void> _openCreateRoomDialog({AgentMachineCluster? fromCluster}) async {
    final allMachines =
        widget.state.fleetOverview?.machines ?? widget.state.relayMachines;
    final nameCtrl = TextEditingController(
      text: fromCluster != null ? 'Group ${fromCluster.name}' : '',
    );
    final selected = Set<String>.from(
      fromCluster != null
          ? fromCluster.memberMachineIds
          : allMachines.where((m) => m.connected).map((m) => m.machineId),
    );
    String leadId = selected.contains('hub')
        ? 'hub'
        : (selected.isNotEmpty ? selected.first : 'hub');
    String dispatchMode = 'lead_auto';
    bool saving = false;
    String? errMsg;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: T3Colors.surface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final selectedMachines = allMachines
                .where((m) => selected.contains(m.machineId))
                .toList();
            if (selectedMachines.isNotEmpty &&
                !selectedMachines.any((m) => m.machineId == leadId)) {
              leadId = selectedMachines.first.machineId;
            }
            return Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                6,
                18,
                MediaQuery.viewInsetsOf(ctx).bottom + 18,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          TextButton(
                            onPressed:
                                saving ? null : () => Navigator.of(ctx).pop(),
                            child: const Text('Hủy'),
                          ),
                          Expanded(
                            child: Text(
                              'Tạo Phòng Nhóm AI',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: T3Colors.ink(ctx),
                              ),
                            ),
                          ),
                          FilledButton(
                            onPressed: saving
                                ? null
                                : () async {
                                    final name = nameCtrl.text.trim();
                                    if (name.isEmpty) {
                                      setModalState(() =>
                                          errMsg = 'Vui lòng nhập tên Group.');
                                      return;
                                    }
                                    if (selected.isEmpty) {
                                      setModalState(() => errMsg =
                                          'Chọn ít nhất 1 máy tham gia Group.');
                                      return;
                                    }
                                    setModalState(() {
                                      saving = true;
                                      errMsg = null;
                                    });
                                    try {
                                      await widget.state.createGroupRoom(
                                        name: name,
                                        memberMachineIds: selected.toList(),
                                        leadMachineId: leadId,
                                        clusterId:
                                            fromCluster?.clusterId ?? '',
                                        dispatchMode: dispatchMode,
                                      );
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
                                    ),
                                  )
                                : const Text('Tạo'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Tên Group (VD: Đội Build Mac + Windows)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Chế độ điều phối mặc định',
                        style: TextStyle(
                          fontSize: 13,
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
                        'Chọn các máy thành viên trong Group',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: T3Colors.inkSecondary(ctx),
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final m in allMachines) ...[
                        CheckboxListTile(
                          value: selected.contains(m.machineId),
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          tileColor: T3Colors.elevated(ctx),
                          title: Text(
                            '${m.name} (${m.os.isNotEmpty ? m.os : m.machineId})',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: T3Colors.ink(ctx),
                            ),
                          ),
                          subtitle: Text(
                            '${m.connected ? 'Online' : 'Offline'} · ${m.collabModeLabel}',
                            style: TextStyle(
                              fontSize: 12,
                              color: T3Colors.inkSecondary(ctx),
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
                          decoration: const InputDecoration(
                            labelText: 'Máy Trưởng nhóm (phân tích & tổng kết)',
                            border: OutlineInputBorder(),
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
                        const SizedBox(height: 8),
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
            );
          },
        );
      },
    );
    nameCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final active = st.activeGroupDetail;
        if (active != null && active.messages.length != _lastMsgCount) {
          _lastMsgCount = active.messages.length;
          _scrollToBottom();
        }

        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              MediaQuery.viewInsetsOf(context).bottom + 14,
            ),
            child: active == null
                ? _buildRoomsList(context, st)
                : _buildRoomChat(context, st, active),
          ),
        );
      },
    );
  }

  Widget _buildRoomsList(BuildContext context, AgentState st) {
    final rooms = st.groupRooms;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Phòng Nhóm AI đa máy',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: T3Colors.ink(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Mỗi máy là 1 AI Agent — giao 1 việc, nhiều máy phối hợp xử lý chung',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Đóng'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => _openCreateRoomDialog(),
          icon: const Icon(CupertinoIcons.person_3_fill, size: 18),
          label: const Text('Tạo Group giao việc mới'),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: rooms.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      'Chưa có Group nào.\nTạo Group gồm Mac mini + PC Windows để Trưởng nhóm tự chia việc song song hoặc gọi @all / @TênMáy.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.45,
                        color: T3Colors.inkSecondary(context),
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: rooms.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, idx) {
                    final r = rooms[idx];
                    return Material(
                      color: T3Colors.surface(ctx),
                      borderRadius: BorderRadius.circular(18),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: BorderSide(color: T3Colors.border(ctx), width: 0.75),
                        ),
                        leading: CircleAvatar(
                          backgroundColor: T3Colors.accent(ctx).withValues(alpha: 0.14),
                          child: Icon(
                            CupertinoIcons.person_3_fill,
                            size: 18,
                            color: T3Colors.accent(ctx),
                          ),
                        ),
                        title: Text(
                          r.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: T3Colors.ink(ctx),
                          ),
                        ),
                        subtitle: Text(
                          '${r.memberMachineIds.length} máy · ${r.dispatchModeLabel}${r.isRunning ? ' · Đang chạy…' : ''}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: r.isRunning
                                ? T3Colors.amberOf(ctx)
                                : T3Colors.inkSecondary(ctx),
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Xóa Group ${r.name}',
                              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                              icon: Icon(CupertinoIcons.trash, size: 17, color: T3Colors.redOf(ctx)),
                              onPressed: () => unawaited(st.deleteGroupRoom(r.roomId)),
                            ),
                            Icon(
                              CupertinoIcons.chevron_right,
                              size: 16,
                              color: T3Colors.inkMuted(ctx),
                            ),
                          ],
                        ),
                        onTap: () => unawaited(st.openGroupRoom(r.roomId)),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildRoomChat(
    BuildContext context,
    AgentState st,
    AgentGroupRoomDetail detail,
  ) {
    final room = detail.room;
    final members = detail.members;
    final latestTaskByMachine = <String, AgentGroupTask>{};
    for (final t in detail.tasks) {
      latestTaskByMachine.putIfAbsent(t.machineId, () => t);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top Header with Back button
        Row(
          children: [
            IconButton(
              tooltip: 'Quay lại danh sách Group',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              onPressed: () {
                st.clearActiveGroupRoom();
                unawaited(st.refreshGroupRooms(silent: true));
              },
              icon: Icon(CupertinoIcons.chevron_left, color: T3Colors.ink(context)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    room.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: T3Colors.ink(context),
                    ),
                  ),
                  Text(
                    '${members.length} máy · ${room.dispatchModeLabel}',
                    style: TextStyle(
                      fontSize: 12,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
            if (room.isRunning)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: T3Colors.red,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => unawaited(st.stopGroupRoom(room.roomId)),
                icon: const Icon(CupertinoIcons.stop_fill, size: 14),
                label: const Text('Dừng'),
              )
            else
              IconButton(
                tooltip: 'Làm mới Group',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: () => unawaited(st.openGroupRoom(room.roomId)),
                icon: Icon(CupertinoIcons.refresh, size: 18, color: T3Colors.ink(context)),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Đóng'),
            ),
          ],
        ),

        // Live Member & Task Status Strip (tap any machine chip to @mention!)
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  avatar: const Icon(CupertinoIcons.speaker_2_fill, size: 14),
                  label: const Text('@all', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  onPressed: () => _insertMention('all'),
                ),
              ),
              for (final m in members) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Builder(
                    builder: (ctx) {
                      final task = latestTaskByMachine[m.machineId];
                      final isRunning = task?.status == 'running';
                      final isLead = m.machineId == room.leadMachineId;
                      final dotColor = !m.connected
                          ? T3Colors.inkMuted(ctx)
                          : (isRunning
                              ? T3Colors.amberOf(ctx)
                              : T3Colors.greenOf(ctx));
                      return ActionChip(
                        avatar: Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: dotColor,
                          ),
                        ),
                        label: Text(
                          '${isLead ? '★ ' : ''}${m.name}${isRunning ? ' · Đang chạy' : ''}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        onPressed: () => _insertMention(m.machineId),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Group Shared Timeline
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: T3Colors.border(context), width: 0.75),
            ),
            child: detail.messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Text(
                        'Hãy nhập 1 yêu cầu tổng cho cả Group (Trưởng nhóm sẽ tự chia việc cho từng máy),\nhoặc chạm chip @all / @TênMáy ở trên để giao việc trực tiếp.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: T3Colors.inkSecondary(context),
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    controller: _scrollCtrl,
                    itemCount: detail.messages.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (ctx, idx) => _buildMessageBubble(ctx, detail.messages[idx]),
                  ),
          ),
        ),

        if (_errorText != null) ...[
          const SizedBox(height: 6),
          Text(
            _errorText!,
            style: TextStyle(fontSize: 12, color: T3Colors.redOf(context)),
          ),
        ],

        const SizedBox(height: 10),

        // Group Composer
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _inputCtrl,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => unawaited(_sendMessage(room.roomId)),
                decoration: InputDecoration(
                  hintText: 'Giao việc cho Group (hoặc @all / @tên_máy)…',
                  filled: true,
                  fillColor: T3Colors.surface(context),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: T3Colors.border(context)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 46,
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  padding: EdgeInsets.zero,
                  shape: const CircleBorder(),
                ),
                onPressed: (_sending || room.isRunning)
                    ? null
                    : () => unawaited(_sendMessage(room.roomId)),
                child: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(CupertinoIcons.arrow_up, size: 20),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMessageBubble(BuildContext context, AgentGroupMessage msg) {
    if (msg.senderRole == 'system') {
      return Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: T3Colors.elevated(context),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            msg.content,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context)),
          ),
        ),
      );
    }

    final isUser = msg.senderRole == 'user';
    final isLead = msg.senderRole == 'lead';
    final bg = isUser
        ? T3Colors.accent(context).withValues(alpha: 0.14)
        : (isLead
            ? T3Colors.greenOf(context).withValues(alpha: 0.08)
            : T3Colors.elevated(context));
    final borderColor = isUser
        ? T3Colors.accent(context).withValues(alpha: 0.35)
        : (isLead
            ? T3Colors.greenOf(context).withValues(alpha: 0.35)
            : T3Colors.border(context));

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 620),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor, width: 0.8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isUser) ...[
                  Icon(
                    iconForAgentOs(msg.senderOs),
                    size: 13,
                    color: isLead ? T3Colors.greenOf(context) : T3Colors.accent(context),
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  isUser
                      ? (msg.senderName.isNotEmpty ? msg.senderName : 'Bạn')
                      : '${msg.senderName}${msg.senderOs.isNotEmpty ? ' · ${msg.senderOs}' : ''}${isLead ? ' ★ Trưởng nhóm' : ''}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: isUser
                        ? T3Colors.accent(context)
                        : (isLead ? T3Colors.greenOf(context) : T3Colors.inkSecondary(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            MarkdownBody(
              data: msg.content,
              selectable: true,
              styleSheet: MarkdownStyleSheet(
                p: TextStyle(fontSize: 13.5, height: 1.4, color: T3Colors.ink(context)),
                code: TextStyle(
                  fontSize: 12.5,
                  color: T3Colors.ink(context),
                  backgroundColor: T3Colors.canvas(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
