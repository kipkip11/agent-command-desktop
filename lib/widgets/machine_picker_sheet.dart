import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/agent_gateway_client.dart';
import '../services/agent_state.dart';
import 'desktop_pairing_dialog.dart';
import 'fleet_clusters_sheet.dart';
import 'group_war_room_sheet.dart';
import 'rename_host_sheet.dart';
import 't3_theme.dart';

IconData iconForAgentOs(String osLabel) {
  final lower = osLabel.toLowerCase();
  if (lower.contains('win')) return CupertinoIcons.rectangle_on_rectangle;
  if (lower.contains('ubuntu') || lower.contains('linux')) {
    return CupertinoIcons.cube_box_fill;
  }
  return CupertinoIcons.desktopcomputer;
}

class MachineSwitcherPill extends StatelessWidget {
  const MachineSwitcherPill({
    super.key,
    required this.state,
    required this.accent,
    required this.onTap,
  });

  final AgentState state;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final host = state.activeHost;
    final online = state.isConnected;

    return Semantics(
      button: true,
      label: 'Chọn máy chủ, đang chọn ${host?.name ?? 'Chưa chọn'}',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: T3Colors.surface(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: T3Colors.border(context), width: 0.75),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: state.isRefreshing
                      ? T3Colors.amberOf(context)
                      : (online
                          ? T3Colors.greenOf(context)
                          : T3Colors.redOf(context)),
                ),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  host?.name ?? 'Chọn máy',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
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
    );
  }
}

