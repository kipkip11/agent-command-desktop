import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import 'model_quota_sheet.dart';
import 't3_theme.dart';

Future<void> showNewSessionSheet(
  BuildContext context, {
  required AgentState state,
  required Color accent,
  AgentWorkspaceInfo? initialWorkspace,
}) async {
  AgentEngineId chosenEngine = state.selectedEngine;
  AgentWorkspaceInfo? chosenWorkspace = initialWorkspace ?? state.selectedWorkspace;
  String chosenProfile = state.selectedHermesProfile;
  String? chosenModel = state.selectedModelId;
  final titleCtrl = TextEditingController();

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: T3Colors.surface(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final engStatus =
              state.engines.where((e) => e.id == chosenEngine).firstOrNull;
          final models = engStatus?.models ?? const <AgentModelOption>[];
          final profiles = engStatus?.profiles ?? const <AgentProfileOption>[];

          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Tạo phiên làm việc mới',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                        child: const Text('Hủy'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (state.workspaces.isNotEmpty) ...[
                    DropdownButtonFormField<AgentWorkspaceInfo>(
                      initialValue: chosenWorkspace,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Dự án (Workspace)',
                        prefixIcon: Icon(CupertinoIcons.folder_fill),
                      ),
                      items: state.workspaces
                          .map(
                            (ws) => DropdownMenuItem(
                              value: ws,
                              child: Text(
                                ws.hasGit ? '${ws.name} (git)' : ws.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (ws) => setSheetState(() => chosenWorkspace = ws),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    'Chọn AI Engine',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: T3Colors.inkSecondary(ctx),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AgentEngineId.values.map((e) {
                      final selected = chosenEngine == e;
                      return ChoiceChip(
                        label: Text(e.displayName),
                        selected: selected,
                        onSelected: (_) {
                          setSheetState(() {
                            chosenEngine = e;
                            chosenModel = null;
                          });
                        },
                      );
                    }).toList(),
                  ),
                  if (chosenEngine == AgentEngineId.hermes && profiles.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: profiles.any((p) => p.id == chosenProfile)
                          ? chosenProfile
                          : profiles.first.id,
                      decoration: const InputDecoration(
                        labelText: 'Hermes Profile',
                        prefixIcon: Icon(CupertinoIcons.person_crop_circle),
                      ),
                      items: profiles
                          .map((p) => DropdownMenuItem(value: p.id, child: Text(p.name)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setSheetState(() => chosenProfile = v);
                      },
                    ),
                  ],
                  if (models.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Builder(
                      builder: (_) {
                        final matched = models
                            .where((m) => m.id == chosenModel)
                            .firstOrNull;
                        final modelTitle =
                            matched?.name ?? 'Mặc định (${models.length} model sẵn sàng)';
                        final modelSub = matched?.group ??
                            'Chạm để tìm & chọn từ ${models.length} model';
                        return Material(
                          color: T3Colors.elevated(ctx),
                          borderRadius: BorderRadius.circular(14),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            leading: Icon(
                              CupertinoIcons.slider_horizontal_3,
                              color: accent,
                            ),
                            title: Text(
                              modelTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              modelSub,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: T3Colors.inkSecondary(ctx),
                              ),
                            ),
                            trailing: const Icon(CupertinoIcons.chevron_forward, size: 16),
                            onTap: () async {
                              state.selectEngine(chosenEngine);
                              state.selectModel(chosenModel);
                              await showModelAndQuotaSheet(
                                ctx,
                                state: state,
                                accent: accent,
                              );
                              setSheetState(() {
                                chosenEngine = state.selectedEngine;
                                chosenModel = state.selectedModelId;
                              });
                            },
                          ),
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tên phiên (Tùy chọn, vd: Fix Auth, Refactor UI)',
                      prefixIcon: Icon(CupertinoIcons.textformat),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: T3Colors.onAccent(sheetCtx),
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () async {
                      Navigator.of(sheetCtx).pop();
                      await state.startNewSession(
                        engine: chosenEngine,
                        workspace: chosenWorkspace,
                        title: titleCtrl.text,
                        model: chosenModel,
                        hermesProfile: chosenProfile,
                      );
                    },
                    icon: const Icon(CupertinoIcons.play_fill),
                    label: const Text('Bắt đầu phiên làm việc'),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  titleCtrl.dispose();
}
