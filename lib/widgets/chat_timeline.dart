import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../models/agent_models.dart';
import 't3_theme.dart';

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
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
      decoration: BoxDecoration(
        color: T3Colors.surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: T3Colors.border(context), width: 0.75),
        boxShadow: T3Colors.quietShadow(context),
      ),
      child: Row(
        children: [
          if (reduceMotion)
            Icon(CupertinoIcons.sparkles, size: 14, color: T3Colors.amberOf(context))
          else
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: T3Colors.amberOf(context),
              ),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: ink,
              ),
            ),
          ),
          if (canStop) ...[
            const SizedBox(width: 4),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: red,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(44, 44),
              ),
              onPressed: onStop,
              icon: const Icon(CupertinoIcons.stop_fill, size: 12),
              label: const Text(
                'Dừng',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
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
  });

  final AgentTimelineItem item;
  final Color accent;
  final ValueListenable<int>? streamTick;

  @override
  State<ChatTimelineBubble> createState() => _ChatTimelineBubbleState();
}

class _ChatTimelineBubbleState extends State<ChatTimelineBubble> {
  bool _thoughtExpanded = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final ink = T3Colors.ink(context);
    final secondary = T3Colors.inkSecondary(context);
    final muted = T3Colors.inkMuted(context);

    switch (item.role) {
      case AgentTimelineRole.user:
        return Align(
          alignment: Alignment.centerRight,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 320),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: T3Colors.userBubble(context),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(22),
                topRight: Radius.circular(22),
                bottomLeft: Radius.circular(22),
                bottomRight: Radius.circular(6),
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
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.file(
                            File(att.localPath!),
                            width: 140,
                            height: 100,
                            fit: BoxFit.cover,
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
                                  fontSize: 12.5,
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
                      fontSize: 16.5,
                      height: 1.44,
                      letterSpacing: -0.1,
                    ),
                  ),
              ],
            ),
          ),
        );

      case AgentTimelineRole.assistant:
        Widget buildAssistantBody() {
          final isStreaming = item.isStreaming;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (item.thought.isNotEmpty) ...[
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () =>
                      setState(() => _thoughtExpanded = !_thoughtExpanded),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.sparkles, size: 13, color: muted),
                        const SizedBox(width: 6),
                        Text(
                          'Quá trình suy nghĩ',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: muted,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          _thoughtExpanded
                              ? CupertinoIcons.chevron_down
                              : CupertinoIcons.chevron_right,
                          size: 12,
                          color: muted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_thoughtExpanded)
                  Container(
                    margin: const EdgeInsets.only(left: 5, top: 4, bottom: 10),
                    padding: const EdgeInsets.only(left: 14, top: 2, bottom: 2),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: T3Colors.border(context),
                          width: 1.5,
                        ),
                      ),
                    ),
                    child: SelectableText(
                      item.thought,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.52,
                        color: secondary,
                      ),
                    ),
                  ),
              ],
              if (item.content.isNotEmpty) ...[
                if (isStreaming)
                  // Avoid expensive full Markdown AST reparsing during live token streaming.
                  Text(
                    item.content,
                    style: TextStyle(
                      fontSize: 16.5,
                      height: 1.58,
                      letterSpacing: -0.1,
                      color: ink,
                    ),
                  )
                else
                  MarkdownBody(
                    data: item.content,
                    selectable: true,
                    styleSheet:
                        MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
                      p: TextStyle(
                        fontSize: 16.5,
                        height: 1.58,
                        letterSpacing: -0.1,
                        color: ink,
                      ),
                      h1: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: ink,
                      ),
                      h2: TextStyle(
                        fontSize: 18.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: ink,
                      ),
                      h3: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                      code: TextStyle(
                        fontFamily: 'Menlo',
                        fontSize: 13.5,
                        color: ink,
                        backgroundColor: T3Colors.codeBg(context),
                      ),
                      codeblockPadding: const EdgeInsets.all(14),
                      codeblockDecoration: BoxDecoration(
                        color: T3Colors.codeBg(context),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: T3Colors.border(context),
                          width: 0.75,
                        ),
                      ),
                    ),
                  ),
                if (!isStreaming) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      SizedBox(
                        width: 44,
                        height: 44,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          tooltip: 'Sao chép',
                          icon: Icon(
                            CupertinoIcons.doc_on_doc,
                            size: 16,
                            color: muted,
                          ),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: item.content));
                            HapticFeedback.selectionClick();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Đã sao chép nội dung'),
                                duration: Duration(seconds: 1),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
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
                          color: T3Colors.amberOf(context),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Text(
                        'Đang phản hồi…',
                        style: TextStyle(fontSize: 14.5, color: secondary),
                      ),
                    ],
                  ),
                ),
            ],
          );
        }

        if (item.isStreaming && widget.streamTick != null) {
          return ValueListenableBuilder<int>(
            valueListenable: widget.streamTick!,
            builder: (_, __, ___) => buildAssistantBody(),
          );
        }
        return buildAssistantBody();

      case AgentTimelineRole.tool:
        final done = item.status == 'completed';
        final err = item.status == 'error' || item.status == 'failed';
        return Container(
          margin: const EdgeInsets.only(left: 5),
          padding: const EdgeInsets.only(left: 14, top: 4, bottom: 4),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: T3Colors.border(context), width: 1.5),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: !done && !err
                    ? SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: T3Colors.amberOf(context),
                        ),
                      )
                    : Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: done
                              ? T3Colors.greenOf(context)
                              : T3Colors.redOf(context),
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title ?? 'Tool',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: secondary,
                      ),
                    ),
                    if (item.content.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item.content,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontFamily: 'Menlo',
                          color: muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );

      case AgentTimelineRole.system:
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              item.content,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: muted,
              ),
            ),
          ),
        );
    }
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
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: T3Colors.surface(context),
        borderRadius: BorderRadius.circular(20),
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
                    fontSize: 14.5,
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
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: T3Colors.codeBg(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: T3Colors.border(context), width: 0.75),
              ),
              child: SelectableText(
                approval.command,
                style: TextStyle(
                  fontFamily: 'Menlo',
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
                  minimumSize: const Size(44, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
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
                    minimumSize: const Size(44, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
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
                  minimumSize: const Size(44, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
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
