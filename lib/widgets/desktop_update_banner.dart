import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/desktop_update_service.dart';
import 't3_theme.dart';

/// Non-intrusive Sequoia Liquid Glass update banner shown at the bottom-right
/// when a newer Desktop release is available from the authenticated Hub Update Broker.
class DesktopUpdateBanner extends StatelessWidget {
  const DesktopUpdateBanner({super.key, required this.updateService});

  final DesktopUpdateService updateService;

  @override
  Widget build(BuildContext context) {
    final info = updateService.availableUpdate;
    if (info == null) return const SizedBox.shrink();
    final accent = T3Colors.accent(context);

    return Material(
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 370),
        child: T3Colors.liquidGlass(
          context,
          borderRadius: BorderRadius.circular(16),
          borderColor: accent.withValues(alpha: 0.40),
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: T3Colors.activeWash(context),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      CupertinoIcons.arrow_down_circle_fill,
                      size: 16,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Có bản cập nhật mới v${info.version}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: T3Colors.ink(context),
                          ),
                        ),
                        Text(
                          'Hiện tại: v${updateService.currentVersion} · ${info.sizeLabel}',
                          style: TextStyle(
                            fontSize: 11,
                            color: T3Colors.inkSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!updateService.isBusy)
                    IconButton(
                      tooltip: 'Để sau',
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 26, minHeight: 26),
                      padding: EdgeInsets.zero,
                      onPressed: updateService.dismissBanner,
                      icon: Icon(
                        CupertinoIcons.xmark,
                        size: 13.5,
                        color: T3Colors.inkMuted(context),
                      ),
                    ),
                ],
              ),
              if (info.notes.isNotEmpty && !updateService.isBusy) ...[
                const SizedBox(height: 8),
                Text(
                  info.notes,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: T3Colors.inkSecondary(context),
                  ),
                ),
              ],
              if (updateService.isDownloading || updateService.isInstalling) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: updateService.isInstalling
                        ? null
                        : updateService.progress,
                    minHeight: 5,
                    color: accent,
                    backgroundColor: T3Colors.elevated(context),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  updateService.statusMessage ?? 'Đang xử lý…',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFeatures: T3Colors.tabularDigits,
                    color: T3Colors.inkSecondary(context),
                  ),
                ),
              ] else ...[
                if (updateService.errorMessage != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    updateService.errorMessage!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: T3Colors.redOf(context),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: T3Colors.onAccent(context),
                          minimumSize: const Size(0, 34),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        onPressed: () =>
                            unawaited(updateService.downloadAndInstallUpdate()),
                        icon: const Icon(
                          CupertinoIcons.arrow_down_to_line,
                          size: 14,
                        ),
                        label: const Text(
                          'Cập nhật & Mở lại',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 34),
                      ),
                      onPressed: updateService.dismissBanner,
                      child: const Text('Để sau', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
