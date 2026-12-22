import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import 'group_war_room_sheet.dart';
import 'machine_picker_sheet.dart';
import 't3_theme.dart';

/// Compact HIG-compliant status chip showing a machine's collaboration mode
/// with BOTH an icon and a text label (never color alone).
class MachineCollabBadge extends StatelessWidget {
  const MachineCollabBadge({
    super.key,
    required this.collabMode,
    this.clusterNames = const [],
  });

  final String collabMode;
  final List<String> clusterNames;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String label, Color fg, Color bg) = switch (collabMode) {
      'standalone' => (
          CupertinoIcons.lock_fill,
          'Độc lập',
          T3Colors.inkSecondary(context),
          T3Colors.elevated(context),
        ),
      'group' => (
          CupertinoIcons.person_3_fill,
          clusterNames.isNotEmpty ? 'Nhóm: ${clusterNames.first}' : 'Theo nhóm',
          T3Colors.accent(context),
          T3Colors.accent(context).withValues(alpha: 0.12),
        ),
      _ => (
          CupertinoIcons.globe,
          'Toàn bộ',
          T3Colors.greenOf(context),
          T3Colors.greenOf(context).withValues(alpha: 0.12),
        ),
    };

    return Semantics(
      label: 'Chế độ kết hợp: $label',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: fg.withValues(alpha: 0.28), width: 0.75),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 11.5, color: fg),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the unified Fleet & Cluster Orchestration sheet (iOS & Desktop).
Future<void> showFleetClustersSheet(
  BuildContext context, {
  required AgentState state,
  int initialTab = 0,
}) async {
  unawaited(state.refreshFleetOverview());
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
        heightFactor: 0.88,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: FleetClustersSheet(
              state: state,
              initialTab: initialTab,
            ),
          ),
        ),
      );
    },
  );
}

class FleetClustersSheet extends StatefulWidget {
  const FleetClustersSheet({
    super.key,
    required this.state,
    this.initialTab = 0,
  });

  final AgentState state;
  final int initialTab;

  @override
  State<FleetClustersSheet> createState() => _FleetClustersSheetState();
}

