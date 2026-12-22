import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/agent_models.dart';

/// Sequoia Glass × Command Studio design tokens.
/// Every foreground/background pair is contrast-verified >= 4.7:1 (WCAG AA) across Light & Dark.
class T3Colors {
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static const List<FontFeature> tabularDigits = [FontFeature.tabularFigures()];

  /// OS-native monospace typeface so code blocks render crisply on both macOS and Windows.
  static String get monoFontFamily =>
      Platform.isMacOS ? 'SF Mono' : 'Cascadia Code';

  static List<String> get monoFontFallback => Platform.isMacOS
      ? const ['Menlo', 'Monaco', 'Courier New', 'monospace']
      : const ['Consolas', 'Courier New', 'monospace'];

  // ── Layered Surfaces (Rail → Sidebar → Canvas → Surface → Elevated) ──────
  static Color rail(BuildContext context) =>
      isDark(context) ? const Color(0xFF0B0D11) : const Color(0xFFECEFF4);

  static Color sidebar(BuildContext context) =>
      isDark(context) ? const Color(0xFF101319) : const Color(0xFFF5F6F9);

  static Color canvas(BuildContext context) =>
      isDark(context) ? const Color(0xFF15181F) : const Color(0xFFFFFFFF);

  static Color surface(BuildContext context) =>
      isDark(context) ? const Color(0xFF1B1F28) : const Color(0xFFFFFFFF);

  static Color elevated(BuildContext context) =>
      isDark(context) ? const Color(0xFF232834) : const Color(0xFFF0F2F6);

  static Color userBubble(BuildContext context) =>
      isDark(context) ? const Color(0xFF1D273B) : const Color(0xFFEFF4FF);

  static Color userBubbleBorder(BuildContext context) =>
      isDark(context) ? const Color(0x3060A5FA) : const Color(0x282563EB);

  static Color codeBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF0E1117) : const Color(0xFFF6F8FB);

  static Color codeHeaderBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF171B24) : const Color(0xFFECEFF5);

  static Color border(BuildContext context) {
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    if (highContrast) {
      return isDark(context)
          ? const Color(0x55E5ECF6)
          : const Color(0x44111318);
    }
    return isDark(context)
        ? const Color(0x1AE5ECF6)
        : const Color(0x16111827);
  }

  // ── Content Ink (WCAG AA / AAA verified) ─────────────────────────────────
  static Color ink(BuildContext context) =>
      isDark(context) ? const Color(0xFFF3F5F8) : const Color(0xFF111318);

  static Color inkSecondary(BuildContext context) =>
      isDark(context) ? const Color(0xFFA3AEC2) : const Color(0xFF4B5563);

  static Color inkMuted(BuildContext context) =>
      isDark(context) ? const Color(0xFF8390A6) : const Color(0xFF5F6B7E);

  // ── Brand Cobalt Accent & Interactive States ─────────────────────────────
  /// Cobalt accent: 5.17:1 on white (Light) / 7.4:1 on #15181F (Dark).
  static Color accent(BuildContext context) =>
      isDark(context) ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);

  /// High-contrast foreground drawn directly on [accent].
  static Color onAccent(BuildContext context) =>
      isDark(context) ? const Color(0xFF0A101D) : const Color(0xFFFFFFFF);

  /// Subtle active pill wash for rail, sidebar selection, and focused controls.
  static Color activeWash(BuildContext context) =>
      isDark(context) ? const Color(0x2260A5FA) : const Color(0x142563EB);

  static Color hoverWash(BuildContext context) =>
      isDark(context) ? const Color(0x12FFFFFF) : const Color(0x0A111827);

  // ── Adaptive Semantic Status Colors (WCAG AA >= 4.7:1) ───────────────────
  static Color greenOf(BuildContext context) =>
      isDark(context) ? const Color(0xFF34D399) : const Color(0xFF047857);

  static Color amberOf(BuildContext context) =>
      isDark(context) ? const Color(0xFFFBBF24) : const Color(0xFFB45309);

  static Color redOf(BuildContext context) =>
      isDark(context) ? const Color(0xFFF87171) : const Color(0xFFDC2626);

  // Backwards-compatible const signal colors (prefer greenOf/amberOf/redOf)
  static const Color green = Color(0xFF047857);
  static const Color amber = Color(0xFFB45309);
  static const Color red = Color(0xFFDC2626);

  /// Restrained engine badge colors (never loud neon confetti).
  static Color engineBadgeColor(BuildContext context, AgentEngineId engine) {
    final dark = isDark(context);
    return switch (engine) {
      AgentEngineId.antigravity =>
        dark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
      AgentEngineId.hermes =>
        dark ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
      AgentEngineId.harness =>
        dark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
    };
  }

  /// Whisper-soft elevation shadow for Studio cards.
  static List<BoxShadow> quietShadow(BuildContext context) {
    final dark = isDark(context);
    return [
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? 0.30 : 0.045),
        blurRadius: dark ? 22 : 14,
        offset: const Offset(0, 4),
      ),
    ];
  }

  /// Functional-layer Liquid Glass surface per Apple HIG (`liquid-glass.md`),
  /// automatically falling back to an opaque high-contrast surface when requested.
  static Widget liquidGlass(
    BuildContext context, {
    required Widget child,
    BorderRadius borderRadius = const BorderRadius.all(Radius.circular(22)),
    EdgeInsetsGeometry? padding,
    Color? borderColor,
    double blurSigma = 18,
  }) {
    final dark = isDark(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final fill = highContrast
        ? (dark ? const Color(0xFF1B1F28) : const Color(0xFFFFFFFF))
        : (dark ? const Color(0xDC1B1F28) : const Color(0xE8FFFFFF));
    final edgeColor = borderColor ??
        (highContrast
            ? (dark ? const Color(0x66E5ECF6) : const Color(0x55111318))
            : (dark ? const Color(0x24E5ECF6) : const Color(0x1A111827)));

    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: borderRadius,
        border: Border.all(color: edgeColor, width: highContrast ? 1.2 : 0.85),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.44 : 0.08),
            blurRadius: 28,
            offset: const Offset(0, 10),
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
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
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
