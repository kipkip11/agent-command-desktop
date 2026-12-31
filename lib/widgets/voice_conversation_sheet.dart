import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import '../services/agent_voice_conversation_controller.dart';
import '../services/agent_voice_service.dart';
import 't3_theme.dart';

/// Opens the interactive two-way voice conversation sheet linked to [state].
Future<void> showVoiceConversationSheet(
  BuildContext context, {
  required AgentState state,
  AgentVoiceService? voiceService,
  AgentVoiceConversationController? controller,
}) {
  FocusScope.of(context).unfocus();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: T3Colors.canvas(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetCtx) => FractionallySizedBox(
      heightFactor: 0.92,
      child: VoiceConversationSheet(
        state: state,
        voiceService: voiceService,
        controller: controller,
      ),
    ),
  );
}

/// Interactive two-way voice dialogue UI where the user speaks commands,
/// the AI Agent listens, executes tools, asks for approvals, and speaks back.
class VoiceConversationSheet extends StatefulWidget {
  const VoiceConversationSheet({
    super.key,
    required this.state,
    this.voiceService,
    this.controller,
  });

  final AgentState state;
  final AgentVoiceService? voiceService;
  final AgentVoiceConversationController? controller;

  @override
  State<VoiceConversationSheet> createState() => _VoiceConversationSheetState();
}

class _VoiceConversationSheetState extends State<VoiceConversationSheet> {
  AgentVoiceConversationController? _ownedController;
  final ScrollController _transcriptScroll = ScrollController();
  final TextEditingController _quickTextCtrl = TextEditingController();
  bool _showQuickInput = false;
  int _lastTurnCount = 0;

