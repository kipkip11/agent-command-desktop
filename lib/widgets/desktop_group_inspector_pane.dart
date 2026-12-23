import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/agent_state.dart';
import 'fleet_clusters_sheet.dart';
import 'machine_picker_sheet.dart';
import 't3_theme.dart';

/// Collapsible Right Context Inspector tailored for an active AI Group Room.
/// Surfaces member machines, parallel task progress, automatic cross-machine
/// collaboration status, and quick group management actions.
class DesktopGroupInspectorPane extends StatelessWidget {
  const DesktopGroupInspectorPane({
    super.key,
    required this.state,
    required this.onClose,
    required this.onEditGroup,
    required this.onOpenSettings,
  });

  final AgentState state;
  final VoidCallback onClose;
  final VoidCallback onEditGroup;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final detail = state.activeGroupDetail;
    final accent = T3Colors.accent(context);
    final topPad = Platform.isMacOS ? 30.0 : 12.0;

    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: T3Colors.sidebar(context),
        border: Border(
          left: BorderSide(color: T3Colors.border(context), width: 0.75),
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(14, topPad, 8, 8),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.person_3_fill,
                  size: 15,
                  color: accent,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Thông tin Nhóm AI',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.15,
                      color: T3Colors.ink(context),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Ẩn bảng thông tin Nhóm',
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
            child: detail == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'Chọn một Nhóm AI bên trái để xem thành viên và tiến độ xử lý song song.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color: T3Colors.inkSecondary(context),
                        ),
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
                    children: [
                      // 1. Member Machines Card
                      _GroupInfoCard(
                        title: 'THÀNH VIÊN MÁY (${detail.members.length})',
                        trailing: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: onEditGroup,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            child: Text(
                              'Sửa',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: accent,
                              ),
                            ),
                          ),
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < detail.members.length; i++) ...[
                              if (i > 0)
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 6),
                                  child: Divider(
                                    height: 1,
                                    color: T3Colors.border(context),
                                  ),
                                ),
                              Builder(
                                builder: (ctx) {
                                  final m = detail.members[i];
                                  final isLead =
                                      m.machineId == detail.room.leadMachineId;
                                  final isStandalone =
                                      m.collabMode == 'standalone';
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            iconForAgentOs(m.os),
                                            size: 15,
                                            color: m.connected
                                                ? T3Colors.greenOf(ctx)
                                                : T3Colors.inkMuted(ctx),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              '${isLead ? '★ ' : ''}${m.name}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: T3Colors.ink(ctx),
                                              ),
                                            ),
                                          ),
                                          Text(
                                            m.connected ? 'Online' : 'Offline',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: m.connected
                                                  ? T3Colors.greenOf(ctx)
                                                  : T3Colors.inkMuted(ctx),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          MachineCollabBadge(
                                            collabMode: m.collabMode,
                                            clusterNames: m.clusterNames,
                                          ),
                                          if (isLead)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 2.5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: T3Colors.activeWash(ctx),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                'Trưởng nhóm',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: accent,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      if (isStandalone) ...[
                                        const SizedBox(height: 6),
                                        InkWell(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          onTap: () => unawaited(
                                            state.updateMachineFleetPolicy(
                                              m.machineId,
                                              collabMode: 'group',
                                            ),
                                          ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: T3Colors.amberOf(ctx)
                                                  .withValues(alpha: 0.12),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              'Đang khóa Độc lập · Bấm mở Theo nhóm',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: T3Colors.amberOf(ctx),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),

                      // 2. Parallel Task Progress Card
                      _GroupInfoCard(
                        title: 'TIẾN ĐỘ XỬ LÝ SONG SONG',
                        child: detail.tasks.isEmpty
                            ? Text(
                                'Chưa có lượt chia việc nào. Gửi yêu cầu ở khung chat giữa để các máy cùng thực thi.',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.4,
                                  color: T3Colors.inkSecondary(context),
                                ),
                              )
                            : Column(
                                children: [
                                  for (final t in detail.tasks.take(6))
                                    Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 7),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 2),
                                            child: t.status == 'running'
                                                ? SizedBox(
                                                    width: 12,
                                                    height: 12,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 1.6,
                                                      color: T3Colors.amberOf(
                                                        context,
                                                      ),
                                                    ),
                                                  )
                                                : Icon(
                                                    (t.status == 'done' ||
                                                            t.status ==
                                                                'completed')
                                                        ? CupertinoIcons
                                                            .checkmark_circle_fill
                                                        : ((t.status ==
                                                                    'failed' ||
                                                                t.status ==
                                                                    'error')
                                                            ? CupertinoIcons
                                                                .xmark_circle_fill
                                                            : CupertinoIcons
                                                                .clock),
                                                    size: 13,
                                                    color: (t.status ==
                                                                'done' ||
                                                            t.status ==
                                                                'completed')
                                                        ? T3Colors.greenOf(
                                                            context,
                                                          )
                                                        : ((t.status ==
                                                                    'failed' ||
                                                                t.status ==
                                                                    'error')
                                                            ? T3Colors.redOf(
                                                                context,
                                                              )
                                                            : T3Colors.inkMuted(
                                                                context,
                                                              )),
                                                  ),
                                          ),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  t.machineName.isNotEmpty
                                                      ? t.machineName
                                                      : t.machineId,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color:
                                                        T3Colors.ink(context),
                                                  ),
                                                ),
                                                if (t.assignedPrompt.isNotEmpty)
                                                  Text(
                                                    t.assignedPrompt,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: T3Colors
                                                          .inkSecondary(
                                                        context,
                                                      ),
                                                    ),
                                                  ),
                                                if (t.resultPreview.isNotEmpty)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                      top: 2,
                                                    ),
                                                    child: Text(
                                                      t.resultPreview,
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        fontStyle:
                                                            FontStyle.italic,
                                                        color: T3Colors
                                                            .inkMuted(context),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                      ),
                      const SizedBox(height: 10),

                      // 3. Unified Auto-Collaboration Status & Actions
                      _GroupInfoCard(
                        title: 'HỖ TRỢ CHÉO & QUẢN LÝ',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  CupertinoIcons.checkmark_shield_fill,
                                  size: 14,
                                  color: T3Colors.greenOf(context),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    'Tự động cho phép các máy trong nhóm ủy quyền biên dịch & chạy lệnh chéo khi ở chế độ Theo nhóm.',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.4,
                                      color: T3Colors.inkSecondary(context),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: T3Colors.ink(context),
                                      side: BorderSide(
                                        color: T3Colors.border(context),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                    ),
                                    onPressed: onOpenSettings,
                                    child: const Text(
                                      'Quyền máy',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: T3Colors.redOf(context),
                                      side: BorderSide(
                                        color: T3Colors.redOf(context)
                                            .withValues(alpha: 0.4),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                    ),
                                    onPressed: () => unawaited(
                                      state.deleteGroupRoom(detail.room.roomId),
                                    ),
                                    child: const Text(
                                      'Xóa nhóm',
                                      style: TextStyle(fontSize: 12),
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
        ],
      ),
    );
  }
}

class _GroupInfoCard extends StatelessWidget {
  const _GroupInfoCard({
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
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.65,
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
