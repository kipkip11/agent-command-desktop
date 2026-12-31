import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/agent_models.dart';
import 'agent_speech_formatter.dart';
import 'agent_state.dart';
import 'agent_voice_service.dart';

/// Current phase of the two-way interactive voice session between user and AI Agent.
enum VoiceConversationPhase {
  idle,
  listening,
  executing,
  awaitingApproval,
  speaking,
}

/// One conversational turn shown in the live voice overlay transcript.
class VoiceDialogueTurn {
  const VoiceDialogueTurn({
    required this.isUser,
    required this.text,
    this.isSystemNotice = false,
  });

  final bool isUser;
  final String text;
  final bool isSystemNotice;
}

/// Orchestrates continuous two-way voice interaction:
/// User speaks -> auto-send on silence -> Agent executes (with voice approvals) ->
/// Agent speaks cleaned reply -> auto-resumes listening (hands-free loop).
class AgentVoiceConversationController extends ChangeNotifier {
  AgentVoiceConversationController({
    required this.agentState,
    AgentVoiceService? voiceService,
    this.silenceAutoSendDuration = const Duration(milliseconds: 1800),
    this.postSpeechListenDelay = const Duration(milliseconds: 250),
    bool initialHandsFreeLoop = true,
    bool initialAutoSpeakReplies = true,
  })  : _voice = voiceService ?? AgentVoiceService(),
        _ownsVoiceService = voiceService == null,
        _handsFreeLoop = initialHandsFreeLoop,
        _autoSpeakReplies = initialAutoSpeakReplies {
    _voice.addListener(_onVoiceChanged);
    agentState.addListener(_onAgentStateChanged);
    agentState.streamTick.addListener(_onAgentStreamTick);
  }

  final AgentState agentState;
  final AgentVoiceService _voice;
  final bool _ownsVoiceService;
  final Duration silenceAutoSendDuration;
  final Duration postSpeechListenDelay;

  VoiceConversationPhase _phase = VoiceConversationPhase.idle;
  bool _handsFreeLoop;
  bool _autoSpeakReplies;
  bool _disposed = false;
  bool _observedRunning = false;
  bool _sendingPrompt = false;
  int _flowSeq = 0;

  String _liveUserTranscript = '';
  String _lastUserUtterance = '';
  String _lastAgentReply = '';
  String _activeSpokenText = '';
  String? _statusHint;
  String? _baselineAssistantId;
  int _baselineAssistantLength = 0;
  int _baselineTimelineLength = 0;

  AgentPendingApproval? _activeApproval;
  final Set<String> _announcedApprovalIds = <String>{};
  final List<VoiceDialogueTurn> _turns = <VoiceDialogueTurn>[];

  Timer? _silenceTimer;

  List<AgentVoiceOption> _availableVoices = kDefaultExpressiveVoices;
  bool _isSynthesizingSpeech = false;

  AgentVoiceService get voiceService => _voice;
  VoiceConversationPhase get phase => _phase;
  bool get handsFreeLoop => _handsFreeLoop;
  bool get autoSpeakReplies => _autoSpeakReplies;
  bool get isSynthesizingSpeech => _isSynthesizingSpeech;
  String get selectedVoiceId => agentState.selectedTtsVoiceId;
  List<AgentVoiceOption> get availableVoices => _availableVoices;
  AgentVoiceOption get selectedVoiceOption => _availableVoices
      .where((v) => v.id == selectedVoiceId)
      .firstOrNull ??
      kDefaultExpressiveVoices.first;
  String get selectedVoiceName => selectedVoiceOption.name;
  String get liveUserTranscript => _liveUserTranscript;
  String get lastUserUtterance => _lastUserUtterance;
  String get lastAgentReply => _lastAgentReply;
  String get activeSpokenText => _activeSpokenText;
  String? get statusHint => _statusHint;
  AgentPendingApproval? get activeApproval => _activeApproval;
  List<VoiceDialogueTurn> get turns => List.unmodifiable(_turns);
  double get soundLevel => _voice.soundLevel;
  bool get isTranscribing => _voice.isTranscribing;
  bool get isCaptureMode => _voice.isCaptureMode;
  String get shortLocaleLabel => _voice.shortLocaleLabel;
  String? get voiceErrorMessage => _voice.errorMessage;
  bool get isPermissionError => _voice.isPermissionError;
  bool get isNoMicError => _voice.isNoMicError;

