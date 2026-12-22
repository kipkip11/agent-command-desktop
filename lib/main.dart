import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/desktop_preferences.dart';
import 'screens/desktop_shell.dart';
import 'services/agent_state.dart';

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
    final canvas = isDark ? const Color(0xFF15181F) : const Color(0xFFFFFFFF);
    final surface = isDark ? const Color(0xFF1B1F28) : const Color(0xFFFFFFFF);
    final primary = isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
    final onPrimary = isDark ? const Color(0xFF0A101D) : const Color(0xFFFFFFFF);
    final ink = isDark ? const Color(0xFFF3F5F8) : const Color(0xFF111318);
    final dividerColor =
        isDark ? const Color(0x1AE5ECF6) : const Color(0x16111827);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: canvas,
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
          title: 'Agent Command',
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
