import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import '../services/freefall_controller.dart';
import '../widgets/agent_switcher_popover.dart';
import '../widgets/chat_timeline.dart';
import '../widgets/freefall_control_sheet.dart';
import '../widgets/group_war_room_sheet.dart';
import '../widgets/machine_picker_sheet.dart';
import '../widgets/new_session_sheet.dart';
import '../widgets/t3_composer.dart';
import '../widgets/t3_theme.dart';
import '../widgets/voice_conversation_sheet.dart';

class ThreadScreen extends StatefulWidget {
  const ThreadScreen({
    super.key,
    required this.state,
    this.freefallController,
    this.embeddedInTab = false,
    this.sendOnEnter = true,
    this.leadingWidget,
    this.onOpenSettings,
    this.inspectorOpen = false,
    this.focusMode = false,
    this.onToggleFocusMode,
    this.onToggleInspector,
    this.onOpenCommandPalette,
    this.onOpenGroupWorkspace,
  });

  final AgentState state;
  final FreefallController? freefallController;
  final bool embeddedInTab;
  final bool sendOnEnter;
  final Widget? leadingWidget;
  final VoidCallback? onOpenSettings;
  final bool inspectorOpen;
  final bool focusMode;
  final VoidCallback? onToggleFocusMode;
  final VoidCallback? onToggleInspector;
  final VoidCallback? onOpenCommandPalette;
  final VoidCallback? onOpenGroupWorkspace;

  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scroll = ScrollController();

