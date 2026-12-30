import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import '../services/agent_voice_service.dart';
import '../services/clipboard_image_helper.dart';
import 'hq_agent_config_sheet.dart';
import 'model_quota_sheet.dart';
import 't3_theme.dart';

/// Signature T3 Code 2-row composer: optional attachment strip, live voice bar, prompt box, and toolbar.
class T3Composer extends StatefulWidget {
  const T3Composer({
    super.key,
    required this.controller,
    required this.state,
    required this.onSend,
    required this.onStop,
    this.focusNode,
    this.voiceService,
    this.sendOnEnter = true,
    this.liveStatusLabel = '',
  });

  final TextEditingController controller;
  final AgentState state;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final FocusNode? focusNode;
  final AgentVoiceService? voiceService;
  final bool sendOnEnter;
  final String liveStatusLabel;

  @override
  State<T3Composer> createState() => _T3ComposerState();
}

enum _AiosComposerMode { auto, fast, full }

class _T3ComposerState extends State<T3Composer> {
  AgentVoiceService? _ownedVoiceService;
  String _baseTextBeforeVoice = '';
  String _lastAppliedTranscript = '';
  bool _voiceSessionBound = false;
  bool _inputFocused = false;
  _AiosComposerMode _aiosMode = _AiosComposerMode.auto;

  AgentVoiceService get _voice => widget.voiceService ?? _ownedVoiceService!;

  @override
  void initState() {
    super.initState();
    if (widget.voiceService == null) {
      _ownedVoiceService = AgentVoiceService();
    }
    _voice.addListener(_onVoiceChanged);
    widget.focusNode?.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    final focused = widget.focusNode?.hasFocus ?? false;
    if (focused != _inputFocused && mounted) {
      setState(() => _inputFocused = focused);
    }
  }

