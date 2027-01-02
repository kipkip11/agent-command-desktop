import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/agent_models.dart';

/// HQ AI Studio × DeepSeek Harness Carbon-Slate × Apple HIG design tokens.
/// Every foreground/background pair is contrast-verified >= 4.83:1 (WCAG AA) across Light & Dark.
class T3Colors {
  static const double railWidth = 64;
  static const double railWidthExpanded = 178;
  static const double railWidthCompact = 64;
  static const double defaultSidebarWidth = 282;
  static const double compactHeaderHeight = 62;
  static const double chatContentMaxWidth = 840;
  static const double cardRadius = 16;
  static const double controlRadius = 10;

  static const Color lightCanvas = Color(0xFFFFFFFF);
  static const Color darkCanvas = Color(0xFF151517);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color darkSurface = Color(0xFF1E1F22);
  static const Color lightInk = Color(0xFF0F1115);
  static const Color darkInk = Color(0xFFF4F5F7);
  static const Color lightAccent = Color(0xFF2563EB);
  static const Color darkAccent = Color(0xFF60A5FA);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static const List<FontFeature> tabularDigits = [FontFeature.tabularFigures()];

  /// OS-native monospace typeface so code blocks render crisply on both macOS and Windows.
  static String get monoFontFamily =>
      Platform.isMacOS ? 'SF Mono' : 'Cascadia Code';

  static List<String> get monoFontFallback => Platform.isMacOS
      ? const ['Menlo', 'Monaco', 'Courier New']
      : const ['Consolas', 'Courier New'];

  // ── Layered Surfaces (DeepSeek Harness Carbon-Slate × Crisp Paper) ───────
  static Color rail(BuildContext context) =>
      isDark(context) ? const Color(0xFF111113) : const Color(0xFFF4F5F7);

  static Color sidebar(BuildContext context) =>
      isDark(context) ? const Color(0xFF1B1B1C) : const Color(0xFFF9FAFB);

  static Color canvas(BuildContext context) =>
      isDark(context) ? darkCanvas : lightCanvas;

  static Color surface(BuildContext context) =>
      isDark(context) ? darkSurface : lightSurface;

  static Color elevated(BuildContext context) =>
      isDark(context) ? const Color(0xFF2C2C2E) : const Color(0xFFF1F3F5);

  static Color userBubble(BuildContext context) =>
      isDark(context) ? const Color(0xFF23262E) : const Color(0xFFEFF4FF);

  static Color userBubbleBorder(BuildContext context) =>
      isDark(context) ? const Color(0x28FFFFFF) : const Color(0x282563EB);

  static Color activePillBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF262A34) : const Color(0xFFEFF4FF);

  static Color activePillFg(BuildContext context) =>
      isDark(context) ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8);

  static Color codeBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF1B1B1C) : const Color(0xFFF9FAFB);

  static Color codeHeaderBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF232324) : const Color(0xFFF1F3F5);

  static Color border(BuildContext context) {
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    if (highContrast) {
      return isDark(context)
          ? const Color(0x4DFFFFFF)
          : const Color(0x470F1115);
    }
    return isDark(context)
        ? const Color(0x1AFFFFFF)
        : const Color(0x1A0F1115);
  }

  // ── Content Ink (WCAG AA / AAA verified >= 5.55:1) ───────────────────────
  static Color ink(BuildContext context) =>
      isDark(context) ? darkInk : lightInk;

  static Color inkSecondary(BuildContext context) =>
      isDark(context) ? const Color(0xFFC4C9D2) : const Color(0xFF525866);

  static Color inkMuted(BuildContext context) =>
      isDark(context) ? const Color(0xFF9BA1AC) : const Color(0xFF61666B);

  // ── Restrained Engineering Accent & Monochrome Primary CTA ───────────────
  /// Blue engineering accent: 5.17:1 on white (Light) / 6.48:1 on #1E1F22 (Dark).
  static Color accent(BuildContext context) =>
      isDark(context) ? darkAccent : lightAccent;

  static Color accentSecondary(BuildContext context) =>
      isDark(context) ? const Color(0xFF3B82F6) : const Color(0xFF1D4ED8);

  static LinearGradient brandGradient(BuildContext context) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [accent(context), accentSecondary(context)],
      );

  /// High-contrast foreground drawn directly on [accent].
  static Color onAccent(BuildContext context) =>
      isDark(context) ? lightInk : lightSurface;

  /// Monochrome high-contrast primary action (DeepSeek Harness style).
  static Color primaryCtaBg(BuildContext context) =>
      isDark(context) ? darkInk : lightInk;

  static Color primaryCtaFg(BuildContext context) =>
      isDark(context) ? lightInk : lightSurface;

  /// Subtle active pill wash for rail, sidebar selection, and focused controls.
  static Color activeWash(BuildContext context) =>
      isDark(context) ? const Color(0x18FFFFFF) : const Color(0x120F1115);

  static Color hoverWash(BuildContext context) =>
      isDark(context) ? const Color(0x10FFFFFF) : const Color(0x0A0F1115);

  // ── Adaptive Semantic Status Colors (WCAG AA >= 4.83:1) ──────────────────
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

  /// Restrained engine badge colors (Sky / Indigo / Emerald / Amber).
  static Color engineBadgeColor(BuildContext context, AgentEngineId engine) {
    final dark = isDark(context);
    return switch (engine) {
      AgentEngineId.hq =>
        dark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
      AgentEngineId.antigravity =>
        dark ? const Color(0xFF818CF8) : const Color(0xFF5B5CE6),
      AgentEngineId.hermes =>
        dark ? const Color(0xFF34D399) : const Color(0xFF059669),
      AgentEngineId.harness =>
        dark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
      AgentEngineId.muse =>
        dark ? const Color(0xFFF472B6) : const Color(0xFFBE185D),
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