  String get liveExecutionStatus {
    final label = agentState.liveActivityLabel;
    if (label.isNotEmpty) return label;
    return 'Agent đang thực hiện yêu cầu…';
  }

  /// Enters interactive voice mode and begins listening immediately unless an
  /// approval or running task is already active.
  Future<void> startSession() async {
    if (_disposed) return;
    _snapshotAssistantBaseline();
    unawaited(_refreshVoices());

    final pending = _findRelevantApproval();
    if (pending != null) {
      await _enterApprovalFlow(pending);
      return;
    }

    if (agentState.isRunning) {
      _observedRunning = true;
      _setPhase(VoiceConversationPhase.executing);
      return;
    }

    await beginListening();
  }

  /// Starts capturing the user's voice command (or approval decision).
  /// Interrupts any ongoing TTS playback (barge-in).
  Future<bool> beginListening() async {
    if (_disposed) return false;
    final seq = ++_flowSeq;
    _cancelSilenceTimer();

    if (_voice.isSpeaking) {
      await _voice.stopSpeaking();
      if (_disposed || seq != _flowSeq) return false;
    }

    _liveUserTranscript = '';
    _statusHint = null;
    _setPhase(VoiceConversationPhase.listening);

    final started = await _voice.start();
    if (_disposed || seq != _flowSeq) return false;
    if (!started) {
      _setPhase(VoiceConversationPhase.idle);
      return false;
    }
    return true;
  }

  /// Commits the currently captured voice transcript immediately without waiting
  /// for the silence debounce timer.
  Future<void> commitListeningNow() async {
    if (_disposed) return;
    if (_phase != VoiceConversationPhase.listening) return;

    final spoken = (_liveUserTranscript.isNotEmpty
            ? _liveUserTranscript
            : _voice.transcript)
        .trim();

    // In Windows capture mode (native mic -> Gateway Whisper STT), stop capture and
    // let the transcription finish when no transcript text has arrived yet.
    if (spoken.isEmpty && _voice.isCaptureMode && _voice.isListening) {
      if (!_voice.isTranscribing) {
        await _voice.finishCapture();
      }
      return;
    }

    final seq = ++_flowSeq;
    _cancelSilenceTimer();

    // Leave listening phase and clear draft BEFORE stopping mic so synchronous
    // notifications from `_voice.stop()` cannot re-enter `commitListeningNow()`.
    _liveUserTranscript = '';
    if (spoken.isEmpty) {
      _setPhase(
        _activeApproval != null
            ? VoiceConversationPhase.awaitingApproval
            : VoiceConversationPhase.idle,
      );
      await _voice.stop(discardLateEvents: true);
      return;
    }

    _setPhase(
      _activeApproval != null
          ? VoiceConversationPhase.awaitingApproval
          : VoiceConversationPhase.executing,
    );
    await _voice.stop(discardLateEvents: true);
    if (_disposed || seq != _flowSeq) return;

    if (_activeApproval != null) {
      await _handleSpokenApprovalDecision(spoken, seq);
      return;
    }

    await _submitUserCommand(spoken, seq);
  }

  /// Interrupts Agent speech (barge-in) and immediately listens to the user.
  Future<void> bargeInAndListen() async {
    if (_disposed) return;
    await beginListening();
  }

  /// Pauses listening or speaking without closing the voice session.
  Future<void> pause() async {
    if (_disposed) return;
    _flowSeq += 1;
    _cancelSilenceTimer();
    _liveUserTranscript = '';
    _setPhase(
      _activeApproval != null
          ? VoiceConversationPhase.awaitingApproval
          : VoiceConversationPhase.idle,
    );
    if (_voice.isListening || _voice.isStarting) {
      await _voice.cancel();
    }
    if (_voice.isSpeaking) {
      await _voice.stopSpeaking();
    }
  }