  @override
  void didUpdateWidget(covariant T3Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode?.removeListener(_onFocusChanged);
      widget.focusNode?.addListener(_onFocusChanged);
    }
    if (oldWidget.voiceService != widget.voiceService) {
      final oldService = oldWidget.voiceService ?? _ownedVoiceService;
      oldService?.removeListener(_onVoiceChanged);
      if (widget.voiceService != null) {
        _ownedVoiceService?.dispose();
        _ownedVoiceService = null;
      } else {
        _ownedVoiceService ??= AgentVoiceService();
      }
      _voice.addListener(_onVoiceChanged);
    }
  }

  @override
  void dispose() {
    widget.focusNode?.removeListener(_onFocusChanged);
    _voice.removeListener(_onVoiceChanged);
    _ownedVoiceService?.dispose();
    super.dispose();
  }

  static String _mergeBaseAndTranscript(String base, String transcript) {
    if (transcript.trim().isEmpty) return base;
    if (base.isEmpty) return transcript;
    if (base.endsWith(' ') || base.endsWith('\n')) {
      return '$base$transcript';
    }
    return '$base $transcript';
  }

  void _onVoiceChanged() {
    if (_voiceSessionBound && _voice.transcript != _lastAppliedTranscript) {
      _lastAppliedTranscript = _voice.transcript;
      if (_lastAppliedTranscript.isNotEmpty) {
        final merged =
            _mergeBaseAndTranscript(_baseTextBeforeVoice, _lastAppliedTranscript);
        widget.controller.value = TextEditingValue(
          text: merged,
          selection: TextSelection.collapsed(offset: merged.length),
        );
      }
    }
    if (_voiceSessionBound &&
        !_voice.isListening &&
        !_voice.isStarting &&
        !_voice.isTranscribing) {
      _voiceSessionBound = false;
    }
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _startVoice() async {
    FocusScope.of(context).unfocus();
    HapticFeedback.mediumImpact();
    _baseTextBeforeVoice = widget.controller.text;
    _lastAppliedTranscript = '';
    _voiceSessionBound = true;
    final started = await _voice.start();
    if (!started && mounted) {
      _voiceSessionBound = false;
      setState(() {});
    }
  }

  void _stopVoice() {
    HapticFeedback.lightImpact();
    if (_voice.isCaptureMode && _voice.isListening) {
      unawaited(_voice.finishCapture());
      return;
    }
    _voiceSessionBound = false;
    unawaited(_voice.stop(discardLateEvents: false));
  }

  void _cancelVoice() {
    HapticFeedback.lightImpact();
    _voiceSessionBound = false;
    final restored = _baseTextBeforeVoice;
    unawaited(_voice.cancel());
    widget.controller.value = TextEditingValue(
      text: restored,
      selection: TextSelection.collapsed(offset: restored.length),
    );
  }

  Future<void> _toggleVoiceLocale() async {
    HapticFeedback.selectionClick();
    if (_voice.isListening) {
      _baseTextBeforeVoice = widget.controller.text;
      _lastAppliedTranscript = '';
      _voiceSessionBound = true;
      final ok = await _voice.toggleLocale();
      if (!ok && mounted) {
        _voiceSessionBound = false;
        setState(() {});
      }
    } else {
      await _voice.toggleLocale();
    }
  }

  void _handleSend() {
    if (_voice.isListening || _voice.isStarting) {
      HapticFeedback.lightImpact();
      _voiceSessionBound = false;
      unawaited(_voice.stop(discardLateEvents: true));
    }
    final raw = widget.controller.text.trim();
    if (raw.isNotEmpty && !raw.startsWith('/')) {
      if (_aiosMode == _AiosComposerMode.fast) {
        widget.controller.text = '/fast $raw';
      } else if (_aiosMode == _AiosComposerMode.full) {
        widget.controller.text = '/aios $raw';
      }
    }
    widget.onSend();
  }

  void _cycleAiosMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _aiosMode = switch (_aiosMode) {
        _AiosComposerMode.auto => _AiosComposerMode.fast,
        _AiosComposerMode.fast => _AiosComposerMode.full,
        _AiosComposerMode.full => _AiosComposerMode.auto,
      };
    });
  }

  static String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).round()} KB';
    }
    return '$bytes B';
  }

  Future<bool> _pasteImageFromClipboard({bool showEmptyHint = false}) async {
    final images = await ClipboardImageHelper.readClipboardImages();
    if (images.isNotEmpty) {
      for (final img in images) {
        widget.state.addPendingAttachment(img);
      }
      HapticFeedback.lightImpact();
      return true;
    }
    if (showEmptyHint && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Clipboard hiện không có hình ảnh nào.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
    return false;
  }

  Future<void> _handleSmartPaste() async {
    final pastedImg = await _pasteImageFromClipboard();
    if (pastedImg) return;
    // Fallback to normal plain-text paste at the active cursor / selection
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final pasteText = data?.text;
    if (pasteText == null || pasteText.isEmpty) return;
    final val = widget.controller.value;
    final sel = val.selection;
    final start = sel.isValid ? sel.start : val.text.length;
    final end = sel.isValid ? sel.end : val.text.length;
    final nextText = val.text.replaceRange(start, end, pasteText);
    widget.controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + pasteText.length),
    );
  }

  Future<void> _showAttachPicker(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: T3Colors.surface(dialogCtx),
        title: const Text('Đính kèm tệp gửi Agent'),
        content: SizedBox(
          width: 390,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(
                  CupertinoIcons.doc_on_clipboard,
                  color: T3Colors.accent(dialogCtx),
                ),
                title: const Text('Dán ảnh từ Clipboard'),
                subtitle: Text(
                  Platform.isMacOS
                      ? 'Hoặc bấm trực tiếp Cmd+V trong khung chat'
                      : 'Hoặc bấm trực tiếp Ctrl+V trong khung chat',
                ),
                onTap: () async {
                  Navigator.of(dialogCtx).pop();
                  await _pasteImageFromClipboard(showEmptyHint: true);
                },
              ),
              const SizedBox(height: 4),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(CupertinoIcons.photo_on_rectangle),
                title: const Text('Chọn ảnh (PNG / JPG / WebP)'),
                subtitle: const Text('Gửi ảnh màn hình, thiết kế UI hoặc ảnh lỗi'),
                onTap: () async {
                  Navigator.of(dialogCtx).pop();
                  await _pickDesktopImages();
                },
              ),
              const SizedBox(height: 4),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(CupertinoIcons.folder),
                title: const Text('Chọn tệp bất kỳ (Code / PDF / Log)'),
                subtitle: const Text('Đính kèm mã nguồn, log, PDF hoặc tài liệu'),
                onTap: () async {
                  Navigator.of(dialogCtx).pop();
                  await _pickDocuments();
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDesktopImages() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.image,
      );
      if (files.isEmpty) return;
      for (final f in files) {
        final path = f.path;
        if (path == null || path.isEmpty) continue;
        final size = await File(path).length();
        widget.state.addPendingAttachment(
          AgentPendingAttachment(
            id: 'att_${DateTime.now().microsecondsSinceEpoch}_${f.name}',
            filename: f.name,
            localPath: path,
            sizeBytes: size,
            isImage: true,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _pickDocuments() async {
    try {
      final files = await FilePicker.pickFiles();
      if (files.isEmpty) return;
      for (final f in files) {
        final path = f.path;
        if (path == null || path.isEmpty) continue;
        final lower = f.name.toLowerCase();
        final isImg = lower.endsWith('.png') ||
            lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg') ||
            lower.endsWith('.webp') ||
            lower.endsWith('.gif') ||
            lower.endsWith('.heic');
        final size = await File(path).length();
        widget.state.addPendingAttachment(
          AgentPendingAttachment(
            id: 'att_${DateTime.now().microsecondsSinceEpoch}_${f.name}',
            filename: f.name,
            localPath: path,
            sizeBytes: size,
            isImage: isImg,
          ),
        );
      }
    } catch (_) {}
  }

  Widget _buildVoiceStatusBar(BuildContext context) {
    final red = T3Colors.redOf(context);
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final label = _voice.isStarting
        ? 'Đang bật micro…'
        : 'Đang nghe… ${_voice.formattedElapsed}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: T3Colors.elevated(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: red.withValues(alpha: 0.35), width: 0.9),
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: red,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            _VoiceWaveformBars(
              level: _voice.soundLevel,
              color: red,
              reducedMotion: reducedMotion,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: T3Colors.tabularDigits,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Semantics(
              button: true,
              label:
                  'Đổi ngôn ngữ nhận diện giọng nói, hiện tại ${_voice.shortLocaleLabel}',
              child: Material(
                color: T3Colors.surface(context),
                borderRadius: BorderRadius.circular(999),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _toggleVoiceLocale,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 34, minHeight: 30),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    alignment: Alignment.center,
                    child: Text(
                      _voice.shortLocaleLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: T3Colors.ink(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Semantics(
              button: true,
              label: 'Hủy ghi âm giọng nói',
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: _cancelVoice,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Text(
                    'Hủy',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            Semantics(
              button: true,
              label: 'Dừng ghi âm giọng nói',
              child: Material(
                color: red,
                borderRadius: BorderRadius.circular(999),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _stopVoice,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    child: Text(
                      'Xong',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVoiceErrorBanner(BuildContext context) {
    final msg = _voice.errorMessage;
    if (msg == null || msg.isEmpty) return const SizedBox.shrink();
    final amber = T3Colors.amberOf(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
        decoration: BoxDecoration(
          color: T3Colors.elevated(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: amber.withValues(alpha: 0.4), width: 0.9),
        ),
        child: Row(
          children: [
            Icon(
              CupertinoIcons.exclamationmark_triangle_fill,
              size: 16,
              color: amber,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                msg,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.3,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
            if (_voice.isPermissionError)
              TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: _voice.openSettings,
                child: Text(
                  'Cài đặt',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: T3Colors.accent(context),
                  ),
                ),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              tooltip: 'Đóng thông báo giọng nói',
              onPressed: _voice.clearError,
              icon: Icon(
                CupertinoIcons.xmark,
                size: 14,
                color: T3Colors.inkMuted(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final activeEngine = state.activeSession?.engine ?? state.selectedEngine;
    final engineStatus =
        state.engines.where((e) => e.id == activeEngine).firstOrNull;
    final models = engineStatus?.models ?? const <AgentModelOption>[];
    final profiles = engineStatus?.profiles ?? const <AgentProfileOption>[];
    final activeModelLabel = models
            .where((m) => m.id == state.selectedModelId)
            .firstOrNull
            ?.name ??
        activeEngine.displayName;
    final quotaBadge = state.compactQuotaBadgeLabel;
    final pillDisplayLabel =
        quotaBadge != null ? '$activeModelLabel • $quotaBadge' : activeModelLabel;
    final accent = T3Colors.accent(context);
    final isQueueMode = state.isRunning;
    final queueItems = state.activeQueuedPrompts;
    final attachments = state.pendingAttachments;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 40;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final showLiveStrip = widget.liveStatusLabel.isNotEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        2,
        16,
        keyboardOpen ? 6 : (bottomSafe > 0 ? 8 : 10),
      ),
      child: T3Colors.liquidGlass(
        context,
        borderRadius: BorderRadius.circular(14),
        padding: EdgeInsets.zero,
        borderColor: _inputFocused
            ? accent.withValues(alpha: 0.52)
            : (showLiveStrip ? accent.withValues(alpha: 0.34) : null),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Signature thin live-activity strip integrated right along the top edge of the Command Dock
            if (showLiveStrip) ...[
              if (!reduceMotion && state.isRunning)
                SizedBox(
                  height: 2,
                  child: LinearProgressIndicator(
                    backgroundColor: accent.withValues(alpha: 0.12),
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                ),
              Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.08),
                  border: Border(
                    bottom: BorderSide(
                      color: accent.withValues(alpha: 0.16),
                      width: 0.65,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    if (reduceMotion)
                      Icon(CupertinoIcons.sparkles, size: 11.5, color: accent)
                    else
                      SizedBox(
                        width: 10,
                        height: 10,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: accent,
                        ),
                      ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        widget.liveStatusLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: T3Colors.ink(context),
                        ),
                      ),
                    ),
                    if (state.isRunning)
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: widget.onStop,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.stop_fill,
                                size: 9.5,
                                color: T3Colors.redOf(context),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                'Dừng',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: T3Colors.redOf(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
            if (queueItems.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: T3Colors.elevated(context).withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.28),
                    width: 0.75,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(
                          CupertinoIcons.list_bullet_indent,
                          size: 13,
                          color: accent,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            state.isPromptQueuePaused
                                ? 'Hàng chờ tạm dừng (${queueItems.length})'
                                : 'Hàng chờ tự chạy tiếp (${queueItems.length})',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: T3Colors.ink(context),
                            ),
                          ),
                        ),
                        if (state.isPromptQueuePaused && !state.isRunning)
                          TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 22),
                              padding: const EdgeInsets.symmetric(horizontal: 7),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: state.resumePromptQueue,
                            child: Text(
                              'Chạy tiếp',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: accent,
                              ),
                            ),
                          ),
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 22),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: state.clearQueuedPrompts,
                          child: Text(
                            'Xóa hết',
                            style: TextStyle(
                              fontSize: 11,
                              color: T3Colors.inkMuted(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    for (var i = 0; i < queueItems.length; i++)
                      Padding(
                        padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
                        child: Row(
                          children: [
                            Container(
                              width: 18,
                              height: 18,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                '${i + 1}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                queueItems[i].displayLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: T3Colors.ink(context),
                                ),
                              ),
                            ),
                            if (!state.isRunning)
                              Tooltip(
                                message: 'Gửi ngay',
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(5),
                                  onTap: () => state.sendQueuedPromptNow(queueItems[i].id),
                                  child: Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Icon(
                                      CupertinoIcons.play_fill,
                                      size: 11,
                                      color: accent,
                                    ),
                                  ),
                                ),
                              ),
                            Tooltip(
                              message: 'Xóa khỏi hàng chờ',
                              child: InkWell(
                                borderRadius: BorderRadius.circular(5),
                                onTap: () => state.removeQueuedPrompt(queueItems[i].id),
                                child: Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: Icon(
                                    CupertinoIcons.xmark,
                                    size: 11.5,
                                    color: T3Colors.inkMuted(context),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            if (attachments.isNotEmpty)
              SizedBox(
                height: 62,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(bottom: 6),
                  itemCount: attachments.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final att = attachments[idx];
                    final hasFile = File(att.localPath).existsSync();
                    return Container(
                      padding: const EdgeInsets.fromLTRB(6, 4, 4, 4),
                      decoration: BoxDecoration(
                        color: T3Colors.elevated(context),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: T3Colors.border(context)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (att.isImage && hasFile)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Image.file(
                                File(att.localPath),
                                width: 38,
                                height: 38,
                                fit: BoxFit.cover,
                              ),
                            )
                          else
                            Icon(
                              att.isImage
                                  ? CupertinoIcons.photo
                                  : CupertinoIcons.doc_text_fill,
                              size: 20,
                              color: accent,
                            ),
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 120),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  att.filename,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: T3Colors.ink(context),
                                  ),
                                ),
                                Text(
                                  _formatSize(att.sizeBytes),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: T3Colors.inkMuted(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                            tooltip: 'Bỏ tệp',
                            onPressed: () => state.removePendingAttachment(att.id),
                            icon: Icon(
                              CupertinoIcons.xmark_circle_fill,
                              size: 16,
                              color: T3Colors.inkMuted(context),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            if (_voice.isListening || _voice.isStarting)
              _buildVoiceStatusBar(context)
            else if (_voice.errorMessage != null)
              _buildVoiceErrorBanner(context),
            Actions(
              actions: <Type, Action<Intent>>{
                PasteTextIntent: CallbackAction<PasteTextIntent>(
                  onInvoke: (_) {
                    unawaited(_handleSmartPaste());
                    return null;
                  },
                ),
              },
              child: Focus(
                onKeyEvent: (_, event) {
                  if (event is! KeyDownEvent) return KeyEventResult.ignored;
                  final pressed = HardwareKeyboard.instance.logicalKeysPressed;
                  final metaOrCtrl = pressed.contains(LogicalKeyboardKey.metaLeft) ||
                      pressed.contains(LogicalKeyboardKey.metaRight) ||
                      pressed.contains(LogicalKeyboardKey.controlLeft) ||
                      pressed.contains(LogicalKeyboardKey.controlRight);

                  if (metaOrCtrl && event.logicalKey == LogicalKeyboardKey.keyV) {
                    unawaited(_handleSmartPaste());
                    return KeyEventResult.handled;
                  }

                  final isEnter = event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.numpadEnter;
                  if (!isEnter) return KeyEventResult.ignored;

                  final shift = pressed.contains(LogicalKeyboardKey.shiftLeft) ||
                      pressed.contains(LogicalKeyboardKey.shiftRight);

                  if (metaOrCtrl || (widget.sendOnEnter && !shift)) {
                    _handleSend();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  controller: widget.controller,
                  focusNode: widget.focusNode,
                  minLines: 1,
                  maxLines: keyboardOpen ? 3 : 5,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  contextMenuBuilder: (ctx, editableTextState) {
                    final items = editableTextState.contextMenuButtonItems
                        .map((item) {
                      if (item.type == ContextMenuButtonType.paste) {
                        return ContextMenuButtonItem(
                          label: item.label ?? 'Dán',
                          type: ContextMenuButtonType.paste,
                          onPressed: () {
                            ContextMenuController.removeAny();
                            unawaited(_handleSmartPaste());
                          },
                        );
                      }
                      return item;
                    }).toList();
                    return AdaptiveTextSelectionToolbar.buttonItems(
                      anchors: editableTextState.contextMenuAnchors,
                      buttonItems: items,
                    );
                  },
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    letterSpacing: -0.05,
                    color: T3Colors.ink(context),
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    hintText: _voice.isListening
                        ? 'Đang nghe… nói yêu cầu cho Agent'
                        : (isQueueMode
                            ? 'Nhập yêu cầu tiếp theo — sẽ tự thêm vào hàng chờ…'
                            : (attachments.isNotEmpty
                                ? 'Thêm ghi chú hoặc nhấn Enter để gửi tệp…'
                                : 'Nhập câu hỏi của bạn… (Shift + Enter để xuống dòng)')),
                    hintStyle: TextStyle(
                      fontSize: 13.5,
                      color: T3Colors.inkMuted(context),
                    ),
                    prefixIcon: Padding(
                      padding: const EdgeInsets.only(left: 4, right: 2),
                      child: Icon(
                        CupertinoIcons.bolt_fill,
                        size: 14,
                        color: accent.withValues(alpha: 0.78),
                      ),
                    ),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 26,
                      minHeight: 24,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Divider(
              height: 1,
              color: T3Colors.border(context).withValues(alpha: 0.55),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                // Quick '+' attach trigger
                SizedBox(
                  width: 30,
                  height: 30,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: 'Đính kèm ảnh hoặc file (${Platform.isMacOS ? 'Cmd' : 'Ctrl'}+V)',
                    onPressed: state.isUploadingAttachments
                        ? null
                        : () => _showAttachPicker(context),
                    icon: Icon(
                      CupertinoIcons.plus,
                      size: 17,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                // Engine, Model & Token Quota Sheet trigger
                Flexible(
                  child: Semantics(
                    button: true,
                    label: 'Chọn Model, Engine và xem Quota: $pillDisplayLabel',
                    child: Material(
                      color: T3Colors.elevated(context),
                      borderRadius: BorderRadius.circular(10),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          FocusScope.of(context).unfocus();
                          showModelAndQuotaSheet(
                            context,
                            state: state,
                            accent: accent,
                          );
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 205, minHeight: 30),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    pillDisplayLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: T3Colors.tabularDigits,
                                      color: T3Colors.ink(context),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Icon(
                                  CupertinoIcons.chevron_down,
                                  size: 10.5,
                                  color: T3Colors.inkMuted(context),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // Explicit "Đính kèm" pill matching Studio mockup
                Material(
                  color: attachments.isNotEmpty
                      ? T3Colors.activePillBg(context)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: state.isUploadingAttachments
                        ? null
                        : () => _showAttachPicker(context),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 30),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.paperclip,
                            size: 13.5,
                            color: attachments.isNotEmpty
                                ? T3Colors.activePillFg(context)
                                : T3Colors.inkSecondary(context),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            attachments.isNotEmpty
                                ? 'Đính kèm (${attachments.length})'
                                : 'Đính kèm',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: attachments.isNotEmpty
                                  ? T3Colors.activePillFg(context)
                                  : T3Colors.inkSecondary(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                // Smart Intent Gate Mode Pill: AI-OS Tự động / Nhanh / Đầy đủ
                Tooltip(
                  message: switch (_aiosMode) {
                    _AiosComposerMode.auto =>
                      'AI-OS PRO Tự động: chat thường đi nhanh 0-token, việc code tự bật AI-OS PRO (bấm để đổi)',
                    _AiosComposerMode.fast =>
                      'Chế độ Nhanh (/fast): luôn bỏ qua AI-OS PRO để trả lời tức thì (bấm để đổi)',
                    _AiosComposerMode.full =>
                      'Chế độ AI-OS PRO (/aios): luôn tạo Task, kiểm soát ngân sách & QC Gate (bấm để đổi)',
                  },
                  child: Material(
                    color: switch (_aiosMode) {
                      _AiosComposerMode.auto => Colors.transparent,
                      _AiosComposerMode.fast =>
                        T3Colors.greenOf(context).withValues(alpha: 0.13),
                      _AiosComposerMode.full => T3Colors.activePillBg(context),
                    },
                    borderRadius: BorderRadius.circular(9),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _cycleAiosMode,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 30),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              switch (_aiosMode) {
                                _AiosComposerMode.auto =>
                                  CupertinoIcons.shield,
                                _AiosComposerMode.fast =>
                                  CupertinoIcons.bolt_fill,
                                _AiosComposerMode.full =>
                                  CupertinoIcons.shield_lefthalf_fill,
                              },
                              size: 13,
                              color: switch (_aiosMode) {
                                _AiosComposerMode.auto =>
                                  T3Colors.inkSecondary(context),
                                _AiosComposerMode.fast =>
                                  T3Colors.greenOf(context),
                                _AiosComposerMode.full =>
                                  T3Colors.activePillFg(context),
                              },
                            ),
                            const SizedBox(width: 4),
                            Text(
                              switch (_aiosMode) {
                                _AiosComposerMode.auto => 'AI-OS Tự động',
                                _AiosComposerMode.fast => 'Nhanh',
                                _AiosComposerMode.full => 'AI-OS PRO',
                              },
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: _aiosMode == _AiosComposerMode.auto
                                    ? FontWeight.w500
                                    : FontWeight.w600,
                                color: switch (_aiosMode) {
                                  _AiosComposerMode.auto =>
                                    T3Colors.inkSecondary(context),
                                  _AiosComposerMode.fast =>
                                    T3Colors.greenOf(context),
                                  _AiosComposerMode.full =>
                                    T3Colors.activePillFg(context),
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                if (activeEngine == AgentEngineId.hq)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Material(
                      color: T3Colors.elevated(context),
                      borderRadius: BorderRadius.circular(10),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => showHqAgentConfigSheet(
                          context,
                          state: state,
                          accent: accent,
                        ),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 30),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.slider_horizontal_3,
                                size: 13,
                                color: accent,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Custom API',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: T3Colors.ink(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (activeEngine == AgentEngineId.hermes)
                  PopupMenuButton<String>(
                    tooltip: 'Chọn Hermes Profile',
                    position: PopupMenuPosition.under,
                    offset: const Offset(0, 6),
                    onSelected: state.selectHermesProfile,
                    itemBuilder: (_) => (profiles.isEmpty
                            ? [const AgentProfileOption(id: 'default', name: 'Default')]
                            : profiles)
                        .map(
                          (p) => PopupMenuItem<String>(
                            value: p.id,
                            child: Row(
                              children: [
                                Icon(
                                  state.selectedHermesProfile == p.id
                                      ? CupertinoIcons.checkmark_circle_fill
                                      : CupertinoIcons.circle,
                                  size: 14,
                                  color: state.selectedHermesProfile == p.id ? accent : null,
                                ),
                                const SizedBox(width: 8),
                                Text(p.name),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 30),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: T3Colors.elevated(context),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            state.selectedHermesProfile,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: T3Colors.inkSecondary(context),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            CupertinoIcons.chevron_down,
                            size: 10,
                            color: T3Colors.inkMuted(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                const Spacer(),
                ValueListenableBuilder<int>(
                  valueListenable: state.metricsTick,
                  builder: (_, __, ___) => _CompactTelemetryPill(
                    state: state,
                    activeEngine: activeEngine,
                    activeModelId: state.selectedModelId,
                  ),
                ),
                const SizedBox(width: 6),
                if (!state.isUploadingAttachments) ...[
                  Semantics(
                    button: true,
                    label: _voice.isListening
                        ? 'Dừng nhập giọng nói'
                        : 'Nhập lệnh bằng giọng nói',
                    child: Tooltip(
                      message: _voice.isListening
                          ? 'Dừng nhận diện giọng nói'
                          : 'Nhập lệnh bằng giọng nói',
                      child: Material(
                        color: _voice.isListening
                            ? T3Colors.redOf(context)
                            : T3Colors.elevated(context),
                        borderRadius: BorderRadius.circular(10),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: _voice.isStarting
                              ? null
                              : (_voice.isListening ? _stopVoice : _startVoice),
                          child: SizedBox(
                            width: 30,
                            height: 30,
                            child: Icon(
                              _voice.isListening
                                  ? CupertinoIcons.mic_fill
                                  : CupertinoIcons.mic,
                              size: 15,
                              color: _voice.isListening
                                  ? Colors.white
                                  : T3Colors.inkSecondary(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                if (state.isUploadingAttachments)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                      ),
                    ),
                  )
                else ...[
                  if (state.isRunning) ...[
                    SizedBox(
                      width: 30,
                      height: 30,
                      child: IconButton.filled(
                        padding: EdgeInsets.zero,
                        style: IconButton.styleFrom(
                          backgroundColor: T3Colors.redOf(context),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        tooltip: 'Dừng tác vụ đang chạy',
                        onPressed: widget.onStop,
                        icon: const Icon(CupertinoIcons.stop_fill, size: 12.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Semantics(
                    button: true,
                    label: isQueueMode ? 'Thêm vào hàng chờ' : 'Gửi lệnh',
                    child: Tooltip(
                      message: isQueueMode
                          ? 'Đưa vào hàng chờ (tự chạy khi xong yêu cầu hiện tại)'
                          : 'Gửi lệnh',
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: state.isConnected
                              ? T3Colors.brandGradient(context)
                              : null,
                          color: state.isConnected
                              ? null
                              : T3Colors.amberOf(context),
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.28),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: _handleSend,
                            child: SizedBox(
                              width: 44,
                              height: 32,
                              child: Icon(
                                isQueueMode
                                    ? CupertinoIcons.text_append
                                    : CupertinoIcons.paperplane_fill,
                                size: 15,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Inline context-usage + tok/s pill replacing the old 24px extra footer bar.
/// Hovering displays the full breakdown (Total, Used, Remaining, Cache hit, Avg tok/s).
class _CompactTelemetryPill extends StatelessWidget {
  const _CompactTelemetryPill({
    required this.state,
    required this.activeEngine,
    required this.activeModelId,
  });

  final AgentState state;
  final AgentEngineId activeEngine;
  final String? activeModelId;

  static int _defaultContextFor(AgentEngineId engine, String? modelId) {
    final m = (modelId ?? '').toLowerCase();
    if (m.contains('gemini') ||
        m.contains('neon') ||
        m.contains('helium') ||
        m.contains('carbon') ||
        m.contains('hydrogen')) {
      return 1000000;
    }
    if (m.contains('claude') || m.contains('sonnet') || m.contains('opus')) {
      return 200000;
    }
    if (engine == AgentEngineId.antigravity) return 1000000;
    return 128000;
  }

  @override
  Widget build(BuildContext context) {
    final tel = state.activeSessionTelemetry;
    final live = state.liveTurnMetrics;
    final ctxWindow = tel?.contextWindowTokens ??
        _defaultContextFor(activeEngine, activeModelId);
    final ctxUsed = tel?.contextUsedTokens ?? 0;
    final ctxRemain = tel != null
        ? tel.contextRemainingTokens
        : (ctxWindow - ctxUsed).clamp(0, ctxWindow);
    final fraction = ctxWindow > 0 ? (ctxUsed / ctxWindow).clamp(0.0, 1.0) : 0.0;
    final pctLabel = (fraction * 100).toStringAsFixed(fraction < 0.1 ? 1 : 0);
    final sysAvgTps = state.systemAvgTps;
    final activeTps = (live != null && live.tokensPerSec > 0)
        ? live.tokensPerSec
        : (tel?.lastTurn?.tokensPerSec ?? 0.0);

    final barColor = fraction >= 0.88
        ? T3Colors.redOf(context)
        : fraction >= 0.70
            ? T3Colors.amberOf(context)
            : T3Colors.accent(context);

    final tooltipLines = <String>[
      'Tổng cửa sổ ngữ cảnh: ${formatCompactTokenCount(ctxWindow)} tokens',
      'Đã dùng: ${formatCompactTokenCount(ctxUsed)} ($pctLabel%) · Còn lại: ${formatCompactTokenCount(ctxRemain)}',
      if (tel != null) ...[
        'Tổng phiên: ↑ ${formatCompactTokenCount(tel.totalInputTokens)} in · ↓ ${formatCompactTokenCount(tel.totalOutputTokens)} out (${tel.turnsCount} lượt)',
        if (tel.totalCacheReadTokens > 0)
          'Cache hit: ${formatCompactTokenCount(tel.totalCacheReadTokens)} tokens',
      ],
      if (activeTps > 0) 'Tốc độ phiên: ${activeTps.toStringAsFixed(1)} tok/s',
      if (sysAvgTps > 0) 'TB hệ thống: ${sysAvgTps.toStringAsFixed(1)} tok/s',
    ].join('\n');

    return Tooltip(
      message: tooltipLines,
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
          color: T3Colors.elevated(context),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: T3Colors.border(context),
            width: 0.65,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 22,
              height: 4,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: fraction,
                  backgroundColor: T3Colors.border(context),
                  valueColor: AlwaysStoppedAnimation<Color>(barColor),
                ),
              ),
            ),
            const SizedBox(width: 5),
            Text(
              '$pctLabel%',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                fontFeatures: T3Colors.tabularDigits,
                color: fraction >= 0.70
                    ? barColor
                    : T3Colors.inkSecondary(context),
              ),
            ),
            if (activeTps > 0) ...[
              const SizedBox(width: 5),
              Text(
                '${activeTps.toStringAsFixed(0)}t/s',
                style: TextStyle(
                  fontSize: 11,
                  fontFeatures: T3Colors.tabularDigits,
                  color: live != null
                      ? T3Colors.greenOf(context)
                      : T3Colors.inkMuted(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VoiceWaveformBars extends StatelessWidget {
  const _VoiceWaveformBars({
    required this.level,
    required this.color,
    required this.reducedMotion,
  });

  final double level;
  final Color color;
  final bool reducedMotion;

  static const List<double> _weights = [0.45, 0.8, 1.0, 0.72, 0.5];

  @override
  Widget build(BuildContext context) {
    final normalized = level.clamp(0.0, 1.0);
    return SizedBox(
      height: 16,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: List.generate(_weights.length, (i) {
          final w = _weights[i];
          final height = reducedMotion
              ? (5.0 + 7.0 * w)
              : (4.0 + (12.0 * normalized * w)).clamp(4.0, 16.0);
          return Padding(
            padding: EdgeInsets.only(right: i == _weights.length - 1 ? 0 : 2),
            child: reducedMotion
                ? Container(
                    width: 2.6,
                    height: height,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  )
                : AnimatedContainer(
                    duration: const Duration(milliseconds: 80),
                    curve: Curves.easeOut,
                    width: 2.6,
                    height: height,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
          );
        }),
      ),
    );
  }
}
