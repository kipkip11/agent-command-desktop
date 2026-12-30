import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import '../services/agent_voice_service.dart';
import 't3_theme.dart';

/// Opens the HQ AI Studio Freefall Voice & Screen Controller dialog.
Future<void> showFreefallControlSheet(
  BuildContext context, {
  required AgentState state,
  VoidCallback? onAttachedScreenshotToChat,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _FreefallControlDialog(
      state: state,
      onAttachedScreenshotToChat: onAttachedScreenshotToChat,
    ),
  );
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
    shortDesc: 'Click chuột, gõ phím & mở ứng dụng thật (nhấn Esc ×2 hoặc nút Đỏ để dừng)',
    icon: CupertinoIcons.hand_draw,
    isLiveControl: true,
  ),
];

class _FreefallControlDialog extends StatefulWidget {
  const _FreefallControlDialog({
    required this.state,
    this.onAttachedScreenshotToChat,
  });

  final AgentState state;
  final VoidCallback? onAttachedScreenshotToChat;

  @override
  State<_FreefallControlDialog> createState() => _FreefallControlDialogState();
}

class _FreefallControlDialogState extends State<_FreefallControlDialog> {
  final TextEditingController _promptCtrl = TextEditingController();
  final FocusNode _promptFocus = FocusNode();
  late final AgentVoiceService _voice;

  bool _loadingStatus = true;
  bool _observing = false;
  bool _running = false;
  bool _stopping = false;
  bool _runningDoctor = false;
  bool _switchingMode = false;

  bool _installed = true;
  bool _active = false;
  String _mode = 'dry-run';
  String _appLabel = '';
  String _errorMessage = '';
  String _statusMessage = '';
  String _doctorOutput = '';
  Uint8List? _screenshotBytes;
  DateTime? _capturedAt;
  List<Map<String, dynamic>> _tasks = const [];