  AgentVoiceConversationController get _ctrl =>
      widget.controller ?? _ownedController!;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _ownedController = AgentVoiceConversationController(
        agentState: widget.state,
        voiceService: widget.voiceService,
      );
    }
    _ctrl.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_ctrl.startSession());
      }
    });
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onControllerChanged);
    _transcriptScroll.dispose();
    _quickTextCtrl.dispose();
    if (_ownedController != null) {
      _ownedController!.dispose();
    } else {
      unawaited(_ctrl.endSession());
    }
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final count = _ctrl.turns.length;
    if (count != _lastTurnCount) {
      _lastTurnCount = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_transcriptScroll.hasClients) return;
        _transcriptScroll.animateTo(
          _transcriptScroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      });
    }
    setState(() {});
  }

  Future<void> _closeSheet() async {
    HapticFeedback.lightImpact();
    await _ctrl.endSession();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _submitQuickText() {
    final text = _quickTextCtrl.text.trim();
    if (text.isEmpty) return;
    _quickTextCtrl.clear();
    HapticFeedback.mediumImpact();
    unawaited(_ctrl.submitTextCommand(text));
  }

  void _showVoicePickerSheet(BuildContext context) {
    HapticFeedback.selectionClick();
    final voices = _ctrl.availableVoices;
    final currentId = _ctrl.selectedVoiceId;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: T3Colors.surface(context),
      builder: (sheetCtx) => SafeArea(
        child: DraggableScrollableSheet(
          initialChildSize: 0.65,
          minChildSize: 0.45,
          maxChildSize: 0.88,
          expand: false,
          builder: (_, scrollCtrl) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 2, 18, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Chọn giọng đọc AI Agent',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: T3Colors.ink(sheetCtx),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'VieNeu-TTS v3 Turbo (48kHz tự nhiên 3 miền, miễn phí trên Mac mini) · tự dự phòng sang Edge Neural & iOS.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: T3Colors.inkSecondary(sheetCtx),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: T3Colors.border(sheetCtx)),
              Expanded(
                child: ListView.separated(
                  controller: scrollCtrl,
                  itemCount: voices.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    indent: 18,
                    endIndent: 18,
                    color: T3Colors.border(sheetCtx),
                  ),
                  itemBuilder: (_, idx) {
                    final v = voices[idx];
                    final selected = v.id == currentId;
                    final badgeLabel = switch (v.provider) {
                      'vieneu' => '48kHz',
                      'edge' => 'Edge',
                      _ => 'iOS',
                    };
                    return ListTile(
                      selected: selected,
                      leading: Icon(
                        selected
                            ? CupertinoIcons.checkmark_circle_fill
                            : CupertinoIcons.waveform,
                        color: selected
                            ? T3Colors.greenOf(sheetCtx)
                            : T3Colors.inkSecondary(sheetCtx),
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              v.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: T3Colors.ink(sheetCtx),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: T3Colors.elevated(sheetCtx),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              badgeLabel,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: T3Colors.inkSecondary(sheetCtx),
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        v.subtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: T3Colors.inkSecondary(sheetCtx),
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Nghe thử giọng ${v.name}',
                        onPressed: () {
                          Navigator.of(sheetCtx).pop();
                          unawaited(_ctrl.selectVoice(v.id, preview: true));
                        },
                        icon: Icon(
                          CupertinoIcons.play_circle_fill,
                          size: 26,
                          color: T3Colors.accent(sheetCtx),
                        ),
                      ),
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        unawaited(_ctrl.selectVoice(v.id, preview: false));
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _handlePrimaryAction() {
    switch (_ctrl.phase) {
      case VoiceConversationPhase.listening:
        HapticFeedback.mediumImpact();
        if (_ctrl.isTranscribing) {
          return;
        }
        if (_ctrl.liveUserTranscript.trim().isNotEmpty || _ctrl.isCaptureMode) {
          unawaited(_ctrl.commitListeningNow());
        } else {
          unawaited(_ctrl.pause());
        }
        break;
      case VoiceConversationPhase.executing:
        HapticFeedback.mediumImpact();
        unawaited(_ctrl.stopExecution());
        break;
      case VoiceConversationPhase.speaking:
        HapticFeedback.mediumImpact();
        unawaited(_ctrl.bargeInAndListen());
        break;
      case VoiceConversationPhase.idle:
      case VoiceConversationPhase.awaitingApproval:
        HapticFeedback.mediumImpact();
        unawaited(_ctrl.beginListening());
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final phase = _ctrl.phase;
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final activeEngine =
        widget.state.activeSession?.engine ?? widget.state.selectedEngine;
    final hostName = widget.state.activeHost?.name ?? 'Gateway';
    final approval = _ctrl.activeApproval;

    final Color phaseColor = switch (phase) {
      VoiceConversationPhase.listening => T3Colors.redOf(context),
      VoiceConversationPhase.executing => T3Colors.amberOf(context),
      VoiceConversationPhase.awaitingApproval => T3Colors.amberOf(context),
      VoiceConversationPhase.speaking => T3Colors.greenOf(context),
      VoiceConversationPhase.idle => T3Colors.accent(context),
    };

    final String phaseTitle = switch (phase) {
      VoiceConversationPhase.listening => _ctrl.isTranscribing
          ? 'Đang nhận diện giọng nói…'
          : (approval != null ? 'Đang nghe xác nhận…' : 'Đang nghe bạn nói…'),
      VoiceConversationPhase.executing => 'AI Agent đang thực hiện…',
      VoiceConversationPhase.awaitingApproval => 'Cần bạn xác nhận',
      VoiceConversationPhase.speaking => 'AI Agent đang trả lời…',
      VoiceConversationPhase.idle => 'Sẵn sàng trao đổi',
    };

    final String phaseSubtitle = switch (phase) {
      VoiceConversationPhase.listening => _ctrl.isTranscribing
          ? 'Đang chuyển lời nói thành lệnh cho AI Agent…'
          : (approval != null
              ? 'Nói "Đồng ý" để thực hiện hoặc "Từ chối" để hủy'
              : 'Nói yêu cầu trực tiếp — tự động gửi khi bạn ngừng nói hoặc bấm "Gửi ngay"'),
      VoiceConversationPhase.executing => _ctrl.liveExecutionStatus,
      VoiceConversationPhase.awaitingApproval =>
        approval?.title ?? 'Xác nhận thao tác để Agent tiếp tục',
      VoiceConversationPhase.speaking => _ctrl.isSynthesizingSpeech
          ? 'Đang tạo giọng nói ${_ctrl.selectedVoiceName}…'
          : 'Chạm nút giữa bất kỳ lúc nào để ngắt lời và nói tiếp',
      VoiceConversationPhase.idle =>
        _ctrl.statusHint ?? 'Chạm nút micro bên dưới để bắt đầu trao đổi',
    };

    final bool canSendCapturedNow =
        _ctrl.liveUserTranscript.trim().isNotEmpty || _ctrl.isCaptureMode;

    final IconData primaryIcon = switch (phase) {
      VoiceConversationPhase.listening => _ctrl.isTranscribing
          ? CupertinoIcons.hourglass
          : (canSendCapturedNow
              ? CupertinoIcons.arrow_up
              : CupertinoIcons.pause_fill),
      VoiceConversationPhase.executing => CupertinoIcons.stop_fill,
      VoiceConversationPhase.speaking => CupertinoIcons.mic_fill,
      VoiceConversationPhase.idle ||
      VoiceConversationPhase.awaitingApproval =>
        CupertinoIcons.mic_fill,
    };

    final String primaryLabel = switch (phase) {
      VoiceConversationPhase.listening => _ctrl.isTranscribing
          ? 'Đang nhận diện…'
          : (canSendCapturedNow ? 'Gửi ngay' : 'Tạm dừng'),
      VoiceConversationPhase.executing => 'Dừng',
      VoiceConversationPhase.speaking => 'Ngắt & Nói',
      VoiceConversationPhase.idle ||
      VoiceConversationPhase.awaitingApproval =>
        'Nói ngay',
    };

    final Color primaryBg = switch (phase) {
      VoiceConversationPhase.executing => T3Colors.red,
      VoiceConversationPhase.listening => canSendCapturedNow
          ? T3Colors.accent(context)
          : T3Colors.redOf(context),
      VoiceConversationPhase.speaking => T3Colors.accent(context),
      VoiceConversationPhase.idle ||
      VoiceConversationPhase.awaitingApproval =>
        T3Colors.accent(context),
    };

    final Color primaryFg = switch (phase) {
      VoiceConversationPhase.executing => Colors.white,
      VoiceConversationPhase.listening => canSendCapturedNow
          ? T3Colors.onAccent(context)
          : Colors.white,
      VoiceConversationPhase.speaking => T3Colors.onAccent(context),
      VoiceConversationPhase.idle ||
      VoiceConversationPhase.awaitingApproval =>
        T3Colors.onAccent(context),
    };

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
        child: Column(
          children: [
            // Drag indicator
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: T3Colors.inkMuted(context).withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 12),

            // Top bar
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hội thoại AI Agent',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: T3Colors.ink(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$hostName · ${activeEngine.displayName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: T3Colors.inkSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
                // VI / EN toggle
                Semantics(
                  button: true,
                  label:
                      'Đổi ngôn ngữ hội thoại, hiện tại ${_ctrl.shortLocaleLabel}',
                  child: Material(
                    color: T3Colors.elevated(context),
                    borderRadius: BorderRadius.circular(999),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        unawaited(_ctrl.toggleLocale());
                      },
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 40,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        child: Text(
                          _ctrl.shortLocaleLabel,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: T3Colors.ink(context),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // Quick text input toggle (always useful when mic is unavailable or in quiet rooms)
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip: (_showQuickInput || _ctrl.isNoMicError)
                        ? 'Ẩn ô nhập nhanh bằng chữ'
                        : 'Nhập nhanh bằng chữ (AI vẫn đọc trả lời)',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() => _showQuickInput = !_showQuickInput);
                    },
                    icon: Icon(
                      CupertinoIcons.keyboard,
                      size: 20,
                      color: (_showQuickInput || _ctrl.isNoMicError)
                          ? T3Colors.accent(context)
                          : T3Colors.inkMuted(context),
                    ),
                  ),
                ),
                // Auto-speak toggle
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip: _ctrl.autoSpeakReplies
                        ? 'Tắt giọng đọc phản hồi của Agent'
                        : 'Bật giọng đọc phản hồi của Agent',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      unawaited(_ctrl.toggleAutoSpeak());
                    },
                    icon: Icon(
                      _ctrl.autoSpeakReplies
                          ? CupertinoIcons.speaker_2_fill
                          : CupertinoIcons.speaker_slash_fill,
                      size: 20,
                      color: _ctrl.autoSpeakReplies
                          ? T3Colors.ink(context)
                          : T3Colors.inkMuted(context),
                    ),
                  ),
                ),
                // Close button
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip: 'Đóng hội thoại giọng nói',
                    onPressed: _closeSheet,
                    icon: Icon(
                      CupertinoIcons.xmark_circle_fill,
                      size: 24,
                      color: T3Colors.inkMuted(context),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // Expressive voice selector pill
            Semantics(
              button: true,
              label: 'Chọn giọng đọc AI Agent, hiện tại ${_ctrl.selectedVoiceName}',
              child: Material(
                color: T3Colors.elevated(context),
                borderRadius: BorderRadius.circular(999),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _showVoicePickerSheet(context),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 38),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.sparkles,
                          size: 14,
                          color: T3Colors.greenOf(context),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Giọng: ${_ctrl.selectedVoiceName}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: T3Colors.ink(context),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          CupertinoIcons.chevron_down,
                          size: 12,
                          color: T3Colors.inkMuted(context),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 10),

            // Center interactive Voice Orb
            GestureDetector(
              onTap: _handlePrimaryAction,
              child: _VoiceInteractionOrb(
                phase: phase,
                color: phaseColor,
                soundLevel: _ctrl.soundLevel,
                reducedMotion: reducedMotion,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              phaseTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: T3Colors.ink(context),
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                phaseSubtitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.35,
                  color: T3Colors.inkSecondary(context),
                ),
              ),
            ),

            const SizedBox(height: 14),

            // Voice error card if mic / permission fails
            if (_ctrl.voiceErrorMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                decoration: BoxDecoration(
                  color: T3Colors.elevated(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: T3Colors.amberOf(context).withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _ctrl.isNoMicError
                          ? CupertinoIcons.mic_slash_fill
                          : CupertinoIcons.exclamationmark_triangle_fill,
                      size: 16,
                      color: T3Colors.amberOf(context),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _ctrl.voiceErrorMessage!,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: T3Colors.ink(context),
                        ),
                      ),
                    ),
                    if (_ctrl.isNoMicError)
                      TextButton(
                        onPressed: () => unawaited(_ctrl.beginListening()),
                        child: const Text('Thử lại Micro'),
                      ),
                    if (_ctrl.isPermissionError)
                      TextButton(
                        onPressed: _ctrl.openSettings,
                        child: const Text('Cài đặt'),
                      ),
                  ],
                ),
              ),

            // Interactive Approval card (voice + tap)
            if (approval != null)
              _VoiceApprovalCard(
                approval: approval,
                onApprove: () {
                  HapticFeedback.mediumImpact();
                  unawaited(_ctrl.respondToActiveApproval(allow: true));
                },
                onReject: () {
                  HapticFeedback.lightImpact();
                  unawaited(_ctrl.respondToActiveApproval(allow: false));
                },
              ),

            // Live conversation transcript panel
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: T3Colors.surface(context),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: T3Colors.border(context),
                    width: 0.75,
                  ),
                ),
                child: _buildTranscriptContent(context, phaseColor),
              ),
            ),

            if (_showQuickInput || _ctrl.isNoMicError) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _quickTextCtrl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _submitQuickText(),
                      style: TextStyle(
                        fontSize: 14,
                        color: T3Colors.ink(context),
                      ),
                      decoration: InputDecoration(
                        hintText: _ctrl.isNoMicError
                            ? 'Nhập câu hỏi để AI trả lời bằng giọng nói…'
                            : 'Gõ nhanh tin nhắn cho AI Agent…',
                        hintStyle: TextStyle(
                          fontSize: 13.5,
                          color: T3Colors.inkMuted(context),
                        ),
                        isDense: true,
                        filled: true,
                        fillColor: T3Colors.surface(context),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: T3Colors.border(context),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: T3Colors.border(context),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _ctrl.phase == VoiceConversationPhase.executing
                        ? null
                        : _submitQuickText,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      backgroundColor: T3Colors.accent(context),
                      foregroundColor: T3Colors.onAccent(context),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(CupertinoIcons.arrow_up, size: 16),
                    label: const Text('Gửi'),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 14),

            // Bottom 3-button control dock
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _DockSecondaryButton(
                  icon: CupertinoIcons.arrow_2_circlepath,
                  label: _ctrl.handsFreeLoop ? 'Tự nghe: Bật' : 'Tự nghe: Tắt',
                  semanticsLabel: _ctrl.handsFreeLoop
                      ? 'Tắt chế độ tự động nghe tiếp'
                      : 'Bật chế độ tự động nghe tiếp',
                  active: _ctrl.handsFreeLoop,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    _ctrl.toggleHandsFree();
                  },
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      button: true,
                      label: primaryLabel,
                      child: Material(
                        color: primaryBg,
                        shape: const CircleBorder(),
                        elevation: 2,
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: _handlePrimaryAction,
                          child: SizedBox(
                            width: 72,
                            height: 72,
                            child: Icon(
                              primaryIcon,
                              size: 28,
                              color: primaryFg,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      primaryLabel,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: T3Colors.ink(context),
                      ),
                    ),
                  ],
                ),
                _DockSecondaryButton(
                  icon: CupertinoIcons.phone_down_fill,
                  label: 'Kết thúc',
                  semanticsLabel: 'Kết thúc hội thoại giọng nói',
                  destructive: true,
                  onTap: _closeSheet,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTranscriptContent(BuildContext context, Color phaseColor) {
    final turns = _ctrl.turns;
    final liveDraft = _ctrl.liveUserTranscript.trim();
    final streamingAssistant = _latestStreamingAssistantText();

    if (turns.isEmpty && liveDraft.isEmpty && streamingAssistant.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Nói trực tiếp yêu cầu của bạn.\nAI Agent sẽ lắng nghe, thực hiện tác vụ trên máy chủ và trao đổi kết quả lại bằng giọng nói.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: T3Colors.inkMuted(context),
            ),
          ),
        ),
      );
    }

    return ListView(
      controller: _transcriptScroll,
      children: [
        for (final turn in turns) ...[
          _TranscriptTurnTile(turn: turn),
          const SizedBox(height: 10),
        ],
        if (liveDraft.isNotEmpty) ...[
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 280),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: phaseColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: phaseColor.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                liveDraft,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.38,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (streamingAssistant.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 300),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: T3Colors.elevated(context),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                streamingAssistant,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: T3Colors.inkSecondary(context),
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _latestStreamingAssistantText() {
    if (_ctrl.phase != VoiceConversationPhase.executing) return '';
    final last = widget.state.timeline.lastOrNull;
    if (last != null &&
        last.role == AgentTimelineRole.assistant &&
        last.content.trim().isNotEmpty) {
      return last.content.trim();
    }
    return '';
  }
}

class _VoiceInteractionOrb extends StatelessWidget {
  const _VoiceInteractionOrb({
    required this.phase,
    required this.color,
    required this.soundLevel,
    required this.reducedMotion,
  });

  final VoiceConversationPhase phase;
  final Color color;
  final double soundLevel;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    final normalized = soundLevel.clamp(0.0, 1.0);
    final outerSize = reducedMotion
        ? 112.0
        : switch (phase) {
            VoiceConversationPhase.listening => 104.0 + (normalized * 28.0),
            VoiceConversationPhase.speaking => 118.0,
            VoiceConversationPhase.executing => 114.0,
            VoiceConversationPhase.awaitingApproval => 114.0,
            VoiceConversationPhase.idle => 102.0,
          };

    final IconData icon = switch (phase) {
      VoiceConversationPhase.listening => CupertinoIcons.mic_fill,
      VoiceConversationPhase.executing => CupertinoIcons.sparkles,
      VoiceConversationPhase.awaitingApproval =>
        CupertinoIcons.exclamationmark_shield_fill,
      VoiceConversationPhase.speaking => CupertinoIcons.waveform,
      VoiceConversationPhase.idle => CupertinoIcons.mic,
    };

    return SizedBox(
      width: 136,
      height: 136,
      child: Center(
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedContainer(
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 110),
              curve: Curves.easeOut,
              width: outerSize,
              height: outerSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.14),
                border: Border.all(
                  color: color.withValues(alpha: 0.35),
                  width: 1.5,
                ),
              ),
            ),
            Container(
              width: 82,
              height: 82,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: phase == VoiceConversationPhase.idle
                    ? T3Colors.elevated(context)
                    : color,
                boxShadow: T3Colors.quietShadow(context),
              ),
              child: Icon(
                icon,
                size: 32,
                color: phase == VoiceConversationPhase.idle
                    ? T3Colors.ink(context)
                    : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VoiceApprovalCard extends StatelessWidget {
  const _VoiceApprovalCard({
    required this.approval,
    required this.onApprove,
    required this.onReject,
  });

  final AgentPendingApproval approval;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final amber = T3Colors.amberOf(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: T3Colors.surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: amber.withValues(alpha: 0.55), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.exclamationmark_shield_fill,
                size: 16,
                color: amber,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  approval.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: T3Colors.ink(context),
                  ),
                ),
              ),
            ],
          ),
          if (approval.description.trim().isNotEmpty ||
              approval.command.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              approval.description.trim().isNotEmpty
                  ? approval.description.trim()
                  : approval.command.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: T3Colors.inkSecondary(context),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: T3Colors.redOf(context),
                    side: BorderSide(
                      color: T3Colors.redOf(context).withValues(alpha: 0.45),
                    ),
                  ),
                  onPressed: onReject,
                  child: const Text('Từ chối'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    backgroundColor: T3Colors.greenOf(context),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: onApprove,
                  child: const Text('Đồng ý'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TranscriptTurnTile extends StatelessWidget {
  const _TranscriptTurnTile({required this.turn});

  final VoiceDialogueTurn turn;

  @override
  Widget build(BuildContext context) {
    if (turn.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 280),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: T3Colors.userBubble(context),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            turn.text,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.38,
              color: T3Colors.ink(context),
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: turn.isSystemNotice
              ? T3Colors.amberOf(context).withValues(alpha: 0.12)
              : T3Colors.elevated(context),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          turn.text,
          style: TextStyle(
            fontSize: 14,
            height: 1.42,
            color: T3Colors.ink(context),
          ),
        ),
      ),
    );
  }
}

class _DockSecondaryButton extends StatelessWidget {
  const _DockSecondaryButton({
    required this.icon,
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
    this.active = false,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;
  final bool active;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final bg = destructive
        ? T3Colors.red
        : (active ? T3Colors.activeWash(context) : T3Colors.elevated(context));
    final fg = destructive
        ? Colors.white
        : (active ? T3Colors.ink(context) : T3Colors.inkSecondary(context));

    return SizedBox(
      width: 92,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            label: semanticsLabel,
            child: Material(
              color: bg,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: Icon(icon, size: 22, color: fg),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: T3Colors.inkSecondary(context),
            ),
          ),
        ],
      ),
    );
  }
}
