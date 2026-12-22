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
    final canvas = isDark ? const Color(0xFF121213) : const Color(0xFFFAF9F6);
    final surface = isDark ? const Color(0xFF1B1B1D) : const Color(0xFFFFFFFF);
    final primary = isDark ? const Color(0xFFF4F3EF) : const Color(0xFF18181B);
    final onPrimary = isDark ? const Color(0xFF121213) : const Color(0xFFFAF9F6);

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
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: primary,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      dividerTheme: DividerThemeData(
        color: isDark ? const Color(0x18F4F3EF) : const Color(0x1418181B),
        thickness: 0.75,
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
