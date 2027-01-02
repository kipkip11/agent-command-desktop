import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:http/http.dart' as http;
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../models/agent_models.dart';
import 't3_theme.dart';

/// Groups consecutive tool execution items into a single compact Activity Strip
/// so long multi-tool runs never bury the AI's actual answer.
sealed class TimelineRenderEntry {
  const TimelineRenderEntry();
}

class SingleTimelineEntry extends TimelineRenderEntry {
  const SingleTimelineEntry(this.item);
  final AgentTimelineItem item;
}

class ToolGroupTimelineEntry extends TimelineRenderEntry {
  const ToolGroupTimelineEntry(this.items);
  final List<AgentTimelineItem> items;
}

List<TimelineRenderEntry> groupTimelineEntries(List<AgentTimelineItem> items) {
  final out = <TimelineRenderEntry>[];
  var toolBuf = <AgentTimelineItem>[];

  void flushTools() {
    if (toolBuf.isEmpty) return;
    if (toolBuf.length == 1) {
      out.add(SingleTimelineEntry(toolBuf.first));
    } else {
      out.add(ToolGroupTimelineEntry(List<AgentTimelineItem>.unmodifiable(toolBuf)));
    }
    toolBuf = <AgentTimelineItem>[];
  }

  for (final item in items) {
    if (item.role == AgentTimelineRole.tool) {
      toolBuf.add(item);
    } else {
      flushTools();
      out.add(SingleTimelineEntry(item));
    }
  }
  flushTools();
  return out;
}

class ToolActivityGroupCard extends StatefulWidget {
  const ToolActivityGroupCard({
    super.key,
    required this.items,
    required this.accent,
  });

  final List<AgentTimelineItem> items;
  final Color accent;

  @override
  State<ToolActivityGroupCard> createState() => _ToolActivityGroupCardState();
}

