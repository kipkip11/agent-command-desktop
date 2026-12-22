import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 't3_theme.dart';

class QuietDockItem {
  const QuietDockItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final int badgeCount;
}

/// iOS 26-inspired Floating Liquid Glass capsule tab bar paired with a detached
/// circular Compose orb (Concept A — Quiet Luxury).
class QuietFloatingDock extends StatelessWidget {
  const QuietFloatingDock({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.onCompose,
    this.composeTooltip = 'Tạo phiên mới',
  });

  final List<QuietDockItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback? onCompose;
  final String composeTooltip;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final ink = T3Colors.ink(context);
    final muted = T3Colors.inkMuted(context);
    final wash = T3Colors.activeWash(context);
    final accent = T3Colors.accent(context);
    final onAccent = T3Colors.onAccent(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        6,
        16,
        bottomInset > 0 ? bottomInset + 2 : 12,
      ),
      child: Row(
        children: [
          Expanded(
            child: T3Colors.liquidGlass(
              context,
              borderRadius: BorderRadius.circular(999),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              child: SizedBox(
                height: 50,
                child: Row(
                  children: List.generate(items.length, (i) {
                    final item = items[i];
                    final active = i == selectedIndex;
                    return Expanded(
                      child: Semantics(
                        button: true,
                        selected: active,
                        label: item.badgeCount > 0
                            ? '${item.label}, ${item.badgeCount} đang hoạt động'
                            : item.label,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            onSelected(i);
                          },
                          child: AnimatedContainer(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            height: 46,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: active ? wash : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Badge(
                                  isLabelVisible: item.badgeCount > 0,
                                  backgroundColor: T3Colors.red,
                                  label: Text(
                                    item.badgeCount > 99
                                        ? '99+'
                                        : '${item.badgeCount}',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                      fontFeatures: T3Colors.tabularDigits,
                                    ),
                                  ),
                                  child: Icon(
                                    active ? item.activeIcon : item.icon,
                                    size: 19,
                                    color: active ? ink : muted,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.label,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    letterSpacing: -0.1,
                                    color: active ? ink : muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
          if (onCompose != null) ...[
            const SizedBox(width: 10),
            Semantics(
              button: true,
              label: composeTooltip,
              child: Tooltip(
                message: composeTooltip,
                child: Material(
                  color: accent,
                  shape: const CircleBorder(),
                  elevation: 6,
                  shadowColor: Colors.black.withValues(alpha: 0.22),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onCompose!();
                    },
                    child: SizedBox(
                      width: 58,
                      height: 58,
                      child: Icon(
                        CupertinoIcons.plus,
                        size: 22,
                        color: onAccent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