  bool _wasKeyboardOpen = false;
  bool _userScrolledUp = false;
  bool _errorExpanded = false;
  bool _approvalExpanded = false;
  int _lastTimelineFingerprint = 0;
  DateTime _lastStreamScrollAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _scrollScheduled = false;
  bool _pendingScrollImmediate = false;
  int _groupedCacheFp = 0;
  List<TimelineRenderEntry> _groupedCache = const [];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScrollChanged);
    widget.state.addListener(_onAgentStateChanged);
    widget.state.streamTick.addListener(_onStreamTick);
  }

  @override
  void didUpdateWidget(covariant ThreadScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_onAgentStateChanged);
      oldWidget.state.streamTick.removeListener(_onStreamTick);
      widget.state.addListener(_onAgentStateChanged);
      widget.state.streamTick.addListener(_onStreamTick);
    }
  }

  @override
  void dispose() {
    widget.state.removeListener(_onAgentStateChanged);
    widget.state.streamTick.removeListener(_onStreamTick);
    _scroll.removeListener(_onScrollChanged);
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onStreamTick() {
    if (_userScrolledUp || !_scroll.hasClients) return;
    final now = DateTime.now();
    if (now.difference(_lastStreamScrollAt).inMilliseconds < 95) return;
    _lastStreamScrollAt = now;
    _scrollToBottom(immediate: true);
  }

  void _onScrollChanged() {
    if (!_scroll.hasClients) return;
    final distFromBottom =
        _scroll.position.maxScrollExtent - _scroll.position.pixels;
    final scrolledUp = distFromBottom > 100;
    if (scrolledUp != _userScrolledUp && mounted) {
      setState(() => _userScrolledUp = scrolledUp);
    }
  }

  void _onAgentStateChanged() {
    final tl = widget.state.timeline;
    final last = tl.lastOrNull;
    final fp = Object.hash(
      tl.length,
      last?.id ?? '',
      last?.status ?? '',
      last?.isStreaming ?? false,
    );
    if (fp != _lastTimelineFingerprint) {
      _lastTimelineFingerprint = fp;
      if (!_userScrolledUp) {
        _scrollToBottom(immediate: widget.state.isRunning);
      }
    }
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty && widget.state.pendingAttachments.isEmpty) return;
    _input.value = TextEditingValue.empty;
    _userScrolledUp = false;
    unawaited(widget.state.sendPrompt(text));
    _scrollToBottom();
    _inputFocus.requestFocus();
  }

  void _sendQuickPrompt(String prompt) {
    _input.value = TextEditingValue.empty;
    _userScrolledUp = false;
    _inputFocus.unfocus();
    unawaited(widget.state.sendPrompt(prompt));
    _scrollToBottom();
  }

  void _scrollToBottom({bool immediate = false}) {
    _pendingScrollImmediate = _pendingScrollImmediate || immediate;
    if (_scrollScheduled) return;
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      final useImmediate = _pendingScrollImmediate;
      _pendingScrollImmediate = false;
      if (!mounted || !_scroll.hasClients) return;
      final maxExtent = _scroll.position.maxScrollExtent;
      final delta = (maxExtent - _scroll.position.pixels).abs();
      if (delta < 2.0) return;
      if (useImmediate) {
        _scroll.jumpTo(maxExtent);
      } else {
        _scroll.animateTo(
          maxExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showGitFilesDialog(AgentGitStatus git, String projectName) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: T3Colors.surface(ctx),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(
              CupertinoIcons.arrow_branch,
              size: 17,
              color: T3Colors.accent(ctx),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$projectName · ${git.branch}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: T3Colors.ink(ctx),
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${git.changedCount} file đang thay đổi',
                style: TextStyle(
                  fontSize: 13,
                  color: T3Colors.inkSecondary(ctx),
                ),
              ),
              const SizedBox(height: 12),
              if (git.files.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Working tree sạch (không có thay đổi).',
                    style: TextStyle(color: T3Colors.inkSecondary(ctx)),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: git.files.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, color: T3Colors.border(ctx)),
                    itemBuilder: (_, idx) {
                      final f = git.files[idx];
                      return ListTile(
                        dense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 4),
                        leading: Text(
                          f.status,
                          style: TextStyle(
                            fontFamily: T3Colors.monoFontFamily,
                            fontFamilyFallback: T3Colors.monoFontFallback,
                            fontWeight: FontWeight.w800,
                            color: f.status == 'M'
                                ? T3Colors.amberOf(ctx)
                                : (f.status == '??'
                                    ? T3Colors.greenOf(ctx)
                                    : T3Colors.accent(ctx)),
                          ),
                        ),
                        title: Text(
                          f.path,
                          style: TextStyle(
                            fontFamily: T3Colors.monoFontFamily,
                            fontFamilyFallback: T3Colors.monoFontFallback,
                            fontSize: 12.5,
                            color: T3Colors.ink(ctx),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    required AgentState st,
    required AgentSessionSummary? session,
    required AgentGitStatus? git,
    required Color accent,
  }) {
    final isMac = Platform.isMacOS;
    final mod = isMac ? '⌘' : 'Ctrl+';
    final eng = session?.engine ?? st.selectedEngine;
    final engColor = T3Colors.engineBadgeColor(context, eng);
    final lastAssistant = st.timeline
        .where(
          (item) =>
              item.role == AgentTimelineRole.assistant &&
              item.content.trim().isNotEmpty,
        )
        .lastOrNull;
    final latestMetrics = lastAssistant?.metrics;

    String metricsSummary() {
      if (latestMetrics == null) return session?.projectLabel ?? 'Sẵn sàng';
      final parts = <String>[];
      if (latestMetrics.inputTokens > 0 || latestMetrics.outputTokens > 0) {
        parts.add(
          '${formatCompactTokenCount(latestMetrics.inputTokens)} · ${formatCompactTokenCount(latestMetrics.outputTokens)} token',
        );
      }
      if (latestMetrics.tokensPerSec > 0) {
        parts.add('${latestMetrics.tokensPerSec.toStringAsFixed(1)} tok/s');
      }
      if (latestMetrics.durationMs > 0) {
        parts.add('${(latestMetrics.durationMs / 1000.0).toStringAsFixed(1)}s');
      }
      return parts.isNotEmpty
          ? parts.join(' · ')
          : (session?.projectLabel ?? 'Sẵn sàng');
    }

    return Container(
      height: T3Colors.compactHeaderHeight,
      padding: EdgeInsets.fromLTRB(
        widget.leadingWidget != null ? 8 : 18,
        0,
        14,
        0,
      ),
      decoration: BoxDecoration(
        color: T3Colors.surface(context),
        border: Border(
          bottom: BorderSide(color: T3Colors.border(context), width: 0.75),
        ),
      ),
      child: Row(
        children: [
          if (widget.leadingWidget != null) ...[
            widget.leadingWidget!,
            const SizedBox(width: 4),
          ],
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: T3Colors.activePillBg(context),
              borderRadius: BorderRadius.circular(11),
            ),
            alignment: Alignment.center,
            child: Icon(
              CupertinoIcons.sparkles,
              size: 16,
              color: engColor,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        session?.title ?? 'Không gian làm việc AI',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: T3Colors.ink(context),
                        ),
                      ),
                    ),
                    if (git != null && git.isGit) ...[
                      const SizedBox(width: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => _showGitFilesDialog(
                          git,
                          session?.projectLabel ?? 'Git',
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: git.changedCount > 0
                                ? T3Colors.amberOf(context)
                                    .withValues(alpha: 0.14)
                                : T3Colors.elevated(context),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: git.changedCount > 0
                                  ? T3Colors.amberOf(context)
                                      .withValues(alpha: 0.32)
                                  : T3Colors.border(context),
                              width: 0.7,
                            ),
                          ),
                          child: Text(
                            git.changedCount > 0
                                ? '⎇ ${git.branch} · C${git.changedCount}'
                                : '⎇ ${git.branch}',
                            style: TextStyle(
                              fontSize: 11,
                              fontFamily: T3Colors.monoFontFamily,
                              fontFamilyFallback: T3Colors.monoFontFallback,
                              fontWeight: FontWeight.w600,
                              fontFeatures: T3Colors.tabularDigits,
                              color: git.changedCount > 0
                                  ? T3Colors.amberOf(context)
                                  : T3Colors.inkSecondary(context),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (lastAssistant != null) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () {
                          Clipboard.setData(
                            ClipboardData(text: lastAssistant.content),
                          );
                          HapticFeedback.selectionClick();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 2,
                            vertical: 1,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.doc_on_doc,
                                size: 11,
                                color: T3Colors.inkMuted(context),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Sao chép',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: T3Colors.inkSecondary(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          '·',
                          style: TextStyle(
                            fontSize: 11,
                            color: T3Colors.inkMuted(context),
                          ),
                        ),
                      ),
                    ],
                    Icon(
                      CupertinoIcons.speedometer,
                      size: 11,
                      color: T3Colors.inkMuted(context),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        metricsSummary(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          fontFeatures: T3Colors.tabularDigits,
                          color: T3Colors.inkSecondary(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (session != null) ...[
            UnifiedAgentSwitcherButton(state: st),
            const SizedBox(width: 6),
          ],
          if (widget.leadingWidget != null && widget.onOpenCommandPalette != null)
            IconButton(
              tooltip: 'Bảng lệnh nhanh (${mod}K)',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                backgroundColor: T3Colors.elevated(context),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              onPressed: widget.onOpenCommandPalette,
              icon: Icon(
                CupertinoIcons.search,
                size: 15,
                color: T3Colors.inkSecondary(context),
              ),
            ),
          Tooltip(
            message: 'Mở Freefall · Quan sát & điều khiển màn hình bằng AI',
            child: InkWell(
              key: const ValueKey('freefall_header_button'),
              borderRadius: BorderRadius.circular(9),
              onTap: () => showFreefallControlSheet(
                context,
                state: st,
                controller: widget.freefallController,
              ),
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: T3Colors.elevated(context),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: T3Colors.border(context),
                    width: 0.75,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.viewfinder,
                      size: 14.5,
                      color: T3Colors.accent(context),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Freefall',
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
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Hội thoại giọng nói 2 chiều với AI',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            style: IconButton.styleFrom(
              backgroundColor: T3Colors.activePillBg(context),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
            onPressed: () => showVoiceConversationSheet(context, state: st),
            icon: Icon(
              CupertinoIcons.waveform,
              size: 15,
              color: T3Colors.activePillFg(context),
            ),
          ),
          if (widget.onToggleInspector != null) ...[
            const SizedBox(width: 4),
            IconButton(
              tooltip: widget.inspectorOpen
                  ? 'Ẩn Bảng ngữ cảnh (${mod}I)'
                  : 'Hiện Bảng ngữ cảnh (${mod}I)',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                backgroundColor: widget.inspectorOpen
                    ? T3Colors.activePillBg(context)
                    : T3Colors.elevated(context),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              onPressed: widget.onToggleInspector,
              icon: Icon(
                CupertinoIcons.sidebar_right,
                size: 15,
                color: widget.inspectorOpen
                    ? T3Colors.activePillFg(context)
                    : T3Colors.inkSecondary(context),
              ),
            ),
          ],
          if (widget.onToggleFocusMode != null) ...[
            const SizedBox(width: 4),
            IconButton(
              tooltip: widget.focusMode
                  ? 'Thoát chế độ Tập trung ($mod⇧F)'
                  : 'Chế độ Tập trung ($mod⇧F)',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                backgroundColor: widget.focusMode
                    ? T3Colors.activePillBg(context)
                    : T3Colors.elevated(context),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              onPressed: widget.onToggleFocusMode,
              icon: Icon(
                widget.focusMode
                    ? CupertinoIcons.arrow_down_right_arrow_up_left
                    : CupertinoIcons.arrow_up_left_arrow_down_right,
                size: 14,
                color: widget.focusMode
                    ? T3Colors.activePillFg(context)
                    : T3Colors.inkSecondary(context),
              ),
            ),
          ] else if (!widget.embeddedInTab) ...[
            const SizedBox(width: 2),
            IconButton(
              tooltip: 'Chọn máy',
              onPressed: () => showMachinePickerSheet(
                context,
                state: st,
                accent: accent,
              ),
              icon: Icon(
                iconForAgentOs(st.activeHost?.osLabel ?? ''),
                size: 17,
                color: T3Colors.inkSecondary(context),
              ),
            ),
            IconButton(
              tooltip: 'Tạo phiên mới',
              onPressed: st.isConnected
                  ? () => showNewSessionSheet(
                        context,
                        state: st,
                        accent: accent,
                      )
                  : null,
              icon: Icon(
                CupertinoIcons.square_pencil,
                size: 17,
                color: T3Colors.ink(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyStudioState(
    BuildContext context, {
    required AgentState st,
    required AgentSessionSummary? session,
    required Color accent,
  }) {
    final hostName = st.activeHost?.name ?? 'Agent Command';
    final cards = <({
      IconData icon,
      Color color,
      String title,
      String desc,
      VoidCallback onTap,
    })>[
      (
        icon: CupertinoIcons.doc_text_search,
        color: accent,
        title: 'Tóm tắt dự án & Git',
        desc: 'Xem nhanh cấu trúc mã nguồn và các thay đổi gần đây',
        onTap: () => _sendQuickPrompt(
          'Tóm tắt cấu trúc dự án và các thay đổi git gần nhất',
        ),
      ),
      (
        icon: CupertinoIcons.checkmark_shield,
        color: T3Colors.greenOf(context),
        title: 'Chạy test & rà lỗi',
        desc: 'Kiểm tra unit test, phân tích cảnh báo và đề xuất cách sửa',
        onTap: () => _sendQuickPrompt(
          'Chạy toàn bộ unit test và chỉ ra lỗi nếu có',
        ),
      ),
      (
        icon: CupertinoIcons.viewfinder,
        color: T3Colors.accentSecondary(context),
        title: 'Freefall · Điều khiển màn hình',
        desc: 'Chụp màn hình live, cấu hình Vision LLM & chạy nền ra lệnh bằng giọng nói',
        onTap: () => showFreefallControlSheet(
          context,
          state: st,
          controller: widget.freefallController,
        ),
      ),
      (
        icon: CupertinoIcons.waveform_circle_fill,
        color: T3Colors.amberOf(context),
        title: 'Hội thoại giọng nói AI',
        desc: 'Nói trực tiếp 2 chiều bằng tiếng Việt hoặc tiếng Anh',
        onTap: () => showVoiceConversationSheet(context, state: st),
      ),
      (
        icon: CupertinoIcons.person_3_fill,
        color: accent,
        title: 'Nhóm AI đa máy',
        desc: 'Giao 1 việc lớn cho nhiều máy Mac & Windows phối hợp xử lý',
        onTap: () {
          if (widget.onOpenGroupWorkspace != null) {
            widget.onOpenGroupWorkspace!();
          } else {
            unawaited(showGroupWarRoomSheet(context, state: st));
          }
        },
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 36, 28, 28),
      children: [
        Center(
          child: Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.28),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Image.asset(
                'assets/app_icon.png',
                width: 60,
                height: 60,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  decoration: BoxDecoration(
                    gradient: T3Colors.brandGradient(context),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Icon(
                    CupertinoIcons.sparkles,
                    size: 26,
                    color: T3Colors.onAccent(context),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: T3Colors.elevated(context),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: T3Colors.border(context), width: 0.75),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: st.isConnected
                        ? T3Colors.greenOf(context)
                        : T3Colors.amberOf(context),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'HQ AI Studio · $hostName',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: T3Colors.inkSecondary(context),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          session != null
              ? session.projectLabel
              : 'Hôm nay bạn muốn AI xử lý việc gì?',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
            height: 1.2,
            color: T3Colors.ink(context),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          session != null
              ? 'Đồng bộ tức thì giữa macOS, Windows & iPhone · Dán ảnh trực tiếp bằng ${Platform.isMacOS ? 'Cmd+V' : 'Ctrl+V'}.'
              : 'Chọn nhanh AI Agent bên dưới, dán ảnh chụp màn hình (${Platform.isMacOS ? 'Cmd+V' : 'Ctrl+V'}) hoặc bắt đầu từ gợi ý.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: T3Colors.inkSecondary(context),
          ),
        ),
        const SizedBox(height: 20),
        // Inline AionUi-style multi-agent segmented switcher
        Center(
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: T3Colors.elevated(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: T3Colors.border(context), width: 0.75),
            ),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              children: AgentEngineId.values.map((eng) {
                final selected =
                    (session?.engine ?? st.selectedEngine) == eng;
                final engStatus =
                    st.engines.where((e) => e.id == eng).firstOrNull;
                final online = engStatus?.available ?? false;
                final badgeColor = T3Colors.engineBadgeColor(context, eng);
                return Material(
                  color: selected
                      ? T3Colors.surface(context)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => st.selectEngine(eng),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      decoration: selected
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: badgeColor.withValues(alpha: 0.45),
                                width: 0.85,
                              ),
                              boxShadow: T3Colors.quietShadow(context),
                            )
                          : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: online
                                  ? T3Colors.greenOf(context)
                                  : T3Colors.inkMuted(context)
                                      .withValues(alpha: 0.45),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            eng.displayName,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: selected
                                  ? T3Colors.ink(context)
                                  : T3Colors.inkSecondary(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, c) {
            final twoCols = c.maxWidth >= 520;
            final cardWidth = twoCols ? (c.maxWidth - 12) / 2 : c.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final card in cards)
                  SizedBox(
                    width: cardWidth,
                    child: _EmptyStarterCard(
                      icon: card.icon,
                      color: card.color,
                      title: card.title,
                      description: card.desc,
                      onTap: card.onTap,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final session = st.activeSession;
        final accent = T3Colors.accent(context);
        final git = (session != null && session.cwd.isNotEmpty)
            ? st.gitStatusFor(session.cwd)
            : null;
        final sid = session?.sessionId;
        final approvals = sid == null
            ? const <AgentPendingApproval>[]
            : st.pendingApprovals.where((a) => a.sessionId == sid).toList();
        final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 40;
        if (keyboardOpen && !_wasKeyboardOpen) {
          _wasKeyboardOpen = true;
          if (!_userScrolledUp) {
            _scrollToBottom();
          }
        } else if (!keyboardOpen && _wasKeyboardOpen) {
          _wasKeyboardOpen = false;
        }
        final liveLabel = st.liveActivityLabel;

        return Scaffold(
          backgroundColor: T3Colors.canvas(context),
          resizeToAvoidBottomInset: !widget.embeddedInTab,
          body: Column(
            children: [
              _buildHeader(
                context,
                st: st,
                session: session,
                git: git,
                accent: accent,
              ),
              if (!st.isConnected)
                Container(
                  width: double.infinity,
                  color: T3Colors.amberOf(context).withValues(alpha: 0.10),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.wifi_exclamationmark,
                        color: T3Colors.amberOf(context),
                        size: 15,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          st.lastConnectionError ??
                              'Chưa kết nối tới ${st.activeHost?.name ?? 'Gateway'}.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: T3Colors.ink(context),
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: accent,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(40, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed:
                            st.isRefreshing ? null : () => st.refreshAll(),
                        child: Text(st.isRefreshing ? 'Đang thử…' : 'Thử lại'),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: T3Colors.ink(context),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(40, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          if (widget.onOpenSettings != null) {
                            widget.onOpenSettings!();
                          } else {
                            st.setTabIndex(2);
                          }
                        },
                        child: const Text('Cài đặt'),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: T3Colors.chatContentMaxWidth,
                    ),
                    child: Stack(
                      children: [
                        if (st.timeline.isEmpty)
                          _buildEmptyStudioState(
                            context,
                            st: st,
                            session: session,
                            accent: accent,
                          )
                        else
                          Builder(
                            builder: (_) {
                              final tl = st.timeline;
                              final last = tl.lastOrNull;
                              final fp = Object.hash(
                                tl.length,
                                tl.firstOrNull?.id ?? '',
                                last?.id ?? '',
                                last?.status ?? '',
                                last?.isStreaming ?? false,
                              );
                              if (fp != _groupedCacheFp) {
                                _groupedCacheFp = fp;
                                _groupedCache = groupTimelineEntries(tl);
                              }
                              final grouped = _groupedCache;
                              return ListView.separated(
                                controller: _scroll,
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                padding:
                                    const EdgeInsets.fromLTRB(20, 14, 20, 18),
                                itemCount: grouped.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 12),
                                itemBuilder: (_, idx) {
                                  final entry = grouped[idx];
                                  final entryKey = switch (entry) {
                                    SingleTimelineEntry(:final item) =>
                                      ValueKey('single:${item.id}'),
                                    ToolGroupTimelineEntry(:final items) =>
                                      ValueKey('group:${items.first.id}'),
                                  };
                                  return RepaintBoundary(
                                    key: entryKey,
                                    child: switch (entry) {
                                      SingleTimelineEntry(:final item) =>
                                        ChatTimelineBubble(
                                          item: item,
                                          accent: accent,
                                          streamTick: st.streamTick,
                                          baseUrl: st.baseUrl,
                                          authToken: st.token,
                                          agentLabel:
                                              session?.engine.displayName ??
                                                  st.selectedEngine.displayName,
                                        ),
                                      ToolGroupTimelineEntry(:final items) =>
                                        ToolActivityGroupCard(
                                          items: items,
                                          accent: accent,
                                        ),
                                    },
                                  );
                                },
                              );
                            },
                          ),
                        if (_userScrolledUp && st.timeline.isNotEmpty)
                          Positioned(
                            right: 18,
                            bottom: 12,
                            child: T3Colors.liquidGlass(
                              context,
                              borderRadius: BorderRadius.circular(999),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () {
                                  setState(() => _userScrolledUp = false);
                                  _scrollToBottom();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        CupertinoIcons.arrow_down,
                                        size: 13.5,
                                        color: accent,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        'Cuộn xuống mới nhất',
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
                      ],
                    ),
                  ),
                ),
              ),
              // Compact single-line expandable error / approval bars (no more 300px bottom stack!)
              if (st.activeErrorMessage != null)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: T3Colors.chatContentMaxWidth,
                    ),
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: T3Colors.redOf(context).withValues(alpha: 0.11),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color:
                              T3Colors.redOf(context).withValues(alpha: 0.35),
                          width: 0.75,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Icon(
                                CupertinoIcons.exclamationmark_triangle_fill,
                                color: T3Colors.redOf(context),
                                size: 14,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(
                                    () => _errorExpanded = !_errorExpanded,
                                  ),
                                  child: Text(
                                    st.activeErrorMessage!,
                                    maxLines: _errorExpanded ? 6 : 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: T3Colors.ink(context),
                                    ),
                                  ),
                                ),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, 26),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: () => setState(
                                  () => _errorExpanded = !_errorExpanded,
                                ),
                                child: Text(
                                  _errorExpanded ? 'Thu gọn' : 'Chi tiết',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              ),
                              if (st.activeErrorMessage!
                                      .toUpperCase()
                                      .contains('ACP') ||
                                  st.activeErrorMessage!.contains('401') ||
                                  st.activeErrorMessage!
                                      .toLowerCase()
                                      .contains('xác thực'))
                                TextButton(
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(0, 26),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                    ),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: st.isReconnectingEngine
                                      ? null
                                      : () =>
                                          st.reconnectEngine(st.selectedEngine),
                                  child: Text(
                                    st.isReconnectingEngine
                                        ? 'Đang nối…'
                                        : 'Reset ACP',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ),
                              IconButton(
                                tooltip: 'Đóng lỗi',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 26,
                                  minHeight: 26,
                                ),
                                onPressed: st.dismissActiveError,
                                icon: Icon(
                                  CupertinoIcons.xmark,
                                  size: 13,
                                  color: T3Colors.inkSecondary(context),
                                ),
                              ),
                            ],
                          ),
                          if ((_errorExpanded || st.activeErrorLooksLikeQuota) &&
                              st.activeErrorLooksLikeQuota &&
                              session != null) ...[
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Chuyển tiếp ngay:',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: T3Colors.ink(context),
                                  ),
                                ),
                                for (final target in AgentEngineId.values
                                    .where((e) => e != session.engine))
                                  ActionChip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      st.isHandingOff
                                          ? 'Đang chuyển…'
                                          : '→ ${target.shortLabel}',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    onPressed: st.isHandingOff
                                        ? null
                                        : () => st.handoffActiveSession(
                                              target,
                                              reason: 'quota_exhausted',
                                              autoContinue: true,
                                            ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              if (st.pendingApprovals.isNotEmpty)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: T3Colors.chatContentMaxWidth,
                    ),
                    child: Builder(
                      builder: (_) {
                        final target = approvals.isNotEmpty
                            ? approvals.first
                            : st.pendingApprovals.first;
                        final total = st.pendingApprovals.length;
                        final amber = T3Colors.amberOf(context);
                        return Container(
                          margin: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: amber.withValues(alpha: 0.11),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: amber.withValues(alpha: 0.42),
                              width: 0.8,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    CupertinoIcons.hand_raised_fill,
                                    size: 13.5,
                                    color: amber,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      total > 1
                                          ? '${target.engine.shortLabel}: ${target.title} (+${total - 1})'
                                          : '${target.engine.shortLabel}: ${target.title}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: T3Colors.ink(context),
                                      ),
                                    ),
                                  ),
                                  if (target.command.isNotEmpty)
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(0, 26),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                        ),
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () => setState(
                                        () => _approvalExpanded =
                                            !_approvalExpanded,
                                      ),
                                      child: Text(
                                        _approvalExpanded ? 'Ẩn' : 'Lệnh',
                                        style: const TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                                  const SizedBox(width: 4),
                                  FilledButton(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: accent,
                                      foregroundColor:
                                          T3Colors.onAccent(context),
                                      minimumSize: const Size(0, 26),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                    ),
                                    onPressed: () =>
                                        st.respondApproval(target, 'once'),
                                    child: const Text(
                                      'Cho phép',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: T3Colors.redOf(context),
                                      side: BorderSide(
                                        color: T3Colors.redOf(context)
                                            .withValues(alpha: 0.45),
                                      ),
                                      minimumSize: const Size(0, 26),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                      ),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                    ),
                                    onPressed: () =>
                                        st.respondApproval(target, 'deny'),
                                    child: const Text(
                                      'Từ chối',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                                ],
                              ),
                              if (_approvalExpanded &&
                                  target.command.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(8),
                                  constraints:
                                      const BoxConstraints(maxHeight: 120),
                                  decoration: BoxDecoration(
                                    color: T3Colors.codeBg(context),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: T3Colors.border(context),
                                      width: 0.65,
                                    ),
                                  ),
                                  child: SingleChildScrollView(
                                    child: SelectableText(
                                      target.command,
                                      style: TextStyle(
                                        fontFamily: T3Colors.monoFontFamily,
                                        fontFamilyFallback:
                                            T3Colors.monoFontFallback,
                                        fontSize: 11.5,
                                        color: T3Colors.ink(context),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: T3Composer(
                    controller: _input,
                    focusNode: _inputFocus,
                    state: st,
                    sendOnEnter: widget.sendOnEnter,
                    liveStatusLabel: liveLabel,
                    onSend: _send,
                    onStop: st.stopActiveRun,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _EmptyStarterCard extends StatefulWidget {
  const _EmptyStarterCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  State<_EmptyStarterCard> createState() => _EmptyStarterCardState();
}

class _EmptyStarterCardState extends State<_EmptyStarterCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: MediaQuery.maybeDisableAnimationsOf(context) == true
              ? Duration.zero
              : const Duration(milliseconds: 140),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: _hovered
                ? T3Colors.elevated(context)
                : T3Colors.surface(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _hovered
                  ? widget.color.withValues(alpha: 0.40)
                  : T3Colors.border(context),
              width: 0.85,
            ),
            boxShadow: T3Colors.quietShadow(context),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: widget.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(widget.icon, size: 17, color: widget.color),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: T3Colors.ink(context),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: T3Colors.inkSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