Future<void> showMachinePickerSheet(
  BuildContext context, {
  required AgentState state,
  required Color accent,
  VoidCallback? onOpenGroupWorkspace,
  VoidCallback? onOpenSettings,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: T3Colors.surface(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetCtx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Chọn máy đang điều khiển',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(sheetCtx).pop();
                      if (onOpenGroupWorkspace != null) {
                        onOpenGroupWorkspace();
                      } else {
                        showGroupWarRoomSheet(context, state: state);
                      }
                    },
                    icon: const Icon(CupertinoIcons.person_3_fill, size: 15),
                    label: const Text('Nhóm AI'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(sheetCtx).pop(),
                    child: const Text('Đóng'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (var idx = 0; idx < state.hosts.length; idx++) ...[
                      if (idx > 0) const SizedBox(height: 8),
                      Builder(
                        builder: (ctx) {
                          final h = state.hosts[idx];
                          final isActive = h.id == state.activeHostId;
                          final origName = state.originalNameForHost(h);
                          final fleetM = state.fleetMachineForHost(h);
                          final subtitle = origName.isNotEmpty &&
                                  origName.toLowerCase() != h.name.toLowerCase()
                              ? '$origName · ${h.url}'
                              : h.url;
                          return Material(
                            color: isActive
                                ? T3Colors.activeWash(ctx)
                                : T3Colors.elevated(ctx),
                            borderRadius: BorderRadius.circular(16),
                            child: ListTile(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: isActive
                                      ? T3Colors.accent(ctx).withValues(alpha: 0.35)
                                      : Colors.transparent,
                                  width: 1,
                                ),
                              ),
                              leading: CircleAvatar(
                                backgroundColor: T3Colors.surface(ctx),
                                child: Icon(
                                  iconForAgentOs(h.osLabel),
                                  color: T3Colors.ink(ctx),
                                  size: 18,
                                ),
                              ),
                              title: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    h.osLabel.isNotEmpty ? '${h.name} (${h.osLabel})' : h.name,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: T3Colors.ink(ctx),
                                    ),
                                  ),
                                  if (fleetM != null)
                                    MachineCollabBadge(
                                      collabMode: fleetM.collabMode,
                                      clusterNames: fleetM.clusterNames,
                                    ),
                                ],
                              ),
                              subtitle: Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: T3Colors.inkSecondary(ctx)),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Đổi tên ${h.name}',
                                    constraints: const BoxConstraints(
                                      minWidth: 44,
                                      minHeight: 44,
                                    ),
                                    icon: Icon(
                                      CupertinoIcons.pencil,
                                      size: 17,
                                      color: T3Colors.inkSecondary(ctx),
                                    ),
                                    onPressed: () {
                                      Navigator.of(sheetCtx).pop();
                                      showRenameHostSheet(
                                        context,
                                        currentName: h.name,
                                        originalName: origName,
                                        osLabel: h.osLabel,
                                        identifier: h.url,
                                        canReset: h.isCustomName && origName.isNotEmpty,
                                        onSave: (newName) => state.renameHost(
                                          h.id,
                                          newName,
                                          awaitRemote: false,
                                        ),
                                        onReset: () => state.renameHost(
                                          h.id,
                                          '',
                                          resetToOriginal: true,
                                          awaitRemote: false,
                                        ),
                                      );
                                    },
                                  ),
                                  if (isActive)
                                    Icon(
                                      CupertinoIcons.checkmark_circle_fill,
                                      color: T3Colors.accent(ctx),
                                    )
                                  else
                                    Icon(
                                      CupertinoIcons.chevron_right,
                                      size: 15,
                                      color: T3Colors.inkMuted(ctx),
                                    ),
                                ],
                              ),
                              onTap: () async {
                                Navigator.of(sheetCtx).pop();
                                await state.switchHost(h.id);
                              },
                            ),
                          );
                        },
                      ),
                    ],
                    Builder(
                      builder: (ctx) {
                        final hubRoot = AgentGatewayClient.hubRootFromUrl(state.baseUrl);
                        final savedUrls = state.hosts.map((h) => h.url).toSet();
                        final discovered = state.relayMachines.where((m) {
                          final path = m.relayPath.startsWith('/') ? m.relayPath : '/${m.relayPath}';
                          return hubRoot.isNotEmpty && !savedUrls.contains('$hubRoot$path');
                        }).toList();
                        if (discovered.isEmpty) return const SizedBox.shrink();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 14),
                            Text(
                              'MÁY ĐANG ONLINE QUA HUB RELAY (1 TUNNEL)',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.5,
                                color: T3Colors.inkMuted(ctx),
                              ),
                            ),
                            const SizedBox(height: 6),
                            for (final m in discovered)
                              Builder(
                                builder: (rowCtx) {
                                  final displayName =
                                      state.displayNameForRelayMachine(m);
                                  final isCustom =
                                      state.isRelayMachineCustomNamed(m);
                                  final subtitle = displayName.toLowerCase() !=
                                          m.fallbackName.toLowerCase()
                                      ? '${m.fallbackName} · ${m.machineId}'
                                      : 'Qua Hub · ${m.machineId}';
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Material(
                                      color: T3Colors.elevated(rowCtx),
                                      borderRadius: BorderRadius.circular(16),
                                      child: ListTile(
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(16),
                                          side: BorderSide(
                                            color: T3Colors.greenOf(rowCtx)
                                                .withValues(alpha: 0.35),
                                          ),
                                        ),
                                        leading: CircleAvatar(
                                          backgroundColor: T3Colors.surface(rowCtx),
                                          child: Icon(
                                            iconForAgentOs(m.os),
                                            color: T3Colors.greenOf(rowCtx),
                                            size: 18,
                                          ),
                                        ),
                                        title: Text(
                                          m.os.isNotEmpty
                                              ? '$displayName (${m.os})'
                                              : displayName,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w600,
                                            color: T3Colors.ink(rowCtx),
                                          ),
                                        ),
                                        subtitle: Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: T3Colors.inkSecondary(rowCtx),
                                          ),
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: 'Đổi tên $displayName',
                                              constraints: const BoxConstraints(
                                                minWidth: 44,
                                                minHeight: 44,
                                              ),
                                              icon: Icon(
                                                CupertinoIcons.pencil,
                                                size: 17,
                                                color: T3Colors.inkSecondary(rowCtx),
                                              ),
                                              onPressed: () {
                                                Navigator.of(sheetCtx).pop();
                                                showRenameHostSheet(
                                                  context,
                                                  currentName: displayName,
                                                  originalName: m.fallbackName,
                                                  osLabel: m.os,
                                                  identifier:
                                                      'Relay ID: ${m.machineId}',
                                                  canReset: isCustom,
                                                  onSave: (newName) =>
                                                      state.renameRelayMachine(
                                                    m,
                                                    newName,
                                                    awaitRemote: false,
                                                  ),
                                                  onReset: () =>
                                                      state.renameRelayMachine(
                                                    m,
                                                    '',
                                                    resetToOriginal: true,
                                                    awaitRemote: false,
                                                  ),
                                                );
                                              },
                                            ),
                                            IconButton(
                                              tooltip: 'Xóa $displayName',
                                              constraints: const BoxConstraints(
                                                minWidth: 44,
                                                minHeight: 44,
                                              ),
                                              icon: Icon(
                                                CupertinoIcons.trash,
                                                size: 16,
                                                color: T3Colors.redOf(rowCtx),
                                              ),
                                              onPressed: () async {
                                                final ok = await showDialog<bool>(
                                                  context: context,
                                                  builder: (dlgCtx) => AlertDialog(
                                                    title: const Text('Xóa máy kết nối?'),
                                                    content: Text(
                                                      'Xóa "$displayName" (${m.machineId}) khỏi tài khoản và ngắt kết nối Relay?',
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
                                                  await state.removeEnrolledDevice(m.machineId);
                                                }
                                              },
                                            ),
                                            FilledButton.tonal(
                                              onPressed: () async {
                                                Navigator.of(sheetCtx).pop();
                                                await state.connectRelayMachine(m);
                                              },
                                              child: const Text('Kết nối'),
                                            ),
                                          ],
                                        ),
                                        onTap: () async {
                                          Navigator.of(sheetCtx).pop();
                                          await state.connectRelayMachine(m);
                                        },
                                      ),
                                    ),
                                  );
                                },
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: T3Colors.accent(sheetCtx),
                        foregroundColor: T3Colors.onAccent(sheetCtx),
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () async {
                        Navigator.of(sheetCtx).pop();
                        final payload = await showDesktopPairingDialog(context);
                        if (payload != null) {
                          await state.applyPairing(payload);
                        }
                      },
                      icon: const Icon(CupertinoIcons.link, size: 18),
                      label: const Text('Ghép nối thêm máy'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: T3Colors.ink(sheetCtx),
                      side: BorderSide(color: T3Colors.border(sheetCtx)),
                      minimumSize: const Size(44, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(sheetCtx).pop();
                      if (onOpenSettings != null) {
                        onOpenSettings();
                      } else {
                        state.setTabIndex(2);
                      }
                    },
                    icon: const Icon(CupertinoIcons.slider_horizontal_3, size: 17),
                    label: const Text('Quản lý'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
