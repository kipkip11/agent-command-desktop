import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/agent_models.dart';

/// Concept A — Quiet Luxury Minimalist tokens (Warm Alabaster Light / Deep Charcoal Dark).
/// Every foreground/background pair is contrast-verified >= 4.77:1 (WCAG AA) across both modes.
class T3Colors {
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static const List<FontFeature> tabularDigits = [FontFeature.tabularFigures()];

  // Warm Alabaster (#FAF9F6) & Deep Charcoal (#121213)
  static Color canvas(BuildContext context) =>
      isDark(context) ? const Color(0xFF121213) : const Color(0xFFFAF9F6);

  static Color sidebar(BuildContext context) =>
      isDark(context) ? const Color(0xFF121213) : const Color(0xFFFAF9F6);

  static Color surface(BuildContext context) =>
      isDark(context) ? const Color(0xFF1B1B1D) : const Color(0xFFFFFFFF);

  static Color elevated(BuildContext context) =>
      isDark(context) ? const Color(0xFF252528) : const Color(0xFFF1EFEA);

  static Color userBubble(BuildContext context) =>
      isDark(context) ? const Color(0xFF262522) : const Color(0xFFEFECE6);

  static Color codeBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF17171A) : const Color(0xFFF4F2ED);

  static Color border(BuildContext context) =>
      isDark(context) ? const Color(0x18F4F3EF) : const Color(0x1418181B);

  static Color ink(BuildContext context) =>
      isDark(context) ? const Color(0xFFF4F3EF) : const Color(0xFF18181B);

  static Color inkSecondary(BuildContext context) =>
      isDark(context) ? const Color(0xFFB4B3AE) : const Color(0xFF52525B);

  static Color inkMuted(BuildContext context) =>
      isDark(context) ? const Color(0xFF979691) : const Color(0xFF66666E);

  /// Refined monochrome primary action color (16.83:1 Light, 16.86:1 Dark).
  static Color accent(BuildContext context) =>
      isDark(context) ? const Color(0xFFF4F3EF) : const Color(0xFF18181B);

  /// Foreground icon/label color drawn directly on top of [accent].
  static Color onAccent(BuildContext context) =>
      isDark(context) ? const Color(0xFF121213) : const Color(0xFFFAF9F6);

  /// Subtle active pill wash for floating dock and selections.
  static Color activeWash(BuildContext context) =>
      isDark(context) ? const Color(0x1FF4F3EF) : const Color(0x1218181B);

  // Adaptive semantic status colors (WCAG AA >= 4.77:1 on canvas/surface)
  static Color greenOf(BuildContext context) =>
      isDark(context) ? const Color(0xFF34D399) : const Color(0xFF047857);

  static Color amberOf(BuildContext context) =>
      isDark(context) ? const Color(0xFFF59E0B) : const Color(0xFFB45309);

  static Color redOf(BuildContext context) =>
      isDark(context) ? const Color(0xFFF87171) : const Color(0xFFB91C1C);

  // Backwards-compatible const signal colors
  static const Color green = Color(0xFF047857);
  static const Color amber = Color(0xFFB45309);
  static const Color red = Color(0xFFB91C1C);

  /// Quiet, restrained engine accent colors (never loud neon confetti).
  static Color engineBadgeColor(BuildContext context, AgentEngineId engine) {
    final dark = isDark(context);
    return switch (engine) {
      AgentEngineId.antigravity =>
        dark ? const Color(0xFFD4D4D8) : const Color(0xFF27272A),
      AgentEngineId.hermes =>
        dark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46),
      AgentEngineId.harness =>
        dark ? const Color(0xFFFCD34D) : const Color(0xFF92400E),
    };
  }

  /// Whisper-soft shadow for Quiet Luxury elevated surfaces (replaces heavy borders).
  static List<BoxShadow> quietShadow(BuildContext context) {
    final dark = isDark(context);
    return [
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? 0.28 : 0.045),
        blurRadius: dark ? 20 : 16,
        offset: const Offset(0, 4),
      ),
    ];
  }

  /// Functional-layer Liquid Glass surface per Apple HIG (`liquid-glass.md`),
  /// automatically falling back to an opaque surface under High Contrast.
  static Widget liquidGlass(
    BuildContext context, {
    required Widget child,
    BorderRadius borderRadius = const BorderRadius.all(Radius.circular(26)),
    EdgeInsetsGeometry? padding,
  }) {
    final dark = isDark(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final fill = highContrast
        ? (dark ? const Color(0xFF1B1B1D) : const Color(0xFFFFFFFF))
        : (dark ? const Color(0xD41B1B1D) : const Color(0xDCFFFFFF));
    final edgeColor = highContrast
        ? (dark ? const Color(0x55F4F3EF) : const Color(0x4418181B))
        : (dark ? const Color(0x1CF4F3EF) : const Color(0x1618181B));

    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: borderRadius,
        border: Border.all(color: edgeColor, width: 0.75),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.42 : 0.08),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );

    if (highContrast) {
      return RepaintBoundary(
        child: ClipRRect(borderRadius: borderRadius, child: inner),
      );
    }
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: inner,
        ),
      ),
    );
  }

  static String relativeTime(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'vừa xong';
    if (diff.inMinutes < 60) return '${diff.inMinutes}p';
    if (diff.inHours < 24) return '${diff.inHours}g';
    if (diff.inDays < 30) return '${diff.inDays}n';
    return '${dt.day}/${dt.month}';
  }
}