  String _voiceBaseText = '';
  String _lastTranscript = '';
  bool _voiceBound = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _voice = AgentVoiceService();
    _voice.addListener(_onVoiceChanged);
    unawaited(_loadStatus());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _voice.removeListener(_onVoiceChanged);
    _voice.dispose();
    _promptCtrl.dispose();
    _promptFocus.dispose();
    super.dispose();
  }

  bool get _hasRunningTasks => _tasks.any((t) {
        final st = (t['state'] ?? '').toString().toLowerCase();
        return st == 'running' || st == 'active' || st == 'queued';
      });

  void _syncPolling() {
    if (_hasRunningTasks) {
      _pollTimer ??= Timer.periodic(
        const Duration(milliseconds: 1500),
        (_) => unawaited(_loadStatus(silent: true)),
      );
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  void _onVoiceChanged() {
    if (_voiceBound && _voice.transcript != _lastTranscript) {
      _lastTranscript = _voice.transcript;
      if (_lastTranscript.isNotEmpty) {
        final merged = _voiceBaseText.isEmpty
            ? _lastTranscript
            : '${_voiceBaseText.trimRight()} $_lastTranscript';
        _promptCtrl.value = TextEditingValue(
          text: merged,
          selection: TextSelection.collapsed(offset: merged.length),
        );
      }
    }
    if (_voiceBound &&
        !_voice.isListening &&
        !_voice.isStarting &&
        !_voice.isTranscribing) {
      _voiceBound = false;
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggleVoice() async {
    HapticFeedback.selectionClick();
    if (_voice.isListening || _voice.isStarting) {
      if (_voice.isCaptureMode && _voice.isListening) {
        await _voice.finishCapture();
      } else {
        _voiceBound = false;
        await _voice.stop(discardLateEvents: false);
      }
      return;
    }
    _voiceBaseText = _promptCtrl.text;
    _lastTranscript = '';
    _voiceBound = true;
    final ok = await _voice.start();
    if (!ok && mounted) {
      _voiceBound = false;
      final voiceErr = (_voice.errorMessage ?? '').trim();
      setState(() {
        _errorMessage = voiceErr.isNotEmpty
            ? voiceErr
            : 'Không thể bật micro. Kiểm tra quyền Microphone của ứng dụng.';
      });
    }
  }

  Future<void> _loadStatus({bool silent = false}) async {
    if (!widget.state.isConnected) {
      if (!mounted) return;
      setState(() {
        _loadingStatus = false;
        _errorMessage = 'Chưa kết nối tới Gateway. Hãy chọn máy chủ trước.';
      });
      return;
    }
    if (!silent && mounted) {
      setState(() {
        _loadingStatus = true;
        _errorMessage = '';
      });
    }
    try {
      final res = await widget.state.fetchFreefallStatus(refresh: true);
      if (!mounted) return;
      final rawTasks = res['tasks'];
      final tasks = rawTasks is List
          ? rawTasks
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList()
          : const <Map<String, dynamic>>[];
      setState(() {
        _loadingStatus = false;
        _installed = res['installed'] != false;
        _active = res['active'] == true;
        _mode = (res['mode'] ?? _mode).toString();
        _appLabel = (res['app_label'] ?? _appLabel).toString();
        _tasks = tasks;
        final err = (res['last_error'] ?? '').toString().trim();
        if (err.isNotEmpty && !silent) _errorMessage = err;
      });
      _syncPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingStatus = false;
        if (!silent) {
          _errorMessage = _friendlyError(e);
        }
      });
    }
  }

  Future<void> _observeScreen() async {
    if (_observing || !widget.state.isConnected) return;
    HapticFeedback.lightImpact();
    setState(() {
      _observing = true;
      _errorMessage = '';
      _statusMessage = 'Đang chụp màn hình trực tiếp…';
    });
    try {
      final res = await widget.state.observeFreefall();
      if (!mounted) return;
      final b64 = (res['image_base64'] ?? '').toString();
      Uint8List? bytes;
      if (b64.isNotEmpty) {
        try {
          bytes = base64Decode(b64);
        } catch (_) {}
      }
      final rawTasks = res['tasks'];
      final tasks = rawTasks is List
          ? rawTasks
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList()
          : _tasks;
      setState(() {
        _observing = false;
        _installed = true;
        _active = res['active'] == true;
        _mode = (res['mode'] ?? _mode).toString();
        _appLabel = (res['app_label'] ?? '').toString();
        _screenshotBytes = bytes ?? _screenshotBytes;
        _capturedAt = DateTime.now();
        _tasks = tasks;
        _statusMessage = _appLabel.isNotEmpty
            ? 'Đã chụp màn hình · $_appLabel'
            : 'Đã cập nhật khung hình màn hình';
      });
      _syncPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _observing = false;
        _statusMessage = '';
        _errorMessage = _friendlyError(e);
      });
    }
  }

  Future<void> _selectMode(String targetMode) async {
    if (_switchingMode || targetMode == _mode) return;
    if (targetMode == 'drive') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: T3Colors.surface(ctx),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'Bật chế độ Điều khiển trực tiếp (Drive)?',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: T3Colors.ink(ctx),
            ),
          ),
          content: Text(
            'Freefall sẽ có quyền click chuột và gõ phím trực tiếp trên máy ${widget.state.activeHost?.name ?? 'hiện tại'}. Bạn luôn có thể dừng ngay bằng nút "Dừng khẩn cấp" hoặc nhấn Esc 2 lần.',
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
              child: const Text('Bật chế độ Drive'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    HapticFeedback.selectionClick();
    setState(() {
      _switchingMode = true;
      _errorMessage = '';
      _statusMessage = 'Đang chuyển sang chế độ $targetMode…';
    });
    try {
      final res = await widget.state.setFreefallMode(targetMode);
      if (!mounted) return;
      setState(() {
        _switchingMode = false;
        _active = res['active'] == true;
        _mode = (res['mode'] ?? targetMode).toString();
        _statusMessage = 'Đã chuyển sang chế độ $_mode';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _switchingMode = false;
        _statusMessage = '';
        _errorMessage = _friendlyError(e);
      });
    }
  }

  Future<void> _runCommand({
    String? overrideText,
    List<String>? lines,
    bool replaceActive = false,
  }) async {
    if (_running || !widget.state.isConnected) return;
    final text = (overrideText ?? _promptCtrl.text).trim();
    if (text.isEmpty && (lines == null || lines.isEmpty)) {
      setState(() {
        _errorMessage = 'Hãy nhập hoặc nói yêu cầu để Freefall thực hiện.';
      });
      return;
    }
    final shouldReplace = replaceActive || _hasRunningTasks;
    HapticFeedback.mediumImpact();
    setState(() {
      _running = true;
      _errorMessage = '';
      _statusMessage = lines != null
          ? 'Đang gửi lệnh trực tiếp tới Freefall…'
          : (shouldReplace
              ? 'Đang dừng tác vụ cũ và chạy lệnh mới ($_mode)…'
              : 'Đang giao tác vụ cho Freefall ($_mode)…');
    });
    try {
      final res = await widget.state.runFreefallTask(
        text: text,
        lines: lines,
        mode: _mode,
        replaceActive: shouldReplace,
      );
      if (!mounted) return;
      if (overrideText == null && lines == null) {
        _promptCtrl.clear();
      }
      final result = res['result'];
      setState(() {
        _running = false;
        _active = res['active'] == true;
        _mode = (res['mode'] ?? _mode).toString();
        _statusMessage = result is Map && (result['task_id'] ?? result['id']) != null
            ? 'Đang thực thi tác vụ #${result['task_id'] ?? result['id']} (${_mode == 'drive' ? 'Điều khiển thật' : 'Thử an toàn'})'
            : 'Freefall đã nhận lệnh thành công';
      });
      await _loadStatus(silent: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _statusMessage = '';
        _errorMessage = _friendlyError(e);
      });
      await _loadStatus(silent: true);
    }
  }

  Future<void> _emergencyStop({bool force = false}) async {
    if (_stopping || !widget.state.isConnected) return;
    HapticFeedback.heavyImpact();
    setState(() {
      _stopping = true;
      _errorMessage = '';
      _statusMessage = force
          ? 'Đang ngắt tiến trình Freefall về 0 MB RAM…'
          : 'Đang dừng khẩn cấp Freefall…';
    });
    try {
      final res = await widget.state.stopFreefall(force: force);
      if (!mounted) return;
      setState(() {
        _stopping = false;
        _active = res['active'] == true;
        _statusMessage = _active
            ? 'Đã dừng toàn bộ tác vụ Freefall'
            : 'Đã dừng & giải phóng tiến trình Freefall (0 MB RAM)';
      });
      await _loadStatus(silent: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stopping = false;
        _statusMessage = '';
        _errorMessage = _friendlyError(e);
      });
    }
  }

  Future<void> _runDoctor() async {
    if (_runningDoctor || !widget.state.isConnected) return;
    HapticFeedback.selectionClick();
    setState(() {
      _runningDoctor = true;
      _errorMessage = '';
      _statusMessage = 'Đang kiểm tra quyền hệ thống & sức khỏe Freefall…';
    });
    try {
      final res = await widget.state.runFreefallDoctor();
      if (!mounted) return;
      setState(() {
        _runningDoctor = false;
        _installed = res['installed'] != false;
        _doctorOutput = (res['output'] ?? '').toString().trim();
        _statusMessage = res['ok'] == true
            ? 'Kiểm tra Freefall hoàn tất (Sẵn sàng)'
            : 'Kiểm tra Freefall phát hiện mục cần xử lý';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _runningDoctor = false;
        _statusMessage = '';
        _errorMessage = _friendlyError(e);
      });
    }
  }

  Future<void> _attachScreenshotToChat() async {
    final bytes = _screenshotBytes;
    if (bytes == null || bytes.isEmpty) return;
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final file = File('${Directory.systemTemp.path}/freefall_screen_$ts.jpg');
      await file.writeAsBytes(bytes, flush: true);
      widget.state.addPendingAttachment(
        AgentPendingAttachment(
          id: 'freefall_$ts',
          filename: 'freefall_screen_$ts.jpg',
          localPath: file.path,
          sizeBytes: bytes.length,
          isImage: true,
        ),
      );
      if (!mounted) return;
      widget.onAttachedScreenshotToChat?.call();
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã đính kèm ảnh chụp màn hình Freefall vào khung chat.'),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Không thể lưu ảnh đính kèm: $e');
    }
  }

  String _friendlyError(Object err) {
    final raw = err.toString().replaceFirst('Exception: ', '').trim();
    if (raw.contains('404')) {
      return 'Máy chủ Gateway hiện tại chưa cập nhật API Freefall (cần nạp lại Gateway v2.29.7+).';
    }
    return raw;
  }

  _FreefallModeSpec get _activeModeSpec => _kFreefallModes.firstWhere(
        (m) => m.id == _mode,
        orElse: () => _kFreefallModes.first,
      );

  @override
  Widget build(BuildContext context) {
    final accent = T3Colors.accent(context);
    final green = T3Colors.greenOf(context);
    final amber = T3Colors.amberOf(context);
    final red = T3Colors.redOf(context);
    final hostName = widget.state.activeHost?.name ?? 'Máy hiện tại';

    final (statusLabel, statusColor, statusIcon) = !_installed
        ? ('Chưa cài đặt', amber, CupertinoIcons.exclamationmark_triangle_fill)
        : _active
            ? ('Đang hoạt động', green, CupertinoIcons.circle_fill)
            : ('Sẵn sàng (0 MB nền)', T3Colors.inkMuted(context), CupertinoIcons.pause_circle);

    return Dialog(
      backgroundColor: T3Colors.surface(context),
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: T3Colors.border(context), width: 0.9),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Header ────────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 14, 14),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: T3Colors.activeWash(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.25),
                        width: 0.8,
                      ),
                    ),
                    child: Icon(
                      CupertinoIcons.viewfinder,
                      size: 19,
                      color: accent,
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
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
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
                                border: Border.all(
                                  color: statusColor.withValues(alpha: 0.30),
                                  width: 0.75,
                                ),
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
                                      fontWeight: FontWeight.w600,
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
                          'Máy đích: $hostName · Voice & Screen Agent (nhấn Esc ×2 để dừng nhanh)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: T3Colors.inkMuted(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      side: BorderSide(color: T3Colors.border(context)),
                      foregroundColor: T3Colors.ink(context),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    onPressed: _runningDoctor ? null : _runDoctor,
                    icon: _runningDoctor
                        ? const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 1.8),
                          )
                        : const Icon(CupertinoIcons.checkmark_seal, size: 14),
                    label: const Text(
                      'Kiểm tra',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Đóng',
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      CupertinoIcons.xmark,
                      size: 16,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: T3Colors.border(context)),

            // ── Main Content ──────────────────────────────────────────────
            Flexible(
              child: LayoutBuilder(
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
                        if (!_installed) ...[
                          _buildBanner(
                            context,
                            icon: CupertinoIcons.exclamationmark_triangle_fill,
                            color: amber,
                            text:
                                'Chưa phát hiện Freefall trên máy $hostName. Chạy `python3 scripts/setup_freefall.py` để cài đặt tự động cho macOS / Windows / Ubuntu.',
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (_errorMessage.isNotEmpty) ...[
                          _buildBanner(
                            context,
                            icon: CupertinoIcons.xmark_octagon_fill,
                            color: red,
                            text: _errorMessage,
                          ),
                          const SizedBox(height: 12),
                        ] else if (_statusMessage.isNotEmpty) ...[
                          _buildBanner(
                            context,
                            icon: CupertinoIcons.info_circle_fill,
                            color: accent,
                            text: _statusMessage,
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (wide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 11, child: preview),
                              const SizedBox(width: 16),
                              Expanded(flex: 12, child: controls),
                            ],
                          )
                        else ...[
                          preview,
                          const SizedBox(height: 16),
                          controls,
                        ],
                        if (_doctorOutput.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          _buildDoctorBox(context),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBanner(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String text,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.28), width: 0.75),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 15, color: color),
          ),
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
        ],
      ),
    );
  }

  Widget _buildPreviewPane(BuildContext context, {required Color accent}) {
    final capTime = _capturedAt != null
        ? '${_capturedAt!.hour.toString().padLeft(2, '0')}:${_capturedAt!.minute.toString().padLeft(2, '0')}:${_capturedAt!.second.toString().padLeft(2, '0')}'
        : '';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: T3Colors.canvas(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: T3Colors.border(context), width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.desktopcomputer,
                size: 14,
                color: T3Colors.inkSecondary(context),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _appLabel.isNotEmpty
                      ? 'Màn hình trực tiếp · $_appLabel'
                      : 'Màn hình trực tiếp',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: T3Colors.ink(context),
                  ),
                ),
              ),
              if (capTime.isNotEmpty)
                Text(
                  capTime,
                  style: TextStyle(
                    fontSize: 11,
                    fontFeatures: T3Colors.tabularDigits,
                    color: T3Colors.inkMuted(context),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          AspectRatio(
            aspectRatio: 16 / 10,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                decoration: BoxDecoration(
                  color: T3Colors.surface(context),
                  border: Border.all(color: T3Colors.border(context)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: _screenshotBytes != null
                    ? Image.memory(
                        _screenshotBytes!,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                      )
                    : Center(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.camera_viewfinder,
                                size: 30,
                                color: T3Colors.inkMuted(context),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Bấm "Chụp màn hình" để Freefall quan sát ngay',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: T3Colors.inkSecondary(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    foregroundColor: T3Colors.ink(context),
                    side: BorderSide(color: T3Colors.border(context)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  onPressed: _observing ? null : _observeScreen,
                  icon: _observing
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 1.8),
                        )
                      : Icon(
                          CupertinoIcons.camera_viewfinder,
                          size: 15,
                          color: accent,
                        ),
                  label: Text(
                    _observing ? 'Đang chụp…' : 'Chụp màn hình',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: 'Đính kèm ảnh chụp này vào khung chat hiện tại để AI phân tích',
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    foregroundColor: T3Colors.ink(context),
                    side: BorderSide(color: T3Colors.border(context)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  onPressed:
                      _screenshotBytes != null ? _attachScreenshotToChat : null,
                  icon: const Icon(CupertinoIcons.paperclip, size: 14),
                  label: const Text(
                    'Gửi vào Chat',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Safety Mode Selector
        Text(
          'CHẾ ĐỘ AN TOÀN',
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
            final selected = _mode == m.id;
            final chipColor = m.isLiveControl ? amber : accent;
            return InkWell(
              borderRadius: BorderRadius.circular(9),
              onTap: _switchingMode ? null : () => _selectMode(m.id),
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
        const SizedBox(height: 14),

        // 2. Command Input + Voice Mic
        Text(
          'YÊU CẦU CHO FREEFALL',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: T3Colors.inkMuted(context),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: T3Colors.canvas(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: T3Colors.border(context), width: 0.9),
          ),
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _promptCtrl,
                  focusNode: _promptFocus,
                  minLines: 2,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => unawaited(_runCommand()),
                  style: TextStyle(
                    fontSize: 13.5,
                    color: T3Colors.ink(context),
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: _voice.isListening
                        ? 'Đang nghe giọng nói…'
                        : 'Ví dụ: Mở Safari, khoanh vùng nút Cài đặt, kiểm tra thông báo…',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: T3Colors.inkMuted(context),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: _voice.isListening
                    ? 'Dừng ghi giọng nói'
                    : 'Nói yêu cầu bằng micro (tiếng Việt / Anh)',
                child: IconButton(
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  style: IconButton.styleFrom(
                    backgroundColor: _voice.isListening
                        ? red.withValues(alpha: 0.16)
                        : T3Colors.surface(context),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  onPressed: _toggleVoice,
                  icon: Icon(
                    _voice.isListening
                        ? CupertinoIcons.mic_fill
                        : CupertinoIcons.mic,
                    size: 16,
                    color: _voice.isListening ? red : T3Colors.inkSecondary(context),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Quick starter chips
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _buildQuickChip(
              context,
              label: 'Chụp & mô tả màn hình',
              icon: CupertinoIcons.eye,
              onTap: _observeScreen,
            ),
            _buildQuickChip(
              context,
              label: 'Xóa nét vẽ chỉ dẫn',
              icon: CupertinoIcons.clear,
              onTap: () => unawaited(_runCommand(lines: const ['clear'])),
            ),
            if (_active)
              _buildQuickChip(
                context,
                label: 'Ngắt tiến trình (0 MB)',
                icon: CupertinoIcons.power,
                onTap: () => unawaited(_emergencyStop(force: true)),
              ),
          ],
        ),
        const SizedBox(height: 14),

        // 3. Primary Run & Destructive Emergency Stop
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  backgroundColor: accent,
                  foregroundColor: T3Colors.onAccent(context),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: (_running || !_installed)
                    ? null
                    : () => unawaited(_runCommand()),
                icon: _running
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: T3Colors.onAccent(context),
                        ),
                      )
                    : const Icon(CupertinoIcons.play_fill, size: 14),
                label: Text(
                  _running
                      ? 'Đang gửi…'
                      : (_hasRunningTasks ? 'Dừng & chạy mới' : 'Chạy Freefall'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 38),
                foregroundColor: red,
                backgroundColor: red.withValues(alpha: 0.08),
                side: BorderSide(color: red.withValues(alpha: 0.42)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _stopping
                  ? null
                  : () => unawaited(_emergencyStop(force: false)),
              icon: _stopping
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

        // 4. Tasks Timeline
        Row(
          children: [
            Text(
              'TÁC VỤ FREEFALL (${_tasks.length})',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: T3Colors.inkMuted(context),
              ),
            ),
            const Spacer(),
            if (_loadingStatus)
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.6),
              )
            else
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => unawaited(_loadStatus()),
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
          constraints: const BoxConstraints(minHeight: 72, maxHeight: 148),
          decoration: BoxDecoration(
            color: T3Colors.canvas(context),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: T3Colors.border(context), width: 0.75),
          ),
          child: _tasks.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      'Chưa có tác vụ nào trong phiên hiện tại.',
                      style: TextStyle(
                        fontSize: 12,
                        color: T3Colors.inkMuted(context),
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(8),
                  itemCount: _tasks.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 10,
                    color: T3Colors.border(context),
                  ),
                  itemBuilder: (ctx, i) {
                    final t = _tasks[_tasks.length - 1 - i];
                    final id = (t['task_id'] ?? t['id'])?.toString() ?? '?';
                    final st = (t['state'] ?? t['outcome'] ?? 'unknown').toString();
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
                            '#$id · $st',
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

  Widget _buildQuickChip(
    BuildContext context, {
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: T3Colors.elevated(context),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: T3Colors.border(context), width: 0.75),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12.5, color: T3Colors.inkSecondary(context)),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: T3Colors.ink(context),
              ),
            ),
          ],
        ),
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
                onTap: () => setState(() => _doctorOutput = ''),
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
                _doctorOutput,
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
