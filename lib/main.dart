import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/desktop_preferences.dart';
import 'screens/desktop_shell.dart';
import 'services/agent_state.dart';
import 'widgets/t3_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AgentCommandDesktopApp());
}

class AgentCommandDesktopApp extends StatefulWidget {
  const AgentCommandDesktopApp({
    super.key,
    this.initialState,
    this.initialPrefs,
  });

  final AgentState? initialState;
  final DesktopPreferences? initialPrefs;

  @override
  State<AgentCommandDesktopApp> createState() => _AgentCommandDesktopAppState();
}

class _AgentCommandDesktopAppState extends State<AgentCommandDesktopApp> {
  late final AgentState _state;
  late final DesktopPreferences _prefs;
  late final bool _ownsState;
  late final bool _ownsPrefs;

  @override
  void initState() {
    super.initState();
    _ownsState = widget.initialState == null;
    _ownsPrefs = widget.initialPrefs == null;
    _state = widget.initialState ?? AgentState();
    _prefs = widget.initialPrefs ?? DesktopPreferences();
    if (_ownsPrefs) {
      unawaited(_prefs.load());
    }
    if (_ownsState) {
      unawaited(_state.init());
    }
  }

  @override
  void dispose() {
    if (_ownsState) _state.dispose();
    if (_ownsPrefs) _prefs.dispose();
    super.dispose();
  }

  ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final canvas = isDark ? T3Colors.darkCanvas : T3Colors.lightCanvas;
    final surface = isDark ? T3Colors.darkSurface : T3Colors.lightSurface;
    final primary = isDark ? T3Colors.darkAccent : T3Colors.lightAccent;
    final onPrimary = isDark ? T3Colors.lightInk : T3Colors.lightSurface;
    final ink = isDark ? T3Colors.darkInk : T3Colors.lightInk;
    final dividerColor =
        isDark ? const Color(0x1AFFFFFF) : const Color(0x1A0F1115);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: canvas,
      focusColor: primary.withValues(alpha: 0.28),
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        brightness: brightness,
        primary: primary,
        onPrimary: onPrimary,
        surface: surface,
        onSurface: ink,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: isDark ? 12 : 8,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
        menuPadding: const EdgeInsets.all(6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: dividerColor, width: 0.9),
        ),
        textStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: ink,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: dividerColor,
        thickness: 0.75,
        space: 1,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF262C3A) : const Color(0xFF181C24),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: Color(0xFFF3F5F8),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        radius: const Radius.circular(999),
        thickness: WidgetStateProperty.all(5),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          final hovered = states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged);
          if (isDark) {
            return Colors.white.withValues(alpha: hovered ? 0.30 : 0.14);
          }
          return Colors.black.withValues(alpha: hovered ? 0.28 : 0.12);
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _prefs,
      builder: (context, _) {
        return MaterialApp(
          title: 'HQ AI Studio',
          debugShowCheckedModeBanner: false,
          themeMode: _prefs.themeMode,
          theme: _buildTheme(Brightness.light),
          darkTheme: _buildTheme(Brightness.dark),
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [
            Locale('vi', 'VN'),
            Locale('en', 'US'),
          ],
          home: AgentDesktopShell(state: _state, prefs: _prefs),
        );
      },
    );
  }
}