  /// Stops an active Agent execution run cleanly.
  Future<void> stopExecution() async {
    if (_disposed) return;
    _flowSeq += 1;
    _observedRunning = false;
    _sendingPrompt = false;
    await agentState.stopActiveRun();
    if (!_disposed) {
      _statusHint = 'Đã dừng tác vụ của Agent.';
      _setPhase(VoiceConversationPhase.idle);
    }
  }

  /// Responds to the currently active approval request via button tap or voice.
  Future<void> respondToActiveApproval({required bool allow}) async {
    final approval = _activeApproval ?? _findRelevantApproval();
    if (_disposed || approval == null) return;

    final seq = ++_flowSeq;
    _cancelSilenceTimer();
    _liveUserTranscript = '';
    _activeApproval = null;
    _turns.add(
      VoiceDialogueTurn(
        isUser: true,
        text: allow ? 'Đồng ý thực hiện thao tác.' : 'Từ chối thao tác.',
      ),
    );
    _statusHint = allow ? 'Đã duyệt — Agent đang tiếp tục…' : 'Đã từ chối thao tác.';
    _observedRunning = true;
    _setPhase(VoiceConversationPhase.executing);

    if (_voice.isListening || _voice.isStarting) {
      await _voice.cancel();
    }
    if (_voice.isSpeaking) {
      await _voice.stopSpeaking();
    }
    if (_disposed || seq != _flowSeq) return;

    await agentState.respondApproval(
      approval,
      allow ? 'allow_once' : 'reject',
    );
    if (_disposed || seq != _flowSeq) return;

    if (!agentState.isRunning) {
      await _handleExecutionFinished(seq);
    }
  }

  void toggleHandsFree() {
    _handsFreeLoop = !_handsFreeLoop;
    _notify();
  }

  Future<void> toggleAutoSpeak() async {
    _autoSpeakReplies = !_autoSpeakReplies;
    if (!_autoSpeakReplies && _voice.isSpeaking) {
      _flowSeq += 1;
      await _voice.stopSpeaking();
      if (!_disposed && _phase == VoiceConversationPhase.speaking) {
        _setPhase(VoiceConversationPhase.idle);
      }
    }
    _notify();
  }

  Future<void> toggleLocale() async {
    if (_disposed) return;
    final wasListening = _phase == VoiceConversationPhase.listening;
    if (wasListening) {
      await pause();
      await _voice.toggleLocale();
      if (!_disposed) {
        await beginListening();
      }
      return;
    }
    await _voice.toggleLocale();
    _notify();
  }

  Future<void> selectVoice(String voiceId, {bool preview = false}) async {
    if (_disposed) return;
    await agentState.selectTtsVoice(voiceId);
    _notify();
    if (preview) {
      final seq = ++_flowSeq;
      _cancelSilenceTimer();
      if (_voice.isListening || _voice.isStarting) {
        await _voice.cancel();
      }
      if (_voice.isSpeaking) {
        await _voice.stopSpeaking();
      }
      if (_disposed || seq != _flowSeq) return;
      final sample = _voice.localeId.toLowerCase().startsWith('en')
          ? 'Hi! I am your AI Agent, ready to help you right away.'
          : 'Xin chào bạn! Mình là trợ lý AI Agent, rất vui được đồng hành cùng bạn.';
      _activeSpokenText = sample;
      _setPhase(VoiceConversationPhase.speaking);
      await _speakOut(sample, seq: seq);
      if (_disposed || seq != _flowSeq) return;
      _activeSpokenText = '';
      if (_handsFreeLoop && !_voice.isNoMicError) {
        await Future<void>.delayed(postSpeechListenDelay);
        if (_disposed || seq != _flowSeq) return;
        await beginListening();
      } else {
        _setPhase(VoiceConversationPhase.idle);
      }
    }
  }

  Future<void> _refreshVoices() async {
    final remote = await agentState.fetchTtsVoices();
    if (_disposed || remote.isEmpty) return;
    final parsed = remote
        .map(AgentVoiceOption.fromJson)
        .where((v) => v.id.isNotEmpty)
        .toList();
    if (parsed.isEmpty) return;
    if (!parsed.any((v) => v.id == 'ios:native')) {
      parsed.add(kDefaultExpressiveVoices.last);
    }
    _availableVoices = parsed;
    _notify();
  }