class _ToolActivityGroupCardState extends State<ToolActivityGroupCard> {
  bool _expanded = false;
  final Set<int> _expandedStepIndexes = <int>{};

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final doneCount = items.where((t) => t.status == 'completed').length;
    final errCount =
        items.where((t) => t.status == 'error' || t.status == 'failed').length;
    final runningItem = items
        .where((t) =>
            t.status != 'completed' &&
            t.status != 'error' &&
            t.status != 'failed')
        .lastOrNull;
    final isActive = runningItem != null;
    final ink = T3Colors.ink(context);
    final secondary = T3Colors.inkSecondary(context);
    final muted = T3Colors.inkMuted(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final statusColor = isActive
        ? widget.accent
        : (errCount > 0 ? T3Colors.amberOf(context) : T3Colors.greenOf(context));

    final summaryTitle = isActive
        ? (runningItem.title ?? 'Đang thực thi công cụ…')
        : 'Nhật ký thực thi · ${items.length} bước';

    return Container(
      decoration: BoxDecoration(
        color: T3Colors.surface(context),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: isActive
              ? widget.accent.withValues(alpha: 0.32)
              : T3Colors.border(context),
          width: 0.75,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              child: Row(
                children: [
                  if (isActive && !reduceMotion)
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: statusColor,
                      ),
                    )
                  else
                    Icon(
                      isActive
                          ? CupertinoIcons.bolt_fill
                          : (errCount > 0
                              ? CupertinoIcons.exclamationmark_circle_fill
                              : CupertinoIcons.checkmark_circle_fill),
                      size: 13.5,
                      color: statusColor,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      summaryTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (doneCount > 0)
                    _MiniStepPill(
                      text: '$doneCount xong',
                      color: T3Colors.greenOf(context),
                    ),
                  if (errCount > 0) ...[
                    const SizedBox(width: 4),
                    _MiniStepPill(
                      text: '$errCount lỗi',
                      color: T3Colors.redOf(context),
                    ),
                  ],
                  if (isActive) ...[
                    const SizedBox(width: 4),
                    _MiniStepPill(
                      text: '${doneCount + errCount}/${items.length}',
                      color: widget.accent,
                    ),
                  ],
                  const SizedBox(width: 6),
                  Icon(
                    _expanded
                        ? CupertinoIcons.chevron_up
                        : CupertinoIcons.chevron_down,
                    size: 12,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            Divider(height: 1, color: T3Colors.border(context)),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  indent: 30,
                  color: T3Colors.border(context).withValues(alpha: 0.6),
                ),
              _CompactToolStepRow(
                item: items[i],
                expanded: _expandedStepIndexes.contains(i),
                accent: widget.accent,
                secondary: secondary,
                ink: ink,
                muted: muted,
                onToggle: items[i].content.trim().isEmpty
                    ? null
                    : () => setState(() {
                          if (!_expandedStepIndexes.remove(i)) {
                            _expandedStepIndexes.add(i);
                          }
                        }),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _MiniStepPill extends StatelessWidget {
  const _MiniStepPill({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          fontFeatures: T3Colors.tabularDigits,
          color: color,
        ),
      ),
    );
  }
}

class _CompactToolStepRow extends StatelessWidget {
  const _CompactToolStepRow({
    required this.item,
    required this.expanded,
    required this.accent,
    required this.ink,
    required this.secondary,
    required this.muted,
    this.onToggle,
  });

  final AgentTimelineItem item;
  final bool expanded;
  final Color accent;
  final Color ink;
  final Color secondary;
  final Color muted;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final done = item.status == 'completed';
    final err = item.status == 'error' || item.status == 'failed';
    final color = err
        ? T3Colors.redOf(context)
        : (done ? T3Colors.greenOf(context) : accent);
    final hasOutput = item.content.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            child: Row(
              children: [
                if (!done && !err)
                  SizedBox(
                    width: 11,
                    height: 11,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: color,
                    ),
                  )
                else
                  Icon(
                    err
                        ? CupertinoIcons.xmark_circle_fill
                        : CupertinoIcons.checkmark_circle_fill,
                    size: 12.5,
                    color: color,
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.title ?? 'Thực thi công cụ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: secondary,
                    ),
                  ),
                ),
                if (hasOutput)
                  Icon(
                    expanded
                        ? CupertinoIcons.chevron_up
                        : CupertinoIcons.chevron_down,
                    size: 11,
                    color: muted,
                  ),
              ],
            ),
          ),
        ),
        if (hasOutput && expanded)
          Container(
            margin: const EdgeInsets.fromLTRB(30, 0, 10, 8),
            padding: const EdgeInsets.all(9),
            constraints: const BoxConstraints(maxHeight: 200),
            decoration: BoxDecoration(
              color: T3Colors.codeBg(context),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: T3Colors.border(context), width: 0.65),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                item.content.trim(),
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.45,
                  fontFamily: T3Colors.monoFontFamily,
                  fontFamilyFallback: T3Colors.monoFontFallback,
                  color: ink,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class LiveAgentStatusBanner extends StatelessWidget {
  const LiveAgentStatusBanner({
    super.key,
    required this.label,
    required this.engine,
    required this.accent,
    required this.onStop,
    this.canStop = true,
  });

  final String label;
  final AgentEngineId engine;
  final Color accent;
  final VoidCallback onStop;
  final bool canStop;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final ink = T3Colors.ink(context);
    final red = T3Colors.redOf(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 4, 20, 6),
      padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
      decoration: BoxDecoration(
        color: T3Colors.surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.30), width: 0.85),
        boxShadow: T3Colors.quietShadow(context),
      ),
      child: Row(
        children: [
          if (reduceMotion)
            Icon(CupertinoIcons.sparkles, size: 14, color: accent)
          else
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: accent,
              ),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: ink,
              ),
            ),
          ),
          if (canStop) ...[
            const SizedBox(width: 6),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: red,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(36, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onStop,
              icon: const Icon(CupertinoIcons.stop_fill, size: 11.5),
              label: const Text(
                'Dừng',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ChatTimelineBubble extends StatefulWidget {
  const ChatTimelineBubble({
    super.key,
    required this.item,
    required this.accent,
    this.streamTick,
    this.baseUrl = '',
    this.authToken = '',
    this.agentLabel,
  });

  final AgentTimelineItem item;
  final Color accent;
  final ValueListenable<int>? streamTick;
  final String baseUrl;
  final String authToken;
  final String? agentLabel;

  @override
  State<ChatTimelineBubble> createState() => _ChatTimelineBubbleState();
}

class _ChatTimelineBubbleState extends State<ChatTimelineBubble> {
  bool _thoughtExpanded = false;
  bool _toolExpanded = false;
  bool _copiedWholeMessage = false;
  int _feedbackVote = 0; // 0 = none, 1 = up, -1 = down

  void _copyMessage(String text) {
    Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.selectionClick();
    setState(() => _copiedWholeMessage = true);
    Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copiedWholeMessage = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final ink = T3Colors.ink(context);
    final secondary = T3Colors.inkSecondary(context);
    final muted = T3Colors.inkMuted(context);

    switch (item.role) {
      case AgentTimelineRole.user:
        return LayoutBuilder(
          builder: (context, constraints) {
            final maxBubbleWidth =
                (constraints.maxWidth * 0.72).clamp(260.0, 580.0);
            return Row(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: Container(
                    constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: T3Colors.userBubble(context),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(18),
                        topRight: Radius.circular(18),
                        bottomLeft: Radius.circular(18),
                        bottomRight: Radius.circular(6),
                      ),
                      border: Border.all(
                        color: T3Colors.userBubbleBorder(context),
                        width: 0.75,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                    if (item.attachments.isNotEmpty) ...[
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 6,
                        runSpacing: 6,
                        children: item.attachments.map((att) {
                          final hasLocalImg = att.isImage &&
                              att.localPath != null &&
                              File(att.localPath!).existsSync();
                          if (hasLocalImg) {
                            return GestureDetector(
                              onTap: () => _openImageLightbox(
                                context,
                                File(att.localPath!),
                                att.filename,
                              ),
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.file(
                                    File(att.localPath!),
                                    width: 170,
                                    height: 118,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            );
                          }
                          final remoteImgUrl = att.isImage
                              ? _resolveRemoteImageUrl(
                                  att.url.isNotEmpty ? att.url : att.path,
                                  widget.baseUrl,
                                )
                              : null;
                          if (remoteImgUrl != null && remoteImgUrl.isNotEmpty) {
                            final headers = widget.authToken.isNotEmpty
                                ? {'Authorization': 'Bearer ${widget.authToken}'}
                                : const <String, String>{};
                            return GestureDetector(
                              onTap: () => _openNetworkImageLightbox(
                                context,
                                remoteImgUrl,
                                headers,
                                att.filename,
                              ),
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.network(
                                    remoteImgUrl,
                                    headers: headers,
                                    width: 170,
                                    height: 118,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Container(
                                      width: 170,
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      color: T3Colors.surface(context),
                                      child: Text(
                                        att.filename,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 11.5, color: muted),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: T3Colors.surface(context),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: T3Colors.border(context),
                                width: 0.75,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  att.isImage
                                      ? CupertinoIcons.photo
                                      : CupertinoIcons.doc_text,
                                  size: 13,
                                  color: secondary,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    att.filename,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: ink,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                      if (item.content.isNotEmpty) const SizedBox(height: 8),
                    ],
                    if (item.content.isNotEmpty)
                      SelectableText(
                        item.content,
                        style: TextStyle(
                          color: ink,
                          fontSize: 14.5,
                          height: 1.5,
                          letterSpacing: -0.05,
                        ),
                      ),
                  ],
                ),
              ),
                ),
                const SizedBox(width: 9),
                Container(
                  width: 30,
                  height: 30,
                  margin: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(
                    color: widget.accent,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    CupertinoIcons.person_fill,
                    size: 15,
                    color: T3Colors.onAccent(context),
                  ),
                ),
              ],
            );
          },
        );

      case AgentTimelineRole.assistant:
        Widget buildAssistantBody() {
          final isStreaming = item.isStreaming;
          final headerTitle = widget.agentLabel ?? 'HQ Agent';
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 26,
                height: 26,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(
                  color: T3Colors.elevated(context),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: T3Colors.border(context),
                    width: 0.75,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  CupertinoIcons.chevron_left_slash_chevron_right,
                  size: 12.5,
                  color: ink,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Agent Header + Collapsible Reasoning Pill
                      Row(
                        children: [
                          Text(
                            headerTitle,
                            style: TextStyle(
                              fontSize: 13.2,
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                          if (item.thought.isNotEmpty) ...[
                            const SizedBox(width: 9),
                            InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => setState(
                                () => _thoughtExpanded = !_thoughtExpanded,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: T3Colors.activePillBg(context),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      isStreaming
                                          ? 'Đang suy nghĩ…'
                                          : 'Đã suy nghĩ ✓',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: T3Colors.activePillFg(context),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      _thoughtExpanded
                                          ? CupertinoIcons.chevron_up
                                          : CupertinoIcons.chevron_down,
                                      size: 10.5,
                                      color: T3Colors.activePillFg(context),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (item.thought.isNotEmpty && _thoughtExpanded)
                        Container(
                          margin: const EdgeInsets.only(top: 10, bottom: 4),
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                          decoration: BoxDecoration(
                            color:
                                T3Colors.elevated(context).withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(10),
                            border: Border(
                              left: BorderSide(
                                color: widget.accent.withValues(alpha: 0.65),
                                width: 2.5,
                              ),
                            ),
                          ),
                          child: SelectableText(
                            item.thought,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.55,
                              color: secondary,
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
              if (item.content.isNotEmpty) ...[
                if (isStreaming)
                  // Avoid expensive full Markdown AST reparsing during live token streaming.
                  Text(
                    item.content,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.62,
                      letterSpacing: -0.05,
                      color: ink,
                    ),
                  )
                else
                  MarkdownBody(
                    data: item.content,
                    selectable: true,
                    onTapLink: (text, href, title) {
                      if (href == null || href.trim().isEmpty) return;
                      _downloadOrOpenArtifact(
                        context,
                        rawHref: href,
                        baseUrl: widget.baseUrl,
                        authToken: widget.authToken,
                        suggestedName: text,
                      );
                    },
                    sizedImageBuilder: (config) {
                      final raw = config.uri.toString();
                      final resolved = _resolveRemoteImageUrl(raw, widget.baseUrl);
                      if (resolved == null || resolved.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      final headers = (!raw.startsWith('http://') && !raw.startsWith('https://')) ||
                              (widget.baseUrl.isNotEmpty && resolved.startsWith(widget.baseUrl.replaceAll(RegExp(r'/+$'), '')))
                          ? (widget.authToken.isNotEmpty
                              ? {'Authorization': 'Bearer ${widget.authToken}'}
                              : const <String, String>{})
                          : const <String, String>{};
                      final label = (config.alt?.isNotEmpty == true)
                          ? config.alt!
                          : (config.title?.isNotEmpty == true ? config.title! : 'Ảnh từ Agent');
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: GestureDetector(
                          onTap: () => _openNetworkImageLightbox(context, resolved, headers, label),
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 540, maxHeight: 380),
                                child: Image.network(
                                  resolved,
                                  headers: headers,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: T3Colors.elevated(context),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: T3Colors.border(context)),
                                    ),
                                    child: Text(
                                      'Không tải được ảnh: $label',
                                      style: TextStyle(fontSize: 12, color: muted),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    builders: {
                      'pre': _RichCodeBlockBuilder(),
                    },
                    styleSheet:
                        MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
                      p: TextStyle(
                        fontSize: 14.5,
                        height: 1.62,
                        letterSpacing: -0.05,
                        color: ink,
                      ),
                      h1: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        height: 1.35,
                        color: ink,
                      ),
                      h2: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        height: 1.35,
                        color: ink,
                      ),
                      h3: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                        color: ink,
                      ),
                      listBullet: TextStyle(
                        fontSize: 14.5,
                        color: secondary,
                      ),
                      blockquoteDecoration: BoxDecoration(
                        color: T3Colors.elevated(context).withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border(
                          left: BorderSide(
                            color: widget.accent.withValues(alpha: 0.6),
                            width: 3,
                          ),
                        ),
                      ),
                      code: TextStyle(
                        fontFamily: T3Colors.monoFontFamily,
                        fontFamilyFallback: T3Colors.monoFontFallback,
                        fontSize: 13,
                        color: ink,
                        backgroundColor: T3Colors.codeBg(context),
                      ),
                      codeblockPadding: const EdgeInsets.all(14),
                      codeblockDecoration: BoxDecoration(
                        color: T3Colors.codeBg(context),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: T3Colors.border(context),
                          width: 0.75,
                        ),
                      ),
                    ),
                  ),
                if (!isStreaming)
                  _ArtifactCardsStrip(
                    content: item.content,
                    baseUrl: widget.baseUrl,
                    authToken: widget.authToken,
                    accent: widget.accent,
                  ),
                if (!isStreaming) ...[
                  const SizedBox(height: 12),
                  Divider(
                    height: 1,
                    color: T3Colors.border(context).withValues(alpha: 0.6),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Tooltip(
                        message: 'Phản hồi hữu ích',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => setState(
                            () => _feedbackVote = _feedbackVote == 1 ? 0 : 1,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: Icon(
                              _feedbackVote == 1
                                  ? CupertinoIcons.hand_thumbsup_fill
                                  : CupertinoIcons.hand_thumbsup,
                              size: 14,
                              color: _feedbackVote == 1
                                  ? widget.accent
                                  : muted,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Tooltip(
                        message: 'Cần cải thiện',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => setState(
                            () => _feedbackVote = _feedbackVote == -1 ? 0 : -1,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: Icon(
                              _feedbackVote == -1
                                  ? CupertinoIcons.hand_thumbsdown_fill
                                  : CupertinoIcons.hand_thumbsdown,
                              size: 14,
                              color: _feedbackVote == -1
                                  ? T3Colors.amberOf(context)
                                  : muted,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _copyMessage(item.content),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _copiedWholeMessage
                                    ? CupertinoIcons.checkmark_alt
                                    : CupertinoIcons.doc_on_doc,
                                size: 13.5,
                                color: _copiedWholeMessage
                                    ? T3Colors.greenOf(context)
                                    : muted,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _copiedWholeMessage
                                    ? 'Đã sao chép'
                                    : 'Sao chép',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: _copiedWholeMessage
                                      ? T3Colors.greenOf(context)
                                      : muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (item.metrics != null &&
                          (item.metrics!.totalTokens > 0 ||
                              item.metrics!.tokensPerSec > 0))
                        _TurnMetricsBadge(metrics: item.metrics!),
                    ],
                  ),
                ] else if (item.metrics != null &&
                    item.metrics!.tokensPerSec > 0) ...[
                  const SizedBox(height: 8),
                  _TurnMetricsBadge(metrics: item.metrics!, live: true),
                ],
              ] else if (isStreaming)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: widget.accent,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Text(
                        'Đang phản hồi…',
                        style: TextStyle(fontSize: 13.5, color: secondary),
                      ),
                    ],
                  ),
                ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }

        if (item.isStreaming && widget.streamTick != null) {
          return RepaintBoundary(
            child: ValueListenableBuilder<int>(
              valueListenable: widget.streamTick!,
              builder: (_, __, ___) => buildAssistantBody(),
            ),
          );
        }
        return buildAssistantBody();

      case AgentTimelineRole.tool:
        final done = item.status == 'completed';
        final err = item.status == 'error' || item.status == 'failed';
        final hasOutput = item.content.trim().isNotEmpty;
        final statusColor = err
            ? T3Colors.redOf(context)
            : (done ? T3Colors.greenOf(context) : T3Colors.amberOf(context));
        final statusText = err ? 'Lỗi' : (done ? 'Hoàn tất' : 'Đang chạy');
        final statusIcon = err
            ? CupertinoIcons.xmark_circle_fill
            : (done
                ? CupertinoIcons.checkmark_circle_fill
                : CupertinoIcons.bolt_fill);

        return Container(
          decoration: BoxDecoration(
            color: T3Colors.surface(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: err
                  ? T3Colors.redOf(context).withValues(alpha: 0.35)
                  : T3Colors.border(context),
              width: 0.75,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: hasOutput
                    ? () => setState(() => _toolExpanded = !_toolExpanded)
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      if (!done && !err)
                        SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.7,
                            color: statusColor,
                          ),
                        )
                      else
                        Icon(statusIcon, size: 14, color: statusColor),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          item.title ?? 'Thực thi công cụ',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          statusText,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: statusColor,
                          ),
                        ),
                      ),
                      if (hasOutput) ...[
                        const SizedBox(width: 6),
                        Icon(
                          _toolExpanded
                              ? CupertinoIcons.chevron_up
                              : CupertinoIcons.chevron_down,
                          size: 12,
                          color: muted,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (hasOutput && !_toolExpanded)
                InkWell(
                  onTap: () => setState(() => _toolExpanded = true),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 9),
                    child: Text(
                      item.content.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: T3Colors.monoFontFamily,
                        fontFamilyFallback: T3Colors.monoFontFallback,
                        color: muted,
                      ),
                    ),
                  ),
                ),
              if (hasOutput && _toolExpanded) ...[
                Divider(height: 1, color: T3Colors.border(context)),
                Container(
                  color: T3Colors.codeBg(context),
                  padding: const EdgeInsets.all(12),
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      item.content.trim(),
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        fontFamily: T3Colors.monoFontFamily,
                        fontFamilyFallback: T3Colors.monoFontFallback,
                        color: ink,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );

      case AgentTimelineRole.system:
        return Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: T3Colors.elevated(context),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              item.content,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: muted,
              ),
            ),
          ),
        );
    }
  }
}

/// Renders Markdown fenced code blocks with a Studio header bar (language + 1-click Copy)
/// and platform-native monospace typography (`SF Mono` on macOS, `Cascadia Code` on Windows).
class _RichCodeBlockBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    var language = '';
    var code = element.textContent;
    if (element.children != null && element.children!.isNotEmpty) {
      final first = element.children!.first;
      if (first is md.Element && first.tag == 'code') {
        final cls = first.attributes['class'] ?? '';
        if (cls.startsWith('language-')) {
          language = cls.substring('language-'.length).trim();
        }
        code = first.textContent;
      }
    }
    if (code.endsWith('\n')) {
      code = code.substring(0, code.length - 1);
    }
    return _StudioCodeBlock(code: code, language: language);
  }
}

class _StudioCodeBlock extends StatefulWidget {
  const _StudioCodeBlock({required this.code, required this.language});

  final String code;
  final String language;

  @override
  State<_StudioCodeBlock> createState() => _StudioCodeBlockState();
}

class _StudioCodeBlockState extends State<_StudioCodeBlock> {
  bool _copied = false;

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.code));
    HapticFeedback.selectionClick();
    setState(() => _copied = true);
    Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.language.isEmpty ? 'code' : widget.language;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: T3Colors.codeBg(context),
        borderRadius: BorderRadius.circular(T3Colors.cardRadius),
        border: Border.all(color: T3Colors.border(context), width: 0.75),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
            decoration: BoxDecoration(
              color: T3Colors.codeHeaderBg(context),
              border: Border(
                bottom: BorderSide(color: T3Colors.border(context), width: 0.75),
              ),
            ),
            child: Row(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFamily: T3Colors.monoFontFamily,
                    fontFamilyFallback: T3Colors.monoFontFallback,
                    fontWeight: FontWeight.w600,
                    color: T3Colors.inkSecondary(context),
                  ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: _copy,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _copied
                              ? CupertinoIcons.checkmark_alt
                              : CupertinoIcons.doc_on_doc,
                          size: 12.5,
                          color: _copied
                              ? T3Colors.greenOf(context)
                              : T3Colors.inkSecondary(context),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied ? 'Đã chép' : 'Sao chép',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _copied
                                ? T3Colors.greenOf(context)
                                : T3Colors.inkSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(13),
            child: SelectableText(
              widget.code,
              style: TextStyle(
                fontFamily: T3Colors.monoFontFamily,
                fontFamilyFallback: T3Colors.monoFontFallback,
                fontSize: 12.8,
                height: 1.55,
                color: T3Colors.ink(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class InlineApprovalCard extends StatelessWidget {
  const InlineApprovalCard({
    super.key,
    required this.approval,
    required this.onDecision,
  });

  final AgentPendingApproval approval;
  final ValueChanged<String> onDecision;

  @override
  Widget build(BuildContext context) {
    final amber = T3Colors.amberOf(context);
    final accent = T3Colors.accent(context);
    final onAccent = T3Colors.onAccent(context);

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 6, 20, 6),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: T3Colors.surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: amber.withValues(alpha: 0.45),
          width: 0.9,
        ),
        boxShadow: T3Colors.quietShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.hand_raised_fill, size: 15, color: amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${approval.engine.displayName}: ${approval.title}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: T3Colors.ink(context),
                  ),
                ),
              ),
            ],
          ),
          if (approval.command.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: T3Colors.codeBg(context),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: T3Colors.border(context), width: 0.75),
              ),
              child: SelectableText(
                approval.command,
                style: TextStyle(
                  fontFamily: T3Colors.monoFontFamily,
                  fontFamilyFallback: T3Colors.monoFontFallback,
                  fontSize: 12.5,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: onAccent,
                  minimumSize: const Size(40, 36),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => onDecision('once'),
                child: const Text('Cho phép 1 lần'),
              ),
              if (approval.choices.contains('session'))
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: T3Colors.ink(context),
                    side: BorderSide(color: T3Colors.border(context)),
                    minimumSize: const Size(40, 36),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => onDecision('session'),
                  child: const Text('Cả phiên'),
                ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: T3Colors.redOf(context),
                  side: BorderSide(
                    color: T3Colors.redOf(context).withValues(alpha: 0.5),
                  ),
                  minimumSize: const Size(40, 36),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => onDecision('deny'),
                child: const Text('Từ chối'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String? _resolveRemoteImageUrl(String raw, String baseUrl) {
  var trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  if (trimmed.toLowerCase().startsWith('file://')) {
    trimmed = Uri.decodeFull(trimmed.substring(7));
    if (trimmed.length >= 3 &&
        trimmed[0] == '/' &&
        RegExp(r'[A-Za-z]').hasMatch(trimmed[1]) &&
        trimmed[2] == ':') {
      trimmed = trimmed.substring(1);
    }
  }
  final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  if (cleanBase.isEmpty) return null;
  if (trimmed.startsWith('/v1/')) {
    return '$cleanBase$trimmed';
  }
  if (trimmed.startsWith('/') || (trimmed.length >= 2 && trimmed[1] == ':')) {
    return '$cleanBase/v1/media/file?path=${Uri.encodeQueryComponent(trimmed)}';
  }
  return null;
}

class _ArtifactLink {
  const _ArtifactLink({required this.label, required this.href, required this.filename});
  final String label;
  final String href;
  final String filename;
}

List<_ArtifactLink> _extractArtifactLinks(String markdown) {
  final re = RegExp(r'(?<!!)\[([^\]]+)\]\(([^)\s]+)\)');
  final seen = <String>{};
  final out = <_ArtifactLink>[];
  for (final m in re.allMatches(markdown)) {
    final label = (m.group(1) ?? '').trim();
    final href = (m.group(2) ?? '').trim();
    if (!href.contains('/v1/media/file') && !href.toLowerCase().startsWith('file://')) {
      continue;
    }
    if (!seen.add(href)) continue;
    String filename = label.replaceFirst(RegExp(r'^📎\s*'), '').trim();
    final uri = Uri.tryParse(href);
    final pathParam = uri?.queryParameters['path'];
    if (pathParam != null && pathParam.isNotEmpty) {
      final base = pathParam.split(RegExp(r'[/\\]')).last;
      if (base.isNotEmpty) filename = base;
    }
    out.add(_ArtifactLink(label: label, href: href, filename: filename));
  }
  return out;
}

IconData _artifactIconForName(String name) {
  final low = name.toLowerCase();
  if (low.endsWith('.mp4') || low.endsWith('.mov') || low.endsWith('.webm') || low.endsWith('.mkv') || low.endsWith('.avi')) {
    return CupertinoIcons.film;
  }
  if (low.endsWith('.mp3') || low.endsWith('.wav') || low.endsWith('.m4a') || low.endsWith('.ogg') || low.endsWith('.flac')) {
    return CupertinoIcons.music_note_2;
  }
  if (low.endsWith('.pptx') || low.endsWith('.ppt') || low.endsWith('.key') || low.endsWith('.odp')) {
    return CupertinoIcons.rectangle_stack_fill;
  }
  if (low.endsWith('.pdf') || low.endsWith('.docx') || low.endsWith('.doc') || low.endsWith('.md') || low.endsWith('.txt')) {
    return CupertinoIcons.doc_text_fill;
  }
  if (low.endsWith('.xlsx') || low.endsWith('.xls') || low.endsWith('.csv')) {
    return CupertinoIcons.table_fill;
  }
  if (low.endsWith('.zip') || low.endsWith('.tar') || low.endsWith('.gz') || low.endsWith('.7z')) {
    return CupertinoIcons.archivebox_fill;
  }
  return CupertinoIcons.doc_fill;
}

Future<void> _openLocalFileWithOs(String filePath) async {
  if (Platform.isMacOS) {
    await Process.run('open', [filePath]);
  } else if (Platform.isWindows) {
    await Process.run('cmd', ['/c', 'start', '', filePath]);
  } else {
    await Process.run('xdg-open', [filePath]);
  }
}

Future<void> _downloadOrOpenArtifact(
  BuildContext context, {
  required String rawHref,
  required String baseUrl,
  required String authToken,
  String? suggestedName,
  bool saveAs = false,
}) async {
  final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  final trimmed = rawHref.trim();
  if ((trimmed.startsWith('http://') || trimmed.startsWith('https://')) &&
      (cleanBase.isEmpty || !trimmed.startsWith(cleanBase))) {
    final uri = Uri.tryParse(trimmed);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    return;
  }

  final resolved = _resolveRemoteImageUrl(trimmed, baseUrl);
  if (resolved == null) return;

  final uri = Uri.parse(resolved);
  final pathParam = uri.queryParameters['path'] ?? '';
  var filename = pathParam.isNotEmpty
      ? pathParam.split(RegExp(r'[/\\]')).last
      : ((suggestedName ?? '').replaceFirst(RegExp(r'^📎\s*'), '').trim());
  if (filename.isEmpty) filename = 'artifact';

  final headers = authToken.isNotEmpty
      ? <String, String>{'Authorization': 'Bearer $authToken'}
      : const <String, String>{};

  try {
    final resp = await http.get(uri, headers: headers).timeout(const Duration(seconds: 60));
    if (resp.statusCode != 200) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không tải được tệp ($filename): HTTP ${resp.statusCode}')),
        );
      }
      return;
    }

    String? targetPath;
    if (saveAs) {
      final savedUri = await FilePicker.saveFile(
        dialogTitle: 'Lưu thành phẩm',
        fileName: filename,
        bytes: resp.bodyBytes,
      );
      if (savedUri == null) return;
      targetPath = savedUri.toFilePath();
    } else {
      final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
      final outDir = Directory('$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}HQ AI Studio');
      if (!await outDir.exists()) {
        await outDir.create(recursive: true);
      }
      targetPath = '${outDir.path}${Platform.pathSeparator}$filename';
      await File(targetPath).writeAsBytes(resp.bodyBytes);
      await _openLocalFileWithOs(targetPath);
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(saveAs ? 'Đã lưu: $targetPath' : 'Đã tải và mở: $filename')),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi tải tệp $filename: $e')),
      );
    }
  }
}

