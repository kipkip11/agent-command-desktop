import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import '../widgets/chat_timeline.dart';
import '../widgets/machine_picker_sheet.dart';
import '../widgets/new_session_sheet.dart';
import '../widgets/t3_composer.dart';
import '../widgets/t3_theme.dart';
import '../widgets/voice_conversation_sheet.dart';

class ThreadScreen extends StatefulWidget {
  const ThreadScreen({
    super.key,
    required this.state,
    this.embeddedInTab = false,
    this.sendOnEnter = true,
    this.leadingWidget,
    this.onOpenSettings,
  });

  final AgentState state;
  final bool embeddedInTab;
  final bool sendOnEnter;
  final Widget? leadingWidget;
  final VoidCallback? onOpenSettings;

  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scroll = ScrollController();

  bool _wasKeyboardOpen = false;
  bool _userScrolledUp = false;
  int _lastTimelineFingerprint = 0;
  DateTime _lastStreamScrollAt = DateTime.fromMillisecondsSinceEpoch(0);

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
    if (now.difference(_lastStreamScrollAt).inMilliseconds < 80) return;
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
      last?.content.length ?? 0,
      last?.thought.length ?? 0,
      last?.status ?? '',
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent + 140;
      if (immediate) {
        _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
      } else {
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showActiveThreadsSheet(
    List<AgentSessionSummary> items,
    String? activeId,
    Set<String> pendingIds,
    Color accent,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: T3Colors.surface(context),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Phiên chat đang hoạt động',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    color: T3Colors.border(ctx),
                  ),
                  itemBuilder: (_, idx) {
                    final item = items[idx];
                    final isSelected = item.sessionId == activeId;
                    final running = item.status == 'running';
                    final hasApr = pendingIds.contains(item.sessionId);
                    return ListTile(
                      selected: isSelected,
                      leading: Icon(
                        running
                            ? CupertinoIcons.bolt_fill
                            : (hasApr
                                ? CupertinoIcons.exclamationmark_shield_fill
                                : CupertinoIcons.chat_bubble_text_fill),
                        color: running
                            ? T3Colors.green
                            : (hasApr ? T3Colors.amber : accent),
                      ),
                      title: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${item.projectLabel} · ${item.engine.displayName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: isSelected
                          ? Icon(CupertinoIcons.checkmark_circle_fill, color: accent)
                          : null,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        if (!isSelected) {
                          unawaited(widget.state.openSession(item));
                        }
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

  void _showGitFilesSheet(AgentGitStatus git, String projectName) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: T3Colors.surface(context),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$projectName · ⎇ ${git.branch}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                '${git.changedCount} file đang thay đổi',
                style: TextStyle(color: T3Colors.inkSecondary(ctx)),
              ),
              const SizedBox(height: 12),
              if (git.files.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('Working tree sạch (không có thay đổi).'),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: git.files.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: T3Colors.border(ctx)),
                    itemBuilder: (_, idx) {
                      final f = git.files[idx];
                      return ListTile(
                        dense: true,
                        leading: Text(
                          f.status,
                          style: TextStyle(
                            fontFamily: 'Courier',
                            fontWeight: FontWeight.w800,
                            color: f.status == 'M'
                                ? T3Colors.amber
                                : (f.status == '??' ? T3Colors.green : T3Colors.accent(ctx)),
                          ),
                        ),
                        title: Text(
                          f.path,
                          style: const TextStyle(fontFamily: 'Courier', fontSize: 12.5),
                        ),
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
        final switcherSessions = st.activeChatSwitcherSessions;
        final pendingIds = st.pendingApprovals.map((a) => a.sessionId).toSet();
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
          appBar: AppBar(
            toolbarHeight: keyboardOpen ? 46 : 56,
            backgroundColor: T3Colors.canvas(context),
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
            automaticallyImplyLeading: !widget.embeddedInTab,
            leading: widget.leadingWidget,
            titleSpacing: widget.leadingWidget != null
                ? 4
                : (widget.embeddedInTab ? 18 : 0),
            title: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: switcherSessions.isNotEmpty
                  ? () => _showActiveThreadsSheet(
                        switcherSessions,
                        sid,
                        pendingIds,
                        accent,
                      )
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            session?.title ?? 'Chat đang làm việc',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: keyboardOpen ? 15 : 16.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.25,
                              color: T3Colors.ink(context),
                            ),
                          ),
                        ),
                        if (switcherSessions.length > 1) ...[
                          const SizedBox(width: 5),
                          Icon(
                            CupertinoIcons.chevron_down,
                            size: 12,
                            color: T3Colors.inkMuted(context),
                          ),
                        ],
                      ],
                    ),
                    if (!keyboardOpen)
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              '${st.activeHost?.name ?? ''} · ${session?.projectLabel ?? 'Chưa chọn dự án'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: T3Colors.inkSecondary(context),
                              ),
                            ),
                          ),
                          if (git != null && git.isGit) ...[
                            const SizedBox(width: 6),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => _showGitFilesSheet(
                                git,
                                session?.projectLabel ?? 'Git',
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: T3Colors.elevated(context),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  git.changedCount > 0
                                      ? '${git.branch} (${git.changedCount})'
                                      : git.branch,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    fontFeatures: T3Colors.tabularDigits,
                                    color: T3Colors.inkSecondary(context),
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
            ),
            actions: [
              if (!keyboardOpen)
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip: 'Hội thoại giọng nói với AI Agent',
                    onPressed: () => showVoiceConversationSheet(
                      context,
                      state: st,
                    ),
                    icon: Icon(
                      CupertinoIcons.waveform_circle,
                      size: 21,
                      color: T3Colors.ink(context),
                    ),
                  ),
                ),
              if (!keyboardOpen)
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip: 'Chọn máy',
                    onPressed: () => showMachinePickerSheet(
                      context,
                      state: st,
                      accent: accent,
                    ),
                    icon: Icon(
                      iconForAgentOs(st.activeHost?.osLabel ?? ''),
                      size: 19,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ),
              SizedBox(
                width: 44,
                height: 44,
                child: IconButton(
                  tooltip: 'Tạo thread mới',
                  onPressed: st.isConnected
                      ? () => showNewSessionSheet(
                            context,
                            state: st,
                            accent: accent,
                          )
                      : null,
                  icon: Icon(
                    CupertinoIcons.square_pencil,
                    size: 19,
                    color: T3Colors.ink(context),
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
          ),
          body: Column(
            children: [
              if (!keyboardOpen && switcherSessions.length > 1)
                SizedBox(
                  height: 46,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    itemCount: switcherSessions.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final item = switcherSessions[idx];
                      final isSelected = sid == item.sessionId;
                      final isItemRunning = item.status == 'running' ||
                          (isSelected && st.isRunning);
                      final hasApproval = pendingIds.contains(item.sessionId);
                      return Semantics(
                        selected: isSelected,
                        button: true,
                        label: '${item.projectLabel}: ${item.title}',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: isSelected ? null : () => st.openSession(item),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 38, maxWidth: 215),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? T3Colors.surface(context)
                                    : T3Colors.elevated(context),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: isSelected
                                      ? T3Colors.accent(context).withValues(alpha: 0.35)
                                      : (hasApproval
                                          ? T3Colors.amberOf(context).withValues(alpha: 0.5)
                                          : Colors.transparent),
                                  width: 0.85,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (isItemRunning)
                                    SizedBox(
                                      width: 11,
                                      height: 11,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.7,
                                        color: T3Colors.amberOf(context),
                                      ),
                                    )
                                  else if (hasApproval)
                                    Icon(
                                      CupertinoIcons.exclamationmark_shield_fill,
                                      size: 13,
                                      color: T3Colors.amberOf(context),
                                    )
                                  else
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: isSelected
                                            ? T3Colors.greenOf(context)
                                            : T3Colors.inkMuted(context),
                                      ),
                                    ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      '${item.projectLabel} · ${item.title}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                                        color: isSelected
                                            ? T3Colors.ink(context)
                                            : T3Colors.inkSecondary(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              Divider(height: 0.75, color: T3Colors.border(context)),
              if (!st.isConnected)
                Container(
                  width: double.infinity,
                  color: T3Colors.elevated(context),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.wifi_exclamationmark,
                        color: T3Colors.amberOf(context),
                        size: 16,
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
                            color: T3Colors.inkSecondary(context),
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: T3Colors.ink(context),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(44, 40),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: st.isRefreshing ? null : () => st.refreshAll(),
                        child: Text(st.isRefreshing ? 'Đang thử…' : 'Thử lại'),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: T3Colors.ink(context),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(44, 40),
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
                    constraints: const BoxConstraints(maxWidth: 920),
                    child: Stack(
                      children: [
                    st.timeline.isEmpty
                        ? ListView(
                            padding: EdgeInsets.fromLTRB(
                              22,
                              keyboardOpen ? 14 : 32,
                              22,
                              24,
                            ),
                            children: [
                              Text(
                                session != null
                                    ? session.projectLabel
                                    : 'Sẵn sàng trên ${st.activeHost?.name ?? 'Gateway'}',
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
                                    ? 'Tin nhắn được lưu riêng theo dự án và đồng bộ hai chiều với máy chủ.'
                                    : 'Chọn phiên đã đồng bộ ở tab Threads hoặc nhập yêu cầu ngay bên dưới.',
                                style: TextStyle(
                                  fontSize: 15,
                                  height: 1.48,
                                  color: T3Colors.inkSecondary(context),
                                ),
                              ),
                              const SizedBox(height: 24),
                              Container(
                                decoration: BoxDecoration(
                                  color: T3Colors.surface(context),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: T3Colors.border(context),
                                    width: 0.75,
                                  ),
                                  boxShadow: T3Colors.quietShadow(context),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  children: [
                                    for (var i = 0; i < 3; i++) ...[
                                      if (i > 0)
                                        Divider(
                                          height: 1,
                                          indent: 18,
                                          endIndent: 18,
                                          color: T3Colors.border(context),
                                        ),
                                      Builder(
                                        builder: (_) {
                                          const hints = [
                                            'Tóm tắt cấu trúc dự án và các thay đổi git gần nhất',
                                            'Chạy toàn bộ unit test và chỉ ra lỗi nếu có',
                                            'Kiểm tra hiệu năng và bảo mật của module hiện tại',
                                          ];
                                          final hint = hints[i];
                                          return Row(
                                            children: [
                                              Expanded(
                                                child: InkWell(
                                                  onTap: () {
                                                    _input.text = hint;
                                                    _input.selection =
                                                        TextSelection.collapsed(
                                                      offset: hint.length,
                                                    );
                                                    _inputFocus.requestFocus();
                                                  },
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.fromLTRB(
                                                      18,
                                                      15,
                                                      8,
                                                      15,
                                                    ),
                                                    child: Text(
                                                      hint,
                                                      style: TextStyle(
                                                        fontSize: 15,
                                                        height: 1.38,
                                                        fontWeight: FontWeight.w500,
                                                        color: T3Colors.ink(context),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              SizedBox(
                                                width: 48,
                                                height: 48,
                                                child: IconButton(
                                                  tooltip: 'Gửi ngay yêu cầu này',
                                                  onPressed: () =>
                                                      _sendQuickPrompt(hint),
                                                  icon: Icon(
                                                    CupertinoIcons.arrow_up_circle_fill,
                                                    color: T3Colors.accent(context),
                                                    size: 24,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                            ],
                                          );
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            controller: _scroll,
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                            itemCount: st.timeline.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 18),
                            itemBuilder: (_, idx) => RepaintBoundary(
                              child: ChatTimelineBubble(
                                item: st.timeline[idx],
                                accent: accent,
                                streamTick: st.streamTick,
                              ),
                            ),
                          ),
                    if (_userScrolledUp && st.timeline.isNotEmpty)
                      Positioned(
                        right: 14,
                        bottom: 10,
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
                                vertical: 8,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    CupertinoIcons.arrow_down,
                                    size: 14,
                                    color: accent,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    'Mới nhất',
                                    style: TextStyle(
                                      fontSize: 12.5,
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
              if (liveLabel.isNotEmpty)
                LiveAgentStatusBanner(
                  label: liveLabel,
                  engine: session?.engine ?? st.selectedEngine,
                  accent: accent,
                  onStop: st.stopActiveRun,
                  canStop: st.isRunning,
                ),
              if (st.activeErrorMessage != null)
                Container(
                  width: double.infinity,
                  color: T3Colors.red.withValues(alpha: 0.12),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(
                        CupertinoIcons.exclamationmark_triangle_fill,
                        color: T3Colors.red,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          st.activeErrorMessage!,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      if (st.activeErrorMessage!.toUpperCase().contains('ACP') ||
                          st.activeErrorMessage!.contains('401') ||
                          st.activeErrorMessage!.toLowerCase().contains('xác thực'))
                        TextButton(
                          onPressed: st.isReconnectingEngine
                              ? null
                              : () => st.reconnectEngine(st.selectedEngine),
                          child: Text(
                            st.isReconnectingEngine ? 'Đang nối…' : 'Reset ACP',
                          ),
                        ),
                      TextButton(
                        onPressed: st.dismissActiveError,
                        child: const Text('Đóng'),
                      ),
                    ],
                  ),
                ),
              if (st.pendingApprovals.isNotEmpty)
                Builder(
                  builder: (_) {
                    final target = approvals.isNotEmpty
                        ? approvals.first
                        : st.pendingApprovals.first;
                    final total = st.pendingApprovals.length;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (total > 1 || target.sessionId != sid)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
                            child: Row(
                              children: [
                                const Icon(
                                  CupertinoIcons.exclamationmark_shield_fill,
                                  size: 13,
                                  color: T3Colors.amber,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    target.sessionId != sid
                                        ? 'Yêu cầu duyệt từ thread nền'
                                        : 'Còn $total yêu cầu chờ duyệt',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: T3Colors.amber,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        InlineApprovalCard(
                          approval: target,
                          onDecision: (c) => st.respondApproval(target, c),
                        ),
                      ],
                    );
                  },
                ),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: T3Composer(
                    controller: _input,
                    focusNode: _inputFocus,
                    state: st,
                    sendOnEnter: widget.sendOnEnter,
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