  Future<bool> _speakOut(String text, {required int seq}) async {
    if (_disposed || seq != _flowSeq) return false;
    _isSynthesizingSpeech = true;
    _notify();
    try {
      return await _voice.speakExpressive(
        text,
        voiceId: selectedVoiceId,
        localeId: _voice.localeId,
        synthesizeRemote: (t, v, loc) async {
          final bytes = await agentState.synthesizeSpeech(
            text: t,
            voice: v,
            locale: loc,
          );
          if (_disposed || seq != _flowSeq) return null;
          _isSynthesizingSpeech = false;
          _notify();
          return bytes;
        },
      );
    } finally {
      if (_isSynthesizingSpeech) {
        _isSynthesizingSpeech = false;
        _notify();
      }
    }
  }

  Future<void> openSettings() => _voice.openSettings();

  /// Ends the voice conversation and releases microphone and speaker immediately.
  Future<void> endSession() async {
    _flowSeq += 1;
    _cancelSilenceTimer();
    _observedRunning = false;
    _sendingPrompt = false;
    _liveUserTranscript = '';
    _activeSpokenText = '';
    _setPhase(VoiceConversationPhase.idle);
    if (_voice.isListening || _voice.isStarting) {
      await _voice.cancel();
    }
    if (_voice.isSpeaking) {
      await _voice.stopSpeaking();
    }
  }

  /// Submits a typed command directly inside the voice conversation sheet
  /// (fallback when the Mac/PC has no microphone attached or user prefers typing)
  /// while keeping full VieNeu-TTS spoken AI replies active.
  Future<void> submitTextCommand(String text) async {
    final trimmed = text.trim();
    if (_disposed || trimmed.isEmpty) return;
    final seq = ++_flowSeq;
    _cancelSilenceTimer();
    _liveUserTranscript = '';

    if (_voice.isListening || _voice.isStarting) {
      await _voice.cancel();
    }
    if (_voice.isSpeaking) {
      await _voice.stopSpeaking();
    }
    if (_disposed || seq != _flowSeq) return;

    if (_activeApproval != null) {
      await _handleSpokenApprovalDecision(trimmed, seq);
      return;
    }

    await _submitUserCommand(trimmed, seq);
  }

  Future<void> _submitUserCommand(String text, int seq) async {
    _lastUserUtterance = text;
    _statusHint = null;
    _turns.add(VoiceDialogueTurn(isUser: true, text: text));
    _snapshotAssistantBaseline();
    _sendingPrompt = true;
    _observedRunning = true;
    _setPhase(VoiceConversationPhase.executing);

    await agentState.sendPrompt(text);
    if (_disposed || seq != _flowSeq) return;
    _sendingPrompt = false;

    final pending = _findRelevantApproval();
    if (pending != null && !_announcedApprovalIds.contains(pending.requestId)) {
      await _enterApprovalFlow(pending);
      return;
    }

    if (!agentState.isRunning) {
      await _handleExecutionFinished(seq);
    }
  }

  Future<void> _handleSpokenApprovalDecision(String spoken, int seq) async {
    final intent = AgentSpeechFormatter.parseVoiceApprovalIntent(spoken);
    if (intent == VoiceApprovalIntent.approve) {
      await respondToActiveApproval(allow: true);
      return;
    }
    if (intent == VoiceApprovalIntent.reject) {
      await respondToActiveApproval(allow: false);
      return;
    }

    // Unclear utterance during approval: stay safe and ask again.
    _statusHint =
        'Chưa rõ ý xác nhận ("$spoken"). Hãy nói "Đồng ý" hoặc "Từ chối".';
    _setPhase(VoiceConversationPhase.awaitingApproval);
    if (_autoSpeakReplies) {
      final retryPrompt = _voice.localeId.toLowerCase().startsWith('en')
          ? 'Please say approve to continue or reject to cancel.'
          : 'Bạn hãy nói đồng ý để tiếp tục, hoặc từ chối để hủy.';
      await _speakOut(retryPrompt, seq: seq);
      if (_disposed || seq != _flowSeq || _activeApproval == null) return;
    }
    if (_handsFreeLoop && _activeApproval != null) {
      await Future<void>.delayed(postSpeechListenDelay);
      if (_disposed || seq != _flowSeq || _activeApproval == null) return;
      await beginListening();
    }
  }

