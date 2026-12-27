import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists desktop-specific UI preferences: ThemeMode, resizable sidebar width,
/// sidebar/inspector visibility, and Enter-to-send composer behavior.
class DesktopPreferences extends ChangeNotifier {
  static const String _prefThemeKey = 'agent_desktop_theme_mode_v1';
  static const String _prefSidebarWidthKey = 'agent_desktop_sidebar_width_v2';
  static const String _prefSidebarVisibleKey = 'agent_desktop_sidebar_visible_v1';
  static const String _prefInspectorVisibleKey =
      'agent_desktop_inspector_visible_v2';
  static const String _prefSendOnEnterKey = 'agent_desktop_send_on_enter_v1';

  ThemeMode _themeMode = ThemeMode.system;
  double _sidebarWidth = 248;
  bool _sidebarVisible = true;
  bool _inspectorVisible = false;
  bool _sendOnEnter = true;
  bool _focusMode = false;
  bool _sidebarBeforeFocus = true;
  bool _inspectorBeforeFocus = false;

  ThemeMode get themeMode => _themeMode;
  double get sidebarWidth => _sidebarWidth;
  bool get sidebarVisible => _sidebarVisible;
  bool get inspectorVisible => _inspectorVisible;
  bool get sendOnEnter => _sendOnEnter;
  bool get focusMode => _focusMode;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawTheme = prefs.getString(_prefThemeKey);
      _themeMode = switch (rawTheme) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      final width = prefs.getDouble(_prefSidebarWidthKey);
      if (width != null) {
        _sidebarWidth = width.clamp(230.0, 420.0);
      }
      _sidebarVisible = prefs.getBool(_prefSidebarVisibleKey) ?? true;
      _inspectorVisible = prefs.getBool(_prefInspectorVisibleKey) ?? false;
      _sendOnEnter = prefs.getBool(_prefSendOnEnterKey) ?? true;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
      await prefs.setString(_prefThemeKey, value);
    } catch (_) {}
  }

  void updateSidebarWidthLive(double width) {
    final clamped = width.clamp(230.0, 420.0);
    if ((clamped - _sidebarWidth).abs() < 0.5) return;
    _sidebarWidth = clamped;
    notifyListeners();
  }

  Future<void> persistSidebarWidth() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_prefSidebarWidthKey, _sidebarWidth);
    } catch (_) {}
  }

  Future<void> toggleSidebar() async {
    _sidebarVisible = !_sidebarVisible;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefSidebarVisibleKey, _sidebarVisible);
    } catch (_) {}
  }

  Future<void> setSidebarVisible(bool visible) async {
    if (_sidebarVisible == visible) return;
    _sidebarVisible = visible;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefSidebarVisibleKey, _sidebarVisible);
    } catch (_) {}
  }

  Future<void> toggleInspector() async {
    _inspectorVisible = !_inspectorVisible;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefInspectorVisibleKey, _inspectorVisible);
    } catch (_) {}
  }

  Future<void> setInspectorVisible(bool visible) async {
    if (_inspectorVisible == visible) return;
    _inspectorVisible = visible;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefInspectorVisibleKey, _inspectorVisible);
    } catch (_) {}
  }

  Future<void> setSendOnEnter(bool value) async {
    if (_sendOnEnter == value) return;
    _sendOnEnter = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefSendOnEnterKey, value);
    } catch (_) {}
  }

  Future<void> toggleFocusMode() async {
    if (!_focusMode) {
      _sidebarBeforeFocus = _sidebarVisible;
      _inspectorBeforeFocus = _inspectorVisible;
      _focusMode = true;
      _sidebarVisible = false;
      _inspectorVisible = false;
    } else {
      _focusMode = false;
      _sidebarVisible = _sidebarBeforeFocus;
      _inspectorVisible = _inspectorBeforeFocus;
    }
    notifyListeners();
  }
}