class _ArtifactCardsStrip extends StatelessWidget {
  const _ArtifactCardsStrip({
    required this.content,
    required this.baseUrl,
    required this.authToken,
    required this.accent,
  });

  final String content;
  final String baseUrl;
  final String authToken;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final items = _extractArtifactLinks(content);
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: items.map((item) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: T3Colors.elevated(context),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: T3Colors.border(context)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_artifactIconForName(item.filename), size: 17, color: accent),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    item.filename,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: T3Colors.ink(context),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _downloadOrOpenArtifact(
                    context,
                    rawHref: item.href,
                    baseUrl: baseUrl,
                    authToken: authToken,
                    suggestedName: item.filename,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    child: Text(
                      'Mở',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: accent),
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _downloadOrOpenArtifact(
                    context,
                    rawHref: item.href,
                    baseUrl: baseUrl,
                    authToken: authToken,
                    suggestedName: item.filename,
                    saveAs: true,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    child: Text(
                      'Lưu',
                      style: TextStyle(fontSize: 12, color: T3Colors.inkMuted(context)),
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

void _openNetworkImageLightbox(
  BuildContext context,
  String url,
  Map<String, String> headers,
  String filename,
) {
  showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.86),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Stack(
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: Image.network(url, headers: headers, fit: BoxFit.contain),
              ),
            ),
          ),
          Positioned(
            top: 8,
            left: 8,
            right: 8,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    filename,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
                const Spacer(),
                IconButton.filled(
                  tooltip: 'Lưu ảnh về máy',
                  style: IconButton.styleFrom(backgroundColor: Colors.black54),
                  onPressed: () async {
                    final resp = await http.get(Uri.parse(url), headers: headers);
                    if (resp.statusCode == 200) {
                      await FilePicker.saveFile(
                        dialogTitle: 'Lưu ảnh',
                        fileName: filename.contains('.') ? filename : '$filename.png',
                        bytes: resp.bodyBytes,
                      );
                    }
                  },
                  icon: const Icon(CupertinoIcons.arrow_down_to_line, color: Colors.white, size: 17),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: Colors.black54),
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(CupertinoIcons.xmark, color: Colors.white, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

void _openImageLightbox(BuildContext context, File file, String filename) {
  showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.86),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Stack(
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: Image.file(file, fit: BoxFit.contain),
              ),
            ),
          ),
          Positioned(
            top: 8,
            left: 8,
            right: 8,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    filename,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Đóng xem ảnh',
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black54,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(CupertinoIcons.xmark, size: 16),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _TurnMetricsBadge extends StatelessWidget {
  const _TurnMetricsBadge({
    required this.metrics,
    this.live = false,
  });

  final AgentTurnMetrics metrics;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final muted = T3Colors.inkMuted(context);
    final accent = live ? T3Colors.greenOf(context) : muted;
    final prefix = metrics.estimated ? '~' : '';
    final parts = <String>[];
    if (live) {
      parts.add('${metrics.tokensPerSec.toStringAsFixed(1)} tok/s');
      if (metrics.outputTokens > 0) {
        parts.add('$prefix${formatCompactTokenCount(metrics.outputTokens)} tok');
      }
    } else {
      if (metrics.inputTokens > 0 || metrics.outputTokens > 0) {
        parts.add(
          '↑$prefix${formatCompactTokenCount(metrics.inputTokens)} · ↓$prefix${formatCompactTokenCount(metrics.outputTokens)} tok',
        );
      }
      if (metrics.tokensPerSec > 0) {
        parts.add('${metrics.tokensPerSec.toStringAsFixed(1)} tok/s');
      }
      if (metrics.durationMs > 0) {
        parts.add('${(metrics.durationMs / 1000.0).toStringAsFixed(1)}s');
      }
    }
    if (parts.isEmpty) return const SizedBox.shrink();

    final tooltip = [
      if (metrics.inputTokens > 0) 'Input: ${metrics.inputTokens} tokens',
      if (metrics.outputTokens > 0) 'Output: ${metrics.outputTokens} tokens',
      if (metrics.cacheReadTokens > 0) 'Cache read: ${metrics.cacheReadTokens} tokens',
      if (metrics.reasoningTokens > 0) 'Reasoning: ${metrics.reasoningTokens} tokens',
      if (metrics.ttftMs > 0) 'TTFT: ${metrics.ttftMs} ms',
      if (metrics.durationMs > 0) 'Thời gian: ${(metrics.durationMs / 1000.0).toStringAsFixed(2)} s',
      if (metrics.tokensPerSec > 0) 'Tốc độ: ${metrics.tokensPerSec.toStringAsFixed(1)} tok/s',
      if (metrics.estimated) '(Ước lượng từ độ dài stream)',
    ].join('\n');

    return Tooltip(
      message: tooltip,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (live) ...[
            Icon(CupertinoIcons.bolt_fill, size: 11, color: accent),
            const SizedBox(width: 3),
          ],
          Text(
            parts.join(' · '),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: accent,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