  Future<void> _enterApprovalFlow(AgentPendingApproval approval) async {
    if (_disposed) return;
    final seq = ++_flowSeq;
    _cancelSilenceTimer();
    _activeApproval = approval;
    _announcedApprovalIds.add(approval.requestId);

    final prompt = AgentSpeechFormatter.formatApprovalPrompt(
      approval,
      localeId: _voice.localeId,
    );
    _statusHint = 'Chờ xác nhận: ${approval.title}';
    _turns.add(
      VoiceDialogueTurn(
        isUser: false,
        text: prompt,
        isSystemNotice: true,
      ),
    );
    _setPhase(VoiceConversationPhase.awaitingApproval);

    if (_autoSpeakReplies) {
      _activeSpokenText = prompt;
      _notify();
      await _speakOut(prompt, seq: seq);
      if (_disposed || seq != _flowSeq || _activeApproval == null) return;
      _activeSpokenText = '';
    }

    if (_handsFreeLoop && _activeApproval != null) {
      await Future<void>.delayed(postSpeechListenDelay);
      if (_disposed || seq != _flowSeq || _activeApproval == null) return;
      await beginListening();
    }
  }

  Future<void> _handleExecutionFinished(int seq) async {
    _observedRunning = false;

    final err = agentState.activeErrorMessage;
    final reply = _extractNewAssistantReply();

    if (reply != null && reply.isNotEmpty) {
      _lastAgentReply = reply;
      _turns.add(VoiceDialogueTurn(isUser: false, text: reply));
      _snapshotAssistantBaseline();

      final spoken = AgentSpeechFormatter.toSpokenText(
        reply,
        localeId: _voice.localeId,
      );
      if (_autoSpeakReplies && spoken.isNotEmpty) {
        _activeSpokenText = spoken;
        _setPhase(VoiceConversationPhase.speaking);
        await _speakOut(spoken, seq: seq);
        if (_disposed || seq != _flowSeq) return;
        _activeSpokenText = '';
      }

      if (_handsFreeLoop && !_voice.isNoMicError) {
        await Future<void>.delayed(postSpeechListenDelay);
        if (_disposed || seq != _flowSeq) return;
        await beginListening();
      } else {
        _setPhase(VoiceConversationPhase.idle);
      }
      return;
    }

    if (err != null && err.trim().isNotEmpty) {
      final cleanErr = err.trim();
      _statusHint = cleanErr;
      _turns.add(
        VoiceDialogueTurn(
          isUser: false,
          text: cleanErr,
          isSystemNotice: true,
        ),
      );
      if (_autoSpeakReplies) {
        _activeSpokenText = cleanErr;
        _setPhase(VoiceConversationPhase.speaking);
        await _speakOut(cleanErr, seq: seq);
        if (_disposed || seq != _flowSeq) return;
        _activeSpokenText = '';
      }
      _setPhase(VoiceConversationPhase.idle);
      return;
    }

    _setPhase(VoiceConversationPhase.idle);
  }

  void _onVoiceChanged() {
    if (_disposed) return;
    if (_phase == VoiceConversationPhase.listening) {
      final current = _voice.transcript.trim();
      if (current.isNotEmpty && current != _liveUserTranscript) {
        _liveUserTranscript = current;
        if (_voice.isListening && !_voice.isTranscribing) {
          _armSilenceTimer();
        }
      }
      if (!_voice.isListening && !_voice.isStarting && !_voice.isTranscribing) {
        // Mic ended externally (e.g., VAD auto-stop + Whisper STT result or 58s limit).
        if (_liveUserTranscript.trim().isNotEmpty) {
          unawaited(commitListeningNow());
        } else {
          _cancelSilenceTimer();
          if (_voice.errorMessage == null) {
            _statusHint = 'Chưa nghe rõ giọng nói — chạm micro để nói lại.';
          }
          _setPhase(
            _activeApproval != null
                ? VoiceConversationPhase.awaitingApproval
                : VoiceConversationPhase.idle,
          );
        }
      }
    }
    _notify();
  }