class _FleetClustersSheetState extends State<FleetClustersSheet> {
  late int _tabIndex;
  String? _busyMachineId;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, 2);
  }

  Future<void> _updatePolicy(
    AgentRelayMachine machine, {
    String? collabMode,
    bool? allowIncoming,
    bool? allowOutgoing,
  }) async {
    HapticFeedback.selectionClick();
    setState(() {
      _busyMachineId = machine.machineId;
      _feedback = null;
    });
    try {
      await widget.state.updateMachineFleetPolicy(
        machine.machineId,
        collabMode: collabMode,
        allowIncoming: allowIncoming,
        allowOutgoing: allowOutgoing,
      );
      if (!mounted) return;
      setState(() {
        _feedback = 'Đã cập nhật chế độ cho ${machine.name}.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _feedback = 'Lỗi cập nhật: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _busyMachineId = null);
      }
    }
  }

  Future<void> _openClusterEditor({
    AgentMachineCluster? existing,
    required List<AgentRelayMachine> allMachines,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final selected = Set<String>.from(existing?.memberMachineIds ?? const []);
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
            return Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                6,
                18,
                MediaQuery.viewInsetsOf(ctx).bottom + 18,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // HIG Sheet header: Cancel (leading) — Title — Save (trailing)
                    Row(
                      children: [
                        TextButton(
                          onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                          child: const Text('Hủy'),
                        ),
                        Expanded(
                          child: Text(
                            existing == null ? 'Tạo cụm máy mới' : 'Chỉnh sửa cụm máy',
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
                                    setModalState(() => errMsg = 'Vui lòng nhập tên cụm máy.');
                                    return;
                                  }
                                  setModalState(() {
                                    saving = true;
                                    errMsg = null;
                                  });
                                  try {
                                    if (existing == null) {
                                      await widget.state.createFleetCluster(
                                        name: name,
                                        description: descCtrl.text.trim(),
                                        memberMachineIds: selected.toList(),
                                      );
                                    } else {
                                      await widget.state.updateFleetCluster(
                                        existing.clusterId,
                                        name: name,
                                        description: descCtrl.text.trim(),
                                        memberMachineIds: selected.toList(),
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
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Lưu'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tên cụm máy (VD: Cụm Build App)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: descCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Mô tả ngắn (tùy chọn)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Chọn các máy được phép kết hợp trong cụm này',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: T3Colors.inkSecondary(ctx),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 280),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: allMachines.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, idx) {
                          final m = allMachines[idx];
                          final checked = selected.contains(m.machineId);
                          return CheckboxListTile(
                            value: checked,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            tileColor: T3Colors.elevated(ctx),
                            title: Text(
                              '${m.name} (${m.os.isNotEmpty ? m.os : m.machineId})',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: T3Colors.ink(ctx),
                              ),
                            ),
                            subtitle: Text(
                              '${m.isHub ? 'Hub chính' : m.machineId} · ${m.connected ? 'Đang online' : 'Offline'}',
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
                          );
                        },
                      ),
                    ),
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
            );
          },
        );
      },
    );
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _confirmDeleteCluster(AgentMachineCluster cluster) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Xóa cụm máy?'),
        content: Text(
          'Cụm "${cluster.name}" sẽ bị xóa. Các máy ở chế độ "Theo cụm" sẽ không còn tự phối hợp với nhau cho tới khi được ghép cụm mới.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: T3Colors.red),
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: const Text('Xóa cụm'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.state.deleteFleetCluster(cluster.clusterId);
      if (mounted) {
        setState(() => _feedback = 'Đã xóa cụm "${cluster.name}".');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _feedback = 'Lỗi xóa cụm: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final overview = st.fleetOverview;
        final machines = overview?.machines ?? st.relayMachines;
        final clusters = overview?.clusters ?? const <AgentMachineCluster>[];
        final logs = overview?.logs ?? const <AgentDispatchLog>[];

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Quyền phối hợp & Nhật ký (Fleet)',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Điều phối Mac ↔ Windows: Độc lập · Theo cụm chỉ định · Toàn bộ',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: T3Colors.inkSecondary(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Làm mới',
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      onPressed: st.isLoadingFleet
                          ? null
                          : () => st.refreshFleetOverview(),
                      icon: st.isLoadingFleet
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(CupertinoIcons.refresh, size: 18, color: T3Colors.ink(context)),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Đóng'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // HIG Segmented Control: 3 equal text-only segments
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: 0, label: Text('Máy (${machines.length})')),
                    ButtonSegment(value: 1, label: Text('Cụm (${clusters.length})')),
                    const ButtonSegment(value: 2, label: Text('Nhật ký')),
                  ],
                  selected: {_tabIndex},
                  onSelectionChanged: (set) {
                    if (set.isNotEmpty) {
                      HapticFeedback.selectionClick();
                      setState(() => _tabIndex = set.first);
                    }
                  },
                ),
                if (_feedback != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: T3Colors.elevated(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: T3Colors.border(context)),
                    ),
                    child: Text(
                      _feedback!,
                      style: TextStyle(fontSize: 12.5, color: T3Colors.ink(context)),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Expanded(
                  child: switch (_tabIndex) {
                    0 => _buildMachinesTab(context, machines),
                    1 => _buildClustersTab(context, clusters, machines),
                    _ => _buildLogsTab(context, logs, machines),
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMachinesTab(
    BuildContext context,
    List<AgentRelayMachine> machines,
  ) {
    if (machines.isEmpty) {
      return Center(
        child: Text(
          'Chưa phát hiện máy nào kết nối tới Hub.\nHãy đảm bảo Hub Gateway đã nâng cấp lên v2.0.0.',
          textAlign: TextAlign.center,
          style: TextStyle(color: T3Colors.inkSecondary(context)),
        ),
      );
    }

    return ListView.separated(
      itemCount: machines.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (ctx, idx) {
        final m = machines[idx];
        final isBusy = _busyMachineId == m.machineId;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: T3Colors.surface(ctx),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: T3Colors.border(ctx), width: 0.75),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: T3Colors.elevated(ctx),
                    child: Icon(
                      iconForAgentOs(m.os),
                      size: 18,
                      color: T3Colors.ink(ctx),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                m.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: T3Colors.ink(ctx),
                                ),
                              ),
                            ),
                            if (m.isHub) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: T3Colors.elevated(ctx),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Hub',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: T3Colors.inkSecondary(ctx),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${m.os.isNotEmpty ? m.os : 'Unknown'} · ${m.connected ? 'Online' : 'Offline'} · ${m.machineId}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: m.connected
                                ? T3Colors.inkSecondary(ctx)
                                : T3Colors.inkMuted(ctx),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  MachineCollabBadge(
                    collabMode: m.collabMode,
                    clusterNames: m.clusterNames,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'standalone', label: Text('Độc lập')),
                  ButtonSegment(value: 'group', label: Text('Theo cụm')),
                  ButtonSegment(value: 'mesh', label: Text('Toàn bộ')),
                ],
                selected: {
                  const {'standalone', 'group', 'mesh'}.contains(m.collabMode)
                      ? m.collabMode
                      : 'mesh',
                },
                onSelectionChanged: isBusy
                    ? null
                    : (set) {
                        if (set.isNotEmpty && set.first != m.collabMode) {
                          unawaited(_updatePolicy(m, collabMode: set.first));
                        }
                      },
              ),
              if (m.collabMode == 'group' && m.clusterNames.isEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  '⚠️ Máy đang ở chế độ "Theo nhóm" nhưng chưa thuộc Nhóm AI nào — hãy mở mục Nhóm AI để thêm máy.',
                  style: TextStyle(
                    fontSize: 12,
                    color: T3Colors.amberOf(ctx),
                  ),
                ),
              ],
              if (m.collabMode != 'standalone') ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch.adaptive(
                          value: m.allowIncoming,
                          onChanged: isBusy
                              ? null
                              : (v) => unawaited(_updatePolicy(m, allowIncoming: v)),
                        ),
                        Text(
                          'Nhận việc (Worker)',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: T3Colors.inkSecondary(ctx),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch.adaptive(
                          value: m.allowOutgoing,
                          onChanged: isBusy
                              ? null
                              : (v) => unawaited(_updatePolicy(m, allowOutgoing: v)),
                        ),
                        Text(
                          'Gửi việc (Controller)',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: T3Colors.inkSecondary(ctx),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildClustersTab(
    BuildContext context,
    List<AgentMachineCluster> clusters,
    List<AgentRelayMachine> allMachines,
  ) {
    final nameById = {for (final m in allMachines) m.machineId: m.name};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: () => _openClusterEditor(allMachines: allMachines),
          icon: const Icon(CupertinoIcons.add_circled_solid, size: 18),
          label: const Text('Tạo cụm máy chỉ định mới'),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: clusters.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      'Chưa có cụm máy nào.\nTạo cụm để ghép đúng các máy Mac & Windows cần phối hợp biên dịch với nhau (VD: Mac mini + PC Windows Build).',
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
                  itemCount: clusters.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, idx) {
                    final c = clusters[idx];
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: T3Colors.surface(ctx),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: T3Colors.border(ctx), width: 0.75),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(CupertinoIcons.link, size: 17, color: T3Colors.accent(ctx)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  c.name,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: T3Colors.ink(ctx),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Mở Group giao việc từ cụm ${c.name}',
                                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                icon: Icon(CupertinoIcons.person_3_fill, size: 18, color: T3Colors.accent(ctx)),
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  showGroupWarRoomSheet(
                                    context,
                                    state: widget.state,
                                    createFromCluster: c,
                                  );
                                },
                              ),
                              IconButton(
                                tooltip: 'Sửa cụm ${c.name}',
                                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                icon: Icon(CupertinoIcons.pencil, size: 17, color: T3Colors.inkSecondary(ctx)),
                                onPressed: () => _openClusterEditor(
                                  existing: c,
                                  allMachines: allMachines,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Xóa cụm ${c.name}',
                                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                icon: Icon(CupertinoIcons.trash, size: 17, color: T3Colors.redOf(ctx)),
                                onPressed: () => _confirmDeleteCluster(c),
                              ),
                            ],
                          ),
                          if (c.description.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              c.description,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: T3Colors.inkSecondary(ctx),
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: c.memberMachineIds.isEmpty
                                ? [
                                    Text(
                                      '(Chưa có máy thành viên)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: T3Colors.inkMuted(ctx),
                                      ),
                                    ),
                                  ]
                                : c.memberMachineIds.map((mid) {
                                    return Chip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        nameById[mid] ?? mid,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    );
                                  }).toList(),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildLogsTab(
    BuildContext context,
    List<AgentDispatchLog> logs,
    List<AgentRelayMachine> allMachines,
  ) {
    final nameById = {for (final m in allMachines) m.machineId: m.name};
    if (logs.isEmpty) {
      return Center(
        child: Text(
          'Chưa có lượt điều phối chéo máy nào được ghi nhận.',
          style: TextStyle(color: T3Colors.inkSecondary(context)),
        ),
      );
    }

    return ListView.separated(
      itemCount: logs.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (ctx, idx) {
        final l = logs[idx];
        final isBlocked = l.status == 'blocked';
        final isOk = l.status == 'ok' || l.status == 'done';
        final statusColor = isBlocked
            ? T3Colors.amberOf(ctx)
            : (isOk ? T3Colors.greenOf(ctx) : T3Colors.redOf(ctx));
        final srcName = nameById[l.sourceMachineId] ?? l.sourceMachineId;
        final dstName = nameById[l.targetMachineId] ?? l.targetMachineId;

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: T3Colors.surface(ctx),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: T3Colors.border(ctx), width: 0.75),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$srcName → $dstName',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: T3Colors.ink(ctx),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      isBlocked ? 'Bị chặn' : l.status,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
              if (l.summary.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  l.summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: T3Colors.inkSecondary(ctx),
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Text(
                '${l.action}${l.elapsedMs > 0 ? ' · ${l.elapsedMs}ms' : ''} · ${l.createdAt}',
                style: TextStyle(
                  fontSize: 11,
                  color: T3Colors.inkMuted(ctx),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
