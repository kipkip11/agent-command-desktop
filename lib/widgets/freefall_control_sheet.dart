import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/agent_state.dart';
import '../services/agent_voice_service.dart';
import '../services/freefall_controller.dart';
import 't3_theme.dart';

/// Opens the HQ AI Studio Freefall Voice & Screen Controller dialog.
///
/// When [controller] is provided (from [AgentDesktopShell]), state, running
/// tasks, and Background Hands-Free Voice Mode stay alive after closing.
Future<void> showFreefallControlSheet(
  BuildContext context, {
  required AgentState state,
  FreefallController? controller,
  int initialTab = 0,
  VoidCallback? onAttachedScreenshotToChat,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _FreefallControlDialog(
      state: state,
      externalController: controller,
      initialTab: initialTab,
      onAttachedScreenshotToChat: onAttachedScreenshotToChat,
    ),
  );
}

/// Compact floating HUD docked inside [AgentDesktopShell] when Freefall is
/// running in Background Voice Mode or actively executing a screen task.
class FreefallFloatingHud extends StatelessWidget {
  const FreefallFloatingHud({
    super.key,
    required this.controller,
    required this.onOpenSheet,
  });

  final FreefallController controller;
  final VoidCallback onOpenSheet;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (ctx, _) {
        if (!controller.showFloatingHud) return const SizedBox.shrink();
        final accent = T3Colors.accent(ctx);
        final red = T3Colors.redOf(ctx);
        final green = T3Colors.greenOf(ctx);
        final amber = T3Colors.amberOf(ctx);
        final listening = controller.isListening;
        final running = controller.hasRunningTasks;
        final transcript = controller.liveTranscript;
        final latest = controller.latestTask;

        final Color dotColor = listening
            ? red
            : running
                ? green
                : (controller.mode == 'drive' ? amber : accent);

        final String headline = listening
            ? (transcript.isNotEmpty ? transcript : 'Đang nghe lệnh giọng nói…')
            : running
                ? 'Đang chạy: ${(latest?['title'] ?? 'Freefall…')}'
                : (controller.backgroundMode
                    ? 'Freefall chạy nền · Sẵn sàng nghe lệnh'
                    : 'Freefall đang hoạt động');

        final String subtitle = controller.providerSpec.isNotEmpty
            ? '${controller.mode == 'drive' ? 'Live Drive' : 'Dry-run'} · ${controller.providerSpec}'
            : (controller.mode == 'drive' ? 'Live Drive' : 'Dry-run');

        return Material(
          color: Colors.transparent,
          child: Container(
            key: const ValueKey('freefall_floating_hud'),
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: T3Colors.surface(ctx),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: dotColor.withValues(alpha: 0.45),
                width: 1.1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: T3Colors.isDark(ctx) ? 0.45 : 0.14,
                  ),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: dotColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    listening
                        ? CupertinoIcons.mic_fill
                        : CupertinoIcons.viewfinder,
                    size: 16,
                    color: dotColor,
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: onOpenSheet,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          headline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: T3Colors.ink(ctx),
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: T3Colors.inkMuted(ctx),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: listening ? 'Gửi lệnh vừa nói / Dừng nghe' : 'Bật micro ra lệnh',
                  child: IconButton(
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    padding: EdgeInsets.zero,
                    style: IconButton.styleFrom(
                      backgroundColor: listening
                          ? red.withValues(alpha: 0.18)
                          : T3Colors.elevated(ctx),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () => unawaited(controller.toggleVoiceListening()),
                    icon: Icon(
                      listening ? CupertinoIcons.mic_fill : CupertinoIcons.mic,
                      size: 14,
                      color: listening ? red : T3Colors.ink(ctx),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Dừng khẩn cấp Freefall',
                  child: IconButton(
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    padding: EdgeInsets.zero,
                    style: IconButton.styleFrom(
                      backgroundColor: red.withValues(alpha: 0.12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () =>
                        unawaited(controller.emergencyStop(force: false)),
                    icon: Icon(
                      CupertinoIcons.stop_fill,
                      size: 13,
                      color: red,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Mở bảng điều khiển Freefall',
                  child: IconButton(
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    padding: EdgeInsets.zero,
                    onPressed: onOpenSheet,
                    icon: Icon(
                      CupertinoIcons.arrow_up_left_arrow_down_right,
                      size: 13,
                      color: T3Colors.inkSecondary(ctx),
                    ),
                  ),
                ),
                if (controller.backgroundMode)
                  Tooltip(
                    message: 'Tắt chế độ chạy nền',
                    child: IconButton(
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      padding: EdgeInsets.zero,
                      onPressed: () =>
                          unawaited(controller.setBackgroundMode(false)),
                      icon: Icon(
                        CupertinoIcons.xmark,
                        size: 13,
                        color: T3Colors.inkMuted(ctx),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FreefallModeSpec {
  const _FreefallModeSpec({
    required this.id,
    required this.label,
    required this.shortDesc,
    required this.icon,
    this.isLiveControl = false,
  });

  final String id;
  final String label;
  final String shortDesc;
  final IconData icon;
  final bool isLiveControl;
}

const List<_FreefallModeSpec> _kFreefallModes = [
  _FreefallModeSpec(
    id: 'dry-run',
    label: 'Thử an toàn (Dry-run)',
    shortDesc: 'Quan sát màn hình & lập kế hoạch/trả lời, không click thật (mặc định)',
    icon: CupertinoIcons.shield,
  ),
  _FreefallModeSpec(
    id: 'drive',
    label: 'Điều khiển thật (Live)',
    shortDesc: 'Click chuột, gõ phím & mở ứng dụng thật (bấm nút Đỏ để dừng ngay)',
    icon: CupertinoIcons.hand_draw,
    isLiveControl: true,
  ),
];

class _FreefallControlDialog extends StatefulWidget {
  const _FreefallControlDialog({
    required this.state,
    this.externalController,
    this.initialTab = 0,
    this.onAttachedScreenshotToChat,
  });

  final AgentState state;
  final FreefallController? externalController;
  final int initialTab;
  final VoidCallback? onAttachedScreenshotToChat;

  @override
  State<_FreefallControlDialog> createState() => _FreefallControlDialogState();
}

class _FreefallControlDialogState extends State<_FreefallControlDialog> {
  final TextEditingController _promptCtrl = TextEditingController();
  final FocusNode _promptFocus = FocusNode();

  // Config form controllers
  final TextEditingController _baseUrlCtrl = TextEditingController();
  final TextEditingController _modelCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();
  final TextEditingController _noteAppCtrl = TextEditingController();
  final TextEditingController _noteTextCtrl = TextEditingController();

  FreefallController? _ownedController;
  FreefallController get _ctrl =>
      widget.externalController ?? _ownedController!;

  int _activeTab = 0; // 0 = Điều khiển, 1 = Cấu hình
  bool _configHydrated = false;
  String _selectedProviderKey = 'custom';
  String _vendor = 'openai-compatible';
  String _gateProfile = 'floor';
  String _captureBackend = 'mss';
  String _voiceLocale = AgentVoiceService.localeVi;
  int _maxTurns = 10;
  String _executionEngine = 'omni';
  bool _disableTapOnMacos = true;
  bool _fastPathEnabled = true;
  bool _memoryEnabled = true;
  bool _voiceAutoRun = true;
  bool _voiceSpeakReplies = true;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab.clamp(0, 1);
    if (widget.externalController == null) {
      _ownedController = FreefallController(state: widget.state);
    }
    _ctrl.addListener(_onControllerUpdated);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_ctrl.initialize().then((_) {
        if (mounted) _hydrateConfigForm();
      }));
    });
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onControllerUpdated);
    _ownedController?.dispose();
    _promptCtrl.dispose();
    _promptFocus.dispose();
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    _noteAppCtrl.dispose();
    _noteTextCtrl.dispose();
    super.dispose();
  }

  void _onControllerUpdated() {
    if (!mounted) return;
    if (!_configHydrated && _ctrl.config.isNotEmpty) {
      _hydrateConfigForm();
    }
    if (_ctrl.liveTranscript.isNotEmpty &&
        !_ctrl.voiceAutoRun &&
        !_ctrl.backgroundMode) {
      _promptCtrl.value = TextEditingValue(
        text: _ctrl.liveTranscript,
        selection: TextSelection.collapsed(offset: _ctrl.liveTranscript.length),
      );
    }
    setState(() {});
  }

  void _hydrateConfigForm() {
    final cfg = _ctrl.config;
    if (cfg.isEmpty) return;
    _configHydrated = true;
    final src = (cfg['provider_source'] ?? 'hq').toString();
    final hqId = (cfg['hq_provider_id'] ?? '').toString();
    final hasMatch = _ctrl.availableProviders.any((p) => p['id'] == hqId);
    _selectedProviderKey = (src == 'hq' && hasMatch) ? hqId : 'custom';
    _vendor = (cfg['vendor'] ?? 'openai-compatible').toString();
    _baseUrlCtrl.text = (cfg['base_url'] ?? '').toString();
    _modelCtrl.text = (cfg['model'] ?? 'AI').toString();
    _gateProfile = (cfg['gate_profile'] ?? 'floor').toString();
    _captureBackend = (cfg['capture_backend'] ?? 'mss').toString();
    _maxTurns = int.tryParse((cfg['max_turns'] ?? '10').toString()) ?? 10;
    _executionEngine = (cfg['execution_engine'] ?? 'omni').toString();
    _disableTapOnMacos = cfg['disable_tap_on_macos'] != false;
    _fastPathEnabled = cfg['fast_path_enabled'] != false;
    _memoryEnabled = cfg['memory_enabled'] != false;
    _voiceLocale = (cfg['voice_locale'] ?? AgentVoiceService.localeVi).toString();
    _voiceAutoRun = cfg['voice_auto_run'] != false;
    _voiceSpeakReplies = cfg['voice_speak_replies'] != false;
    setState(() {});
  }

  Map<String, dynamic> _collectConfigPayload({bool save = true}) {
    final isCustom = _selectedProviderKey == 'custom';
    final selectedProv = _ctrl.availableProviders
        .where((p) => p['id'] == _selectedProviderKey)
        .firstOrNull;
    final source = isCustom
        ? 'custom'
        : (selectedProv?['source']?.toString() ?? 'hq');
    return {
      'provider_source': source,
      'hq_provider_id': isCustom ? '' : _selectedProviderKey,
      'vendor': _vendor,
      'base_url': _baseUrlCtrl.text.trim(),
      'model': _modelCtrl.text.trim().isEmpty ? 'AI' : _modelCtrl.text.trim(),
      if (_apiKeyCtrl.text.trim().isNotEmpty) 'api_key': _apiKeyCtrl.text.trim(),
      'decider': 'local',
      'gate_profile': _gateProfile,
      'capture_backend': _captureBackend,
      'max_turns': _maxTurns,
      'execution_engine': _executionEngine,
      'disable_tap_on_macos': _disableTapOnMacos,
      'fast_path_enabled': _fastPathEnabled,
      'memory_enabled': _memoryEnabled,
      'voice_locale': _voiceLocale,
      'voice_auto_run': _voiceAutoRun,
      'voice_speak_replies': _voiceSpeakReplies,
      if (save) 'save': true,
    };
  }

  Future<void> _selectMode(String targetMode) async {
    if (targetMode == _ctrl.mode) return;
    if (targetMode == 'drive') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: T3Colors.surface(ctx),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'Bật chế độ Điều khiển thật (Live Drive)?',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: T3Colors.ink(ctx),
            ),
          ),
          content: Text(
            'Freefall sẽ có quyền click chuột, gõ phím và mở ứng dụng trên máy ${widget.state.activeHost?.name ?? 'hiện tại'}. Bạn luôn có thể bấm nút "Dừng khẩn cấp" bất cứ lúc nào.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: T3Colors.inkSecondary(ctx),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: T3Colors.amberOf(ctx),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Bật Điều khiển thật'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    HapticFeedback.selectionClick();
    await _ctrl.selectMode(targetMode);
  }

  Future<void> _runPrompt({List<String>? lines}) async {
    final text = _promptCtrl.text.trim();
    final ok = await _ctrl.runCommand(text: text, lines: lines);
    if (ok && lines == null && mounted) {
      _promptCtrl.clear();
    }
  }

  Future<void> _enterBackgroundVoiceMode() async {
    HapticFeedback.mediumImpact();
    await _ctrl.setBackgroundMode(true);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _attachScreenshot() async {
    final ok = await _ctrl.attachScreenshotToChat();
    if (!ok || !mounted) return;
    widget.onAttachedScreenshotToChat?.call();
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã đính kèm ảnh chụp màn hình Freefall vào khung chat.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  _FreefallModeSpec get _activeModeSpec => _kFreefallModes.firstWhere(
        (m) => m.id == _ctrl.mode,
        orElse: () => _kFreefallModes.first,
      );

  @override
  Widget build(BuildContext context) {
    final accent = T3Colors.accent(context);
    final green = T3Colors.greenOf(context);
    final amber = T3Colors.amberOf(context);
    final red = T3Colors.redOf(context);
    final hostName = widget.state.activeHost?.name ?? 'Máy hiện tại';

    final (statusLabel, statusColor, statusIcon) = !_ctrl.installed
        ? ('Chưa cài đặt', amber, CupertinoIcons.exclamationmark_triangle_fill)
        : _ctrl.isListening
            ? ('Đang nghe giọng nói', red, CupertinoIcons.mic_fill)
            : _ctrl.hasRunningTasks
                ? ('Đang thực thi', green, CupertinoIcons.play_circle_fill)
                : _ctrl.active
                    ? ('Đang hoạt động', green, CupertinoIcons.circle_fill)
                    : ('Sẵn sàng (0 MB nền)', T3Colors.inkMuted(context), CupertinoIcons.pause_circle);

    final isLiveMode = _ctrl.mode == 'drive';
    final Color brandDot = _ctrl.isListening
        ? red
        : _ctrl.hasRunningTasks
            ? green
            : (isLiveMode ? amber : accent);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): () {
          if (_activeTab == 0 && !_ctrl.runningCommand && _ctrl.installed) {
            unawaited(_runPrompt());
          }
        },
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
          if (_activeTab == 0 && !_ctrl.runningCommand && _ctrl.installed) {
            unawaited(_runPrompt());
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyR, meta: true): () {
          if (_activeTab == 0 && !_ctrl.observing) {
            unawaited(_ctrl.observeScreen());
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyR, control: true): () {
          if (_activeTab == 0 && !_ctrl.observing) {
            unawaited(_ctrl.observeScreen());
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: T3Colors.canvas(context),
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: T3Colors.border(context), width: 0.9),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920, maxHeight: 740),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ── Apple macOS Studio Sheet Header ──────────────────────────
                Container(
                  decoration: BoxDecoration(
                    color: T3Colors.surface(context),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(22),
                    ),
                    border: Border(
                      bottom: BorderSide(
                        color: T3Colors.border(context),
                        width: 0.8,
                      ),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              brandDot.withValues(alpha: 0.18),
                              brandDot.withValues(alpha: 0.08),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: brandDot.withValues(alpha: 0.28),
                            width: 0.8,
                          ),
                        ),
                        child: Icon(
                          CupertinoIcons.viewfinder,
                          size: 20,
                          color: brandDot,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    'Freefall · Điều khiển màn hình',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.25,
                                      color: T3Colors.ink(context),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(statusIcon, size: 10, color: statusColor),
                                      const SizedBox(width: 5),
                                      Text(
                                        statusLabel,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: statusColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$hostName · ${_ctrl.displayModelLabel}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: T3Colors.inkSecondary(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      // Tab Switcher
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: T3Colors.canvas(context),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: T3Colors.border(context),
                            width: 0.75,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildTabPill(
                              context,
                              index: 0,
                              icon: CupertinoIcons.play_circle,
                              label: 'Điều khiển',
                            ),
                            _buildTabPill(
                              context,
                              index: 1,
                              icon: CupertinoIcons.slider_horizontal_3,
                              label: 'Cấu hình',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Tooltip(
                        message:
                            'Thu nhỏ thành thanh nổi chạy nền & bật nghe giọng nói',
                        child: FilledButton.tonalIcon(
                          key: const ValueKey('freefall_background_btn'),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            backgroundColor: _ctrl.backgroundMode
                                ? accent.withValues(alpha: 0.16)
                                : T3Colors.canvas(context),
                            foregroundColor: _ctrl.backgroundMode
                                ? accent
                                : T3Colors.ink(context),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                              side: BorderSide(
                                color: _ctrl.backgroundMode
                                    ? accent.withValues(alpha: 0.45)
                                    : T3Colors.border(context),
                                width: 0.8,
                              ),
                            ),
                          ),
                          onPressed: _enterBackgroundVoiceMode,
                          icon: const Icon(CupertinoIcons.waveform, size: 13.5),
                          label: const Text(
                            'Chạy nền',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Đóng',
                        constraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 34,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          CupertinoIcons.xmark_circle_fill,
                          size: 22,
                          color: T3Colors.inkMuted(context).withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Tab Body ──────────────────────────────────────────────────
                Flexible(
                  child: _activeTab == 0
                      ? _buildControlTab(
                          context,
                          accent: accent,
                          green: green,
                          amber: amber,
                          red: red,
                          hostName: hostName,
                        )
                      : _buildConfigTab(
                          context,
                          accent: accent,
                          green: green,
                          amber: amber,
                          red: red,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabPill(
    BuildContext context, {
    required int index,
    required IconData icon,
    required String label,
  }) {
    final selected = _activeTab == index;
    final accent = T3Colors.accent(context);
    return InkWell(
      key: ValueKey('freefall_tab_$index'),
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        setState(() => _activeTab = index);
        if (index == 1 && _ctrl.config.isEmpty) {
          unawaited(_ctrl.loadConfig());
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? T3Colors.surface(context) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: selected ? T3Colors.quietShadow(context) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: selected ? accent : T3Colors.inkSecondary(context),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? T3Colors.ink(context) : T3Colors.inkSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── TAB 1: ĐIỀU KHIỂN ─────────────────────────────────────────────────────

  Widget _buildControlTab(
    BuildContext context, {
    required Color accent,
    required Color green,
    required Color amber,
    required Color red,
    required String hostName,
  }) {
    return LayoutBuilder(
      builder: (ctx, box) {
        final wide = box.maxWidth >= 660;
        final preview = _buildPreviewPane(context, accent: accent);
        final controls = _buildControlPane(
          context,
          accent: accent,
          red: red,
          amber: amber,
          green: green,
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_ctrl.installed) ...[
                _buildBanner(
                  context,
                  icon: CupertinoIcons.exclamationmark_triangle_fill,
                  color: amber,
                  text:
                      'Chưa phát hiện Freefall trên máy $hostName. Chạy `python3 scripts/setup_freefall.py` để cài đặt tự động.',
                ),
                const SizedBox(height: 12),
              ],
              if (_ctrl.errorMessage.isNotEmpty) ...[
                _buildBanner(
                  context,
                  icon: CupertinoIcons.xmark_octagon_fill,
                  color: red,
                  text: _ctrl.errorMessage,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_ctrl.isVoicePermissionError)
                        TextButton(
                          onPressed: () =>
                              unawaited(_ctrl.openVoiceSystemSettings()),
                          child: const Text('Mở Cài đặt Micro'),
                        ),
                      IconButton(
                        tooltip: 'Ẩn thông báo lỗi',
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        padding: EdgeInsets.zero,
                        onPressed: _ctrl.clearError,
                        icon: Icon(
                          CupertinoIcons.xmark,
                          size: 14,
                          color: red.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ] else if (_ctrl.statusMessage.isNotEmpty) ...[
                _buildBanner(
                  context,
                  icon: CupertinoIcons.checkmark_circle_fill,
                  color: accent,
                  text: _ctrl.statusMessage,
                  trailing: IconButton(
                    tooltip: 'Ẩn thông báo',
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    padding: EdgeInsets.zero,
                    onPressed: _ctrl.clearStatusMessage,
                    icon: Icon(
                      CupertinoIcons.xmark,
                      size: 14,
                      color: T3Colors.inkMuted(context),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 13, child: preview),
                    const SizedBox(width: 18),
                    Expanded(flex: 11, child: controls),
                  ],
                )
              else ...[
                preview,
                const SizedBox(height: 16),
                controls,
              ],
              if (_ctrl.doctorOutput.isNotEmpty) ...[
                const SizedBox(height: 14),
                _buildDoctorBox(context),
              ],
            ],
          ),
        );
      },
    );
  }

  void _openFullScreenPreview() {
    final bytes = _ctrl.screenshotBytes;
    if (bytes == null) return;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.5,
              child: Center(
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
          ),
          Positioned(
            top: 20,
            right: 20,
            child: Material(
              color: Colors.black54,
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: 'Đóng xem phóng to',
                icon: const Icon(CupertinoIcons.xmark, color: Colors.white),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGlassStageBtn({
    required IconData icon,
    required String label,
    bool busy = false,
    VoidCallback? onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.6, color: Colors.white),
              )
            else
              Icon(icon, size: 13.5, color: Colors.white),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewPane(BuildContext context, {required Color accent}) {
    final green = T3Colors.greenOf(context);
    final hasShot = _ctrl.screenshotBytes != null;
    final capTime = _ctrl.capturedAt != null
        ? '${_ctrl.capturedAt!.hour.toString().padLeft(2, '0')}:${_ctrl.capturedAt!.minute.toString().padLeft(2, '0')}:${_ctrl.capturedAt!.second.toString().padLeft(2, '0')}'
        : '';

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0E131D),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: T3Colors.isDark(context)
              ? const Color(0xFF2A3448)
              : const Color(0xFF1F2737),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Dark Monitor Top Bezel
          Container(
            padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
            color: const Color(0xFF151C2B),
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: hasShot ? green : const Color(0xFF64748B),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _ctrl.appLabel.isNotEmpty
                        ? 'Màn hình trực tiếp · ${_ctrl.appLabel}'
                        : 'Màn hình trực tiếp',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFE2E8F0),
                    ),
                  ),
                ),
                if (capTime.isNotEmpty) ...[
                  Text(
                    capTime,
                    style: TextStyle(
                      fontSize: 11,
                      fontFeatures: T3Colors.tabularDigits,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Tooltip(
                  message: 'Kiểm tra quyền & môi trường Freefall (Doctor)',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: _ctrl.runningDoctor
                        ? null
                        : () => unawaited(_ctrl.runDoctor()),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_ctrl.runningDoctor)
                            const SizedBox(
                              width: 11,
                              height: 11,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.6,
                                color: Colors.white,
                              ),
                            )
                          else
                            const Icon(
                              CupertinoIcons.checkmark_shield,
                              size: 12.5,
                              color: Color(0xFF93C5FD),
                            ),
                          const SizedBox(width: 4),
                          const Text(
                            'Chẩn đoán',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFE2E8F0),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Monitor Canvas
          GestureDetector(
            onTap: hasShot ? _openFullScreenPreview : null,
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasShot)
                    Image.memory(
                      _ctrl.screenshotBytes!,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    )
                  else
                    Container(
                      decoration: const BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(0, -0.1),
                          radius: 1.1,
                          colors: [
                            Color(0xFF1A2234),
                            Color(0xFF0E131D),
                          ],
                        ),
                      ),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.14),
                                  ),
                                ),
                                child: const Icon(
                                  CupertinoIcons.desktopcomputer,
                                  size: 23,
                                  color: Color(0xFFCBD5E1),
                                ),
                              ),
                              const SizedBox(height: 10),
                              const Text(
                                'Xem trực tiếp màn hình máy tính',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFF1F5F9),
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Phím tắt: ⌘R / Ctrl+R để chụp nhanh',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 36),
                                  backgroundColor: Colors.white,
                                  foregroundColor: const Color(0xFF0F172A),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                onPressed: _ctrl.observing
                                    ? null
                                    : () => unawaited(_ctrl.observeScreen()),
                                icon: _ctrl.observing
                                    ? const SizedBox(
                                        width: 13,
                                        height: 13,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.8,
                                          color: Color(0xFF0F172A),
                                        ),
                                      )
                                    : const Icon(
                                        CupertinoIcons.camera_viewfinder,
                                        size: 15,
                                      ),
                                label: Text(
                                  _ctrl.observing
                                      ? 'Đang chụp…'
                                      : 'Chụp màn hình',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (hasShot)
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(13),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A)
                                  .withValues(alpha: 0.68),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.16),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              children: [
                                _buildGlassStageBtn(
                                  icon: CupertinoIcons.camera_viewfinder,
                                  label: _ctrl.observing
                                      ? 'Đang chụp…'
                                      : 'Chụp lại',
                                  busy: _ctrl.observing,
                                  onTap: _ctrl.observing
                                      ? null
                                      : () => unawaited(_ctrl.observeScreen()),
                                ),
                                const SizedBox(width: 6),
                                _buildGlassStageBtn(
                                  icon: CupertinoIcons.paperclip,
                                  label: 'Gửi vào Chat',
                                  onTap: () => unawaited(_attachScreenshot()),
                                ),
                                const Spacer(),
                                _buildGlassStageBtn(
                                  icon: CupertinoIcons.zoom_in,
                                  label: 'Phóng to',
                                  onTap: _openFullScreenPreview,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControlPane(
    BuildContext context, {
    required Color accent,
    required Color red,
    required Color amber,
    required Color green,
  }) {
    final spec = _activeModeSpec;
    final listening = _ctrl.isListening;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Safety Mode Selector
        Text(
          'CHẾ ĐỘ THỰC THI',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: T3Colors.inkMuted(context),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _kFreefallModes.map((m) {
            final selected = _ctrl.mode == m.id;
            final chipColor = m.isLiveControl ? amber : accent;
            return InkWell(
              borderRadius: BorderRadius.circular(9),
              onTap: _ctrl.switchingMode ? null : () => _selectMode(m.id),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: selected
                      ? chipColor.withValues(alpha: 0.16)
                      : T3Colors.elevated(context),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: selected
                        ? chipColor.withValues(alpha: 0.55)
                        : T3Colors.border(context),
                    width: selected ? 1.1 : 0.75,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      m.icon,
                      size: 13.5,
                      color: selected ? chipColor : T3Colors.inkSecondary(context),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      m.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? chipColor : T3Colors.ink(context),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          spec.shortDesc,
          style: TextStyle(
            fontSize: 12,
            color: T3Colors.inkSecondary(context),
          ),
        ),
        const SizedBox(height: 12),

        // 2. Voice Command Live Strip (when listening or transcribing)
        if (listening || _ctrl.isTranscribing) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: red.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: red.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(CupertinoIcons.mic_fill, size: 15, color: red),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _ctrl.isTranscribing
                        ? 'Đang chuyển giọng nói thành lệnh…'
                        : (_ctrl.liveTranscript.isNotEmpty
                            ? _ctrl.liveTranscript
                            : 'Đang lắng nghe (${_ctrl.voiceLocale})… nói xong im lặng 1.8s sẽ tự chạy'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: T3Colors.ink(context),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: red,
                  ),
                  onPressed: () =>
                      unawaited(_ctrl.stopVoiceListening(commit: true)),
                  child: const Text('Gửi ngay'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // 3. Command Input + Voice Mic (single clean border)
        Row(
          children: [
            Expanded(
              child: Text(
                'RA LỆNH BẰNG CHỮ HOẶC GIỌNG NÓI',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: T3Colors.inkMuted(context),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '⌘↵ / Ctrl+↵',
              style: TextStyle(fontSize: 10.5, color: T3Colors.inkMuted(context)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: T3Colors.surface(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: T3Colors.border(context), width: 0.9),
          ),
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _promptCtrl,
                  builder: (_, val, __) => TextField(
                    controller: _promptCtrl,
                    focusNode: _promptFocus,
                    minLines: 2,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => unawaited(_runPrompt()),
                    style: TextStyle(
                      fontSize: 13.5,
                      color: T3Colors.ink(context),
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      fillColor: Colors.transparent,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText:
                          'Ví dụ: Mở Telegram, Mở Calculator, Xem màn hình đang mở gì…',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: T3Colors.inkMuted(context),
                      ),
                      suffixIcon: val.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Xóa lệnh',
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                              padding: EdgeInsets.zero,
                              onPressed: _promptCtrl.clear,
                              icon: Icon(
                                CupertinoIcons.xmark_circle_fill,
                                size: 15,
                                color: T3Colors.inkMuted(context),
                              ),
                            )
                          : null,
                      suffixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: listening
                    ? 'Bấm để dừng nghe & chạy lệnh vừa nói'
                    : 'Nói lệnh bằng micro (nói xong tự chạy Freefall)',
                child: IconButton(
                  key: const ValueKey('freefall_mic_button'),
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  style: IconButton.styleFrom(
                    backgroundColor: listening
                        ? red.withValues(alpha: 0.18)
                        : T3Colors.activeWash(context),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => unawaited(_ctrl.toggleVoiceListening()),
                  icon: Icon(
                    listening ? CupertinoIcons.mic_fill : CupertinoIcons.mic,
                    size: 16.5,
                    color: listening ? red : accent,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 4. Primary Run & Context-Aware Emergency Stop
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  backgroundColor: _ctrl.mode == 'drive' ? amber : accent,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: (_ctrl.runningCommand || !_ctrl.installed)
                    ? null
                    : () => unawaited(_runPrompt()),
                icon: _ctrl.runningCommand
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        _ctrl.mode == 'drive'
                            ? CupertinoIcons.bolt_fill
                            : CupertinoIcons.play_fill,
                        size: 14,
                      ),
                label: Text(
                  _ctrl.runningCommand
                      ? 'Đang gửi…'
                      : (_ctrl.hasRunningTasks
                          ? 'Dừng & chạy mới'
                          : 'Chạy Freefall'),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                foregroundColor:
                    (_ctrl.hasRunningTasks || listening) ? red : T3Colors.inkSecondary(context),
                backgroundColor: (_ctrl.hasRunningTasks || listening)
                    ? red.withValues(alpha: 0.12)
                    : T3Colors.surface(context),
                side: BorderSide(
                  color: (_ctrl.hasRunningTasks || listening)
                      ? red.withValues(alpha: 0.45)
                      : T3Colors.border(context),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _ctrl.stopping
                  ? null
                  : () => unawaited(_ctrl.emergencyStop(force: false)),
              icon: _ctrl.stopping
                  ? SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: red,
                      ),
                    )
                  : const Icon(CupertinoIcons.stop_fill, size: 13.5),
              label: const Text(
                'Dừng khẩn cấp',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 5. Tasks Timeline
        Row(
          children: [
            Text(
              'TÁC VỤ FREEFALL (${_ctrl.tasks.length})',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: T3Colors.inkMuted(context),
              ),
            ),
            const Spacer(),
            if (_ctrl.loadingStatus)
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.6),
              )
            else
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => unawaited(_ctrl.loadStatus()),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.refresh,
                        size: 12,
                        color: T3Colors.inkMuted(context),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Làm mới',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: T3Colors.inkMuted(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          constraints: const BoxConstraints(minHeight: 84, maxHeight: 175),
          decoration: BoxDecoration(
            color: T3Colors.surface(context),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: T3Colors.border(context), width: 0.75),
          ),
          child: _ctrl.tasks.isEmpty
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: const [
                          'Tạo báo cáo Excel doanh thu',
                          'Tạo slide PowerPoint dự án',
                          'Soạn văn bản Word kế hoạch',
                          'Mở Telegram',
                          'Bật âm thanh',
                        ].map((cmd) {
                          return ActionChip(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: T3Colors.canvas(context),
                            side: BorderSide(color: T3Colors.border(context), width: 0.8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                            label: Text(
                              cmd,
                              style: TextStyle(fontSize: 11.5, color: T3Colors.ink(context)),
                            ),
                            onPressed: () {
                              _promptCtrl.text = cmd;
                              setState(() {});
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Chọn gợi ý nhanh, nhập lệnh phía trên hoặc bấm Micro để nói.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: T3Colors.inkMuted(context),
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(9),
                  itemCount: _ctrl.tasks.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 12,
                    color: T3Colors.border(context),
                  ),
                  itemBuilder: (ctx, i) {
                    final t = _ctrl.tasks[_ctrl.tasks.length - 1 - i];
                    final id = (t['task_id'] ?? t['id'])?.toString() ?? '?';
                    final st = (t['state'] ?? t['outcome'] ?? 'unknown').toString();
                    final lane = (t['lane'] ?? '').toString();
                    final laneLabel = switch (lane) {
                      'fast_path' => '⚡ Tức thì',
                      'office_report' => '📊 Văn phòng',
                      'browser_web' => '🌐 Trình duyệt',
                      'desktop_gui' => '🖥 Phần mềm',
                      _ => '',
                    };
                    final rawArtifacts = t['artifacts'];
                    final artifacts = rawArtifacts is List
                        ? rawArtifacts.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
                        : const <Map<String, dynamic>>[];
                    final label = (t['title'] ?? t['text'] ?? 'Tác vụ #$id').toString();
                    final rawNotes = t['notes'];
                    final notes = rawNotes is List
                        ? rawNotes
                            .map((e) => e.toString().trim())
                            .where((e) => e.isNotEmpty)
                            .toList()
                        : (rawNotes is String && rawNotes.trim().isNotEmpty
                            ? [rawNotes.trim()]
                            : const <String>[]);
                    final lastNote = notes.isNotEmpty ? notes.last : '';
                    final isDone = st == 'done' || st == 'completed';
                    final isErr = st == 'stopped' || st == 'failed';
                    final badgeColor = isDone
                        ? green
                        : isErr
                            ? red
                            : accent;
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            laneLabel.isNotEmpty ? '#$id · $laneLabel' : '#$id · $st',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: badgeColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                label,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: T3Colors.ink(context),
                                ),
                              ),
                              if (lastNote.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  lastNote,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.35,
                                    color: T3Colors.inkSecondary(context),
                                  ),
                                ),
                              ],
                              if (artifacts.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 5,
                                  runSpacing: 4,
                                  children: artifacts.map((a) {
                                    final fname = (a['filename'] ?? 'report').toString();
                                    final kind = (a['kind'] ?? '').toString().toUpperCase();
                                    return Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '$kind · $fname',
                                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: accent),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ── TAB 2: CẤU HÌNH VISION LLM & GIỌNG NÓI ────────────────────────────────

  Widget _buildConfigTab(
    BuildContext context, {
    required Color accent,
    required Color green,
    required Color amber,
    required Color red,
  }) {
    final testRes = _ctrl.testResult;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Engine identity info
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: T3Colors.activeWash(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accent.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                Icon(CupertinoIcons.sparkles, size: 18, color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Động cơ: Freefall v0.4.0 (Gọi trực tiếp Vision LLM)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: T3Colors.ink(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Freefall gửi ảnh màn hình trực tiếp tới Vision LLM chọn bên dưới (không chạy qua Antigravity / Hermes / Harness). API Key của Provider HQ Studio được nạp động lúc chạy, không ghi ra file TOML.',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.38,
                          color: T3Colors.inkSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (_ctrl.errorMessage.isNotEmpty) ...[
            _buildBanner(
              context,
              icon: CupertinoIcons.xmark_octagon_fill,
              color: red,
              text: _ctrl.errorMessage,
              trailing: IconButton(
                tooltip: 'Ẩn thông báo lỗi',
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                onPressed: _ctrl.clearError,
                icon: Icon(CupertinoIcons.xmark, size: 14, color: red.withValues(alpha: 0.85)),
              ),
            ),
            const SizedBox(height: 12),
          ] else if (_ctrl.statusMessage.isNotEmpty) ...[
            _buildBanner(
              context,
              icon: CupertinoIcons.checkmark_circle_fill,
              color: green,
              text: _ctrl.statusMessage,
              trailing: IconButton(
                tooltip: 'Ẩn thông báo',
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                onPressed: _ctrl.clearStatusMessage,
                icon: Icon(CupertinoIcons.xmark, size: 14, color: T3Colors.inkMuted(context)),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Provider picker
          Text(
            'NGUỒN VISION LLM',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: T3Colors.inkMuted(context),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _selectedProviderKey,
            isExpanded: true,
            decoration: _inputDeco(context, 'Chọn Provider từ HQ AI Studio'),
            dropdownColor: T3Colors.surface(context),
            items: [
              for (final p in _ctrl.availableProviders)
                DropdownMenuItem<String>(
                  value: p['id'].toString(),
                  child: Text(
                    '${p['name']} (${p['base_url']})',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                  ),
                ),
              DropdownMenuItem<String>(
                value: 'custom',
                child: Text(
                  'Tùy chỉnh (Custom OpenAI-Compatible / API Key riêng)',
                  style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                ),
              ),
            ],
            onChanged: (val) {
              if (val == null) return;
              setState(() {
                _selectedProviderKey = val;
                final match = _ctrl.availableProviders
                    .where((p) => p['id'] == val)
                    .firstOrNull;
                if (match != null) {
                  _baseUrlCtrl.text = (match['base_url'] ?? '').toString();
                  _vendor = (match['vendor'] ?? 'openai-compatible').toString();
                  final m = (match['model'] ?? '').toString().trim();
                  if (m.isNotEmpty) _modelCtrl.text = m;
                }
              });
            },
          ),
          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _baseUrlCtrl,
                  style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                  decoration: _inputDeco(
                    context,
                    'Base URL (VD: https://toke.hoangquoc.click/v1)',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _modelCtrl,
                  style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                  decoration: _inputDeco(context, 'Model Vision (VD: AI)'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  foregroundColor: T3Colors.ink(context),
                  side: BorderSide(color: T3Colors.border(context)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _ctrl.loadingModels
                    ? null
                    : () => unawaited(
                          _ctrl.fetchModels(
                            baseUrl: _baseUrlCtrl.text.trim(),
                            hqProviderId: _selectedProviderKey == 'custom'
                                ? ''
                                : _selectedProviderKey,
                            apiKey: _apiKeyCtrl.text.trim(),
                          ),
                        ),
                icon: _ctrl.loadingModels
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      )
                    : const Icon(CupertinoIcons.cloud_download, size: 15),
                label: const Text('Tải model', style: TextStyle(fontSize: 12.5)),
              ),
            ],
          ),

          if (_ctrl.fetchedModels.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _ctrl.fetchedModels.take(12).map((m) {
                final selected = _modelCtrl.text.trim() == m;
                return ActionChip(
                  label: Text(
                    m,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? accent : T3Colors.ink(context),
                    ),
                  ),
                  backgroundColor: selected
                      ? T3Colors.activeWash(context)
                      : T3Colors.elevated(context),
                  side: BorderSide(
                    color: selected ? accent : T3Colors.border(context),
                  ),
                  onPressed: () => setState(() => _modelCtrl.text = m),
                );
              }).toList(),
            ),
          ],

          if (_selectedProviderKey == 'custom') ...[
            const SizedBox(height: 10),
            TextField(
              controller: _apiKeyCtrl,
              obscureText: true,
              style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
              decoration: _inputDeco(
                context,
                'API Key riêng (để trống nếu dùng local như LM Studio / Ollama)',
              ),
            ),
          ],

          const SizedBox(height: 16),
          Text(
            'GIỌNG NÓI, CHẠY NỀN & AN TOÀN',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: T3Colors.inkMuted(context),
            ),
          ),
          const SizedBox(height: 8),

          Material(
            color: T3Colors.canvas(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: T3Colors.border(context), width: 0.8),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _voiceLocale,
                          isExpanded: true,
                          decoration: _inputDeco(context, 'Ngôn ngữ giọng nói'),
                          dropdownColor: T3Colors.surface(context),
                          items: [
                            DropdownMenuItem(
                              value: 'vi-VN',
                              child: Text(
                                'Tiếng Việt (vi-VN)',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'en-US',
                              child: Text(
                                'English (en-US)',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _voiceLocale = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _gateProfile,
                          isExpanded: true,
                          decoration: _inputDeco(context, 'Hồ sơ an toàn (Safety Gate)'),
                          dropdownColor: T3Colors.surface(context),
                          items: [
                            DropdownMenuItem(
                              value: 'floor',
                              child: Text(
                                'Floor (Khuyến nghị)',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, color: T3Colors.ink(context)),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'main',
                              child: Text(
                                'Main (Nghiêm ngặt)',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, color: T3Colors.ink(context)),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _gateProfile = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 126,
                        child: DropdownButtonFormField<int>(
                          initialValue: [4, 6, 8, 10, 12, 20].contains(_maxTurns)
                              ? _maxTurns
                              : 10,
                          isExpanded: true,
                          decoration: _inputDeco(context, 'Số lượt tối đa'),
                          dropdownColor: T3Colors.surface(context),
                          items: const [4, 6, 8, 10, 12, 20]
                              .map((n) => DropdownMenuItem(
                                    value: n,
                                    child: Text(
                                      '$n lượt',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _maxTurns = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Tự động chạy Freefall ngay sau khi nói xong',
                      style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                    ),
                    subtitle: Text(
                      'Tự nhận diện điểm dừng 1.8 giây và thực thi ngay không cần bấm gửi',
                      style: TextStyle(fontSize: 11.5, color: T3Colors.inkMuted(context)),
                    ),
                    value: _voiceAutoRun,
                    onChanged: (v) => setState(() => _voiceAutoRun = v),
                  ),
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Đọc xác nhận bằng giọng VieNeu-TTS-Rust (48 kHz)',
                      style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                    ),
                    value: _voiceSpeakReplies,
                    onChanged: (v) => setState(() => _voiceSpeakReplies = v),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey('desk_ff_voice_${widget.state.selectedTtsVoiceId}'),
                            initialValue: kDefaultExpressiveVoices.any(
                                    (v) => v.id == widget.state.selectedTtsVoiceId)
                                ? widget.state.selectedTtsVoiceId
                                : kDefaultExpressiveVoices.first.id,
                            isExpanded: true,
                            decoration: _inputDeco(context, 'Giọng đọc phản hồi (VieNeu-TTS-Rust)'),
                            items: kDefaultExpressiveVoices
                                .map(
                                  (v) => DropdownMenuItem<String>(
                                    value: v.id,
                                    child: Text(
                                      '${v.name} · ${v.subtitle}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (val) {
                              if (val == null) return;
                              unawaited(widget.state.selectTtsVoice(val));
                              setState(() {});
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: _ctrl.isSpeaking ? null : () => unawaited(_ctrl.previewVoice()),
                          icon: Icon(
                            _ctrl.isSpeaking ? CupertinoIcons.speaker_2_fill : CupertinoIcons.play_fill,
                            size: 13,
                            color: accent,
                          ),
                          label: const Text('Nghe thử', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ),
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Bộ điều phối toàn năng 4 làn (Excel / Word / PowerPoint / Web / App)',
                      style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                    ),
                    subtitle: Text(
                      'Tự động chọn công cụ mạnh nhất theo yêu cầu; tắt để chỉ chạy thuần Freefall Vision',
                      style: TextStyle(fontSize: 11.5, color: T3Colors.inkMuted(context)),
                    ),
                    value: _executionEngine == 'omni',
                    onChanged: (v) => setState(() => _executionEngine = v ? 'omni' : 'freefall'),
                  ),
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Fast-Path < 1 giây cho lệnh mở app & điều khiển âm thanh',
                      style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                    ),
                    subtitle: Text(
                      'Thực thi ngay không cần chờ Vision LLM (Mở Telegram/TikTok/Facebook, bật/tắt tiếng)',
                      style: TextStyle(fontSize: 11.5, color: T3Colors.inkMuted(context)),
                    ),
                    value: _fastPathEnabled,
                    onChanged: (v) => setState(() => _fastPathEnabled = v),
                  ),
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Trí nhớ Freefall (Tự học & gợi ý kinh nghiệm cũ)',
                      style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                    ),
                    value: _memoryEnabled,
                    onChanged: (v) => setState(() => _memoryEnabled = v),
                  ),
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Chặn lỗi tự ngắt gõ phím IME trên macOS (--no-tap)',
                      style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                    ),
                    subtitle: Text(
                      'Khuyến nghị Bật khi dùng bộ gõ tiếng Việt trên macOS (Windows tự giữ hook chuẩn)',
                      style: TextStyle(fontSize: 11.5, color: T3Colors.inkMuted(context)),
                    ),
                    value: _disableTapOnMacos,
                    onChanged: (v) => setState(() => _disableTapOnMacos = v),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Memory & Per-App Notes card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: T3Colors.border(context), width: 0.75),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(CupertinoIcons.book_fill, size: 15, color: accent),
                    const SizedBox(width: 7),
                    Text(
                      'TRÍ NHỚ & QUY TẮC ỨNG DỤNG (${_ctrl.totalAppNotesCount} quy tắc · ${_ctrl.episodes.length} kinh nghiệm)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: T3Colors.inkSecondary(context),
                      ),
                    ),
                    const Spacer(),
                    if (_ctrl.episodes.isNotEmpty)
                      TextButton(
                        onPressed: () => unawaited(_ctrl.clearMemory()),
                        child: Text('Xóa kinh nghiệm', style: TextStyle(fontSize: 11.5, color: red)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: _noteAppCtrl,
                        decoration: _inputDeco(context, 'Tên ứng dụng'),
                        style: TextStyle(fontSize: 12.5, color: T3Colors.ink(context)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _noteTextCtrl,
                        decoration: _inputDeco(context, 'Quy tắc riêng (vd: Bấm phím M để bật/tắt âm thanh)'),
                        style: TextStyle(fontSize: 12.5, color: T3Colors.ink(context)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        backgroundColor: accent,
                        foregroundColor: T3Colors.onAccent(context),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () async {
                        final app = _noteAppCtrl.text.trim();
                        final note = _noteTextCtrl.text.trim();
                        if (app.isEmpty || note.isEmpty) return;
                        final ok = await _ctrl.addAppNote(app, note);
                        if (ok && mounted) _noteTextCtrl.clear();
                      },
                      icon: const Icon(CupertinoIcons.add, size: 15),
                      label: const Text('Thêm', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                if (_ctrl.appNotes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  for (final entry in _ctrl.appNotes.entries)
                    for (var idx = 0; idx < entry.value.length; idx++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.13),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                entry.key,
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: accent),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                entry.value[idx],
                                style: TextStyle(fontSize: 12, color: T3Colors.ink(context)),
                              ),
                            ),
                            IconButton(
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                              padding: EdgeInsets.zero,
                              onPressed: () => unawaited(_ctrl.deleteAppNote(entry.key, idx)),
                              icon: Icon(CupertinoIcons.trash, size: 13, color: red.withValues(alpha: 0.8)),
                            ),
                          ],
                        ),
                      ),
                ],
                if (_ctrl.episodes.isNotEmpty) ...[
                  Divider(height: 16, color: T3Colors.border(context)),
                  for (final ep in _ctrl.episodes.take(5))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(
                        children: [
                          Icon(CupertinoIcons.sparkles, size: 13, color: green),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${ep['intent']} → ${ep['lesson']}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: T3Colors.ink(context)),
                            ),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                            padding: EdgeInsets.zero,
                            onPressed: () => unawaited(_ctrl.deleteEpisode((ep['id'] ?? '').toString())),
                            icon: Icon(CupertinoIcons.xmark, size: 12, color: T3Colors.inkMuted(context)),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Vision test result card
          if (testRes != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (testRes['ok'] == true ? green : red).withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: (testRes['ok'] == true ? green : red).withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    testRes['ok'] == true
                        ? 'Test Vision LLM THÀNH CÔNG · ${testRes['latency_ms']} ms (${testRes['provider_spec']})'
                        : 'Test Vision LLM THẤT BẠI · ${testRes['provider_spec']}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: testRes['ok'] == true ? green : red,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    (testRes['ok'] == true ? testRes['reply'] : testRes['error'])
                        .toString(),
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: T3Colors.ink(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Save & Test buttons
          Row(
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  foregroundColor: T3Colors.ink(context),
                  side: BorderSide(color: T3Colors.border(context)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _ctrl.testingProvider
                    ? null
                    : () => unawaited(
                          _ctrl.testVisionProvider(
                            _collectConfigPayload(save: false),
                          ),
                        ),
                icon: _ctrl.testingProvider
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      )
                    : Icon(CupertinoIcons.eye_fill, size: 15, color: accent),
                label: Text(
                  _ctrl.testingProvider ? 'Đang test ảnh thật…' : 'Test Vision LLM',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              const Spacer(),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(150, 38),
                  backgroundColor: accent,
                  foregroundColor: T3Colors.onAccent(context),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _ctrl.savingConfig
                    ? null
                    : () => unawaited(
                          _ctrl.saveConfig(_collectConfigPayload(save: true)),
                        ),
                icon: _ctrl.savingConfig
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: T3Colors.onAccent(context),
                        ),
                      )
                    : const Icon(CupertinoIcons.checkmark_alt, size: 16),
                label: Text(
                  _ctrl.savingConfig ? 'Đang lưu…' : 'Lưu cấu hình',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDeco(BuildContext context, String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(fontSize: 12, color: T3Colors.inkMuted(context)),
      isDense: true,
      filled: true,
      fillColor: T3Colors.surface(context),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: T3Colors.border(context)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: T3Colors.border(context)),
      ),
    );
  }

  Widget _buildBanner(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String text,
    Widget? trailing,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.28), width: 0.75),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              text,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: T3Colors.ink(context),
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing,
          ],
        ],
      ),
    );
  }

  Widget _buildDoctorBox(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: T3Colors.codeBg(context),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: T3Colors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'KẾT QUẢ KIỂM TRA (FREEFALL DOCTOR)',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: T3Colors.inkMuted(context),
                ),
              ),
              const Spacer(),
              InkWell(
                onTap: _ctrl.clearDoctorOutput,
                child: Icon(
                  CupertinoIcons.xmark,
                  size: 13,
                  color: T3Colors.inkMuted(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 150),
            child: SingleChildScrollView(
              child: SelectableText(
                _ctrl.doctorOutput,
                style: TextStyle(
                  fontFamily: T3Colors.monoFontFamily,
                  fontFamilyFallback: T3Colors.monoFontFallback,
                  fontSize: 11.5,
                  height: 1.45,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