  void _onAgentStreamTick() {
    if (_disposed) return;
    if (_phase == VoiceConversationPhase.executing) {
      _notify();
    }
  }

  void _onAgentStateChanged() {
    if (_disposed) return;

    // Clear active approval if user approved/rejected it elsewhere.
    if (_activeApproval != null) {
      final stillPending = agentState.pendingApprovals.any(
        (a) => a.requestId == _activeApproval!.requestId,
      );
      if (!stillPending) {
        _activeApproval = null;
        if (agentState.isRunning && _phase == VoiceConversationPhase.awaitingApproval) {
          _observedRunning = true;
          _setPhase(VoiceConversationPhase.executing);
        }
      }
    }

    // Surface new approval request while executing.
    if (_phase == VoiceConversationPhase.executing) {
      final pending = _findRelevantApproval();
      if (pending != null && !_announcedApprovalIds.contains(pending.requestId)) {
        unawaited(_enterApprovalFlow(pending));
        return;
      }

      if (agentState.isRunning) {
        _observedRunning = true;
      } else if (!_sendingPrompt && _observedRunning) {
        final seq = ++_flowSeq;
        unawaited(_handleExecutionFinished(seq));
        return;
      }
    }

    _notify();
  }

  void _armSilenceTimer() {
    _cancelSilenceTimer();
    _silenceTimer = Timer(silenceAutoSendDuration, () {
      if (_disposed || _phase != VoiceConversationPhase.listening) return;
      unawaited(commitListeningNow());
    });
  }

  void _cancelSilenceTimer() {
    _silenceTimer?.cancel();
    _silenceTimer = null;
  }

  void _snapshotAssistantBaseline() {
    final tl = agentState.timeline;
    _baselineTimelineLength = tl.length;
    final lastAssistant = tl.reversed
        .where((item) => item.role == AgentTimelineRole.assistant)
        .firstOrNull;
    _baselineAssistantId = lastAssistant?.id;
    _baselineAssistantLength = lastAssistant?.content.trim().length ?? 0;
  }

  String? _extractNewAssistantReply() {
    final tl = agentState.timeline;
    if (tl.isEmpty) return null;
    final lastAssistant = tl.reversed
        .where(
          (item) =>
              item.role == AgentTimelineRole.assistant &&
              item.content.trim().isNotEmpty,
        )
        .firstOrNull;
    if (lastAssistant == null) return null;

    final trimmed = lastAssistant.content.trim();
    final isSameAsBaseline = lastAssistant.id == _baselineAssistantId &&
        trimmed.length == _baselineAssistantLength &&
        tl.length <= _baselineTimelineLength;
    if (isSameAsBaseline) return null;
    return trimmed;
  }

  AgentPendingApproval? _findRelevantApproval() {
    if (agentState.pendingApprovals.isEmpty) return null;
    final sid = agentState.activeSession?.sessionId;
    if (sid != null) {
      final matching = agentState.pendingApprovals
          .where((a) => a.sessionId == sid)
          .firstOrNull;
      if (matching != null) return matching;
    }
    return agentState.pendingApprovals.first;
  }

  void _setPhase(VoiceConversationPhase next) {
    _phase = next;
    _notify();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _flowSeq += 1;
    _cancelSilenceTimer();
    _voice.removeListener(_onVoiceChanged);
    agentState.removeListener(_onAgentStateChanged);
    agentState.streamTick.removeListener(_onAgentStreamTick);
    if (_ownsVoiceService) {
      _voice.dispose();
    } else {
      if (_voice.isListening || _voice.isStarting) {
        unawaited(_voice.cancel());
      }
      if (_voice.isSpeaking) {
        unawaited(_voice.stopSpeaking());
      }
    }
    super.dispose();
  }
}
