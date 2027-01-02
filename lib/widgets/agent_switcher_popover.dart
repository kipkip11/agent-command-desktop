import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import 't3_theme.dart';

/// Professional Unified Agent Switcher ComboBox (`pop-up-buttons.md` + `generative-ai.md`).
/// Surfaces active Engine/Profile, live status, Shared Memory Capsule readiness, and
/// lets the user filter and hand off instantly to any Core Engine or discovered Profile.
class UnifiedAgentSwitcherButton extends StatefulWidget {
  const UnifiedAgentSwitcherButton({
    super.key,
    required this.state,
  });

  final AgentState state;

  @override
  State<UnifiedAgentSwitcherButton> createState() =>
      _UnifiedAgentSwitcherButtonState();
}

class _UnifiedAgentSwitcherButtonState
    extends State<UnifiedAgentSwitcherButton> {
  bool _autoContinue = true;

  IconData _engineIcon(AgentEngineId engine) {
    return switch (engine) {
      AgentEngineId.hq => CupertinoIcons.sparkles,
      AgentEngineId.hermes => CupertinoIcons.paperplane_fill,
      AgentEngineId.harness => CupertinoIcons.cube_box_fill,
      AgentEngineId.antigravity => CupertinoIcons.bolt_circle_fill,
      AgentEngineId.muse => CupertinoIcons.wand_stars,
    };
  }

  String _engineSubtitle(AgentEngineId engine) {
    return switch (engine) {
      AgentEngineId.hq => 'Rust Native · Skills, Plugins, Design, Browser',
      AgentEngineId.hermes => 'Profiles theo vai trò · Routines & Connections',
      AgentEngineId.harness => 'Cordis Plugins · Deep Coding Sandbox',
      AgentEngineId.antigravity => 'Google ACP · Suy luận sâu & Luân phiên Quota',
      AgentEngineId.muse => 'Muse AI ACP · Creative & Coding Agent',
    };
  }

  Future<void> _openPopover() async {
    final st = widget.state;
    final session = st.activeSession;
    if (session == null || st.isHandingOff) return;

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.22),
      builder: (dialogCtx) => _AgentSwitcherDialog(
        state: st,
        activeSession: session,
        autoContinue: _autoContinue,
        onAutoContinueChanged: (v) => setState(() => _autoContinue = v),
        engineIcon: _engineIcon,
        engineSubtitle: _engineSubtitle,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final session = st.activeSession;
    if (session == null) return const SizedBox.shrink();

    final engine = session.engine;
    final badgeColor = T3Colors.engineBadgeColor(context, engine);
    final engineStatus = st.engines.where((e) => e.id == engine).firstOrNull;
    final online = engineStatus?.available ?? st.isConnected;
    final profileTag = (session.profile ?? '').trim();
    final isQuotaErr = st.activeErrorLooksLikeQuota;

    final label = st.isHandingOff
        ? 'Đang chuyển…'
        : profileTag.isNotEmpty && engine == AgentEngineId.hermes
            ? '${engine.shortLabel} · $profileTag'
            : engine.shortLabel;

    return Tooltip(
      message:
          'Chuyển Agent tức thì bằng Bộ nhớ chung (không đọc lại lịch sử cũ)',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: st.isHandingOff ? null : _openPopover,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: isQuotaErr
                  ? T3Colors.amberOf(context).withValues(alpha: 0.14)
                  : T3Colors.elevated(context),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: isQuotaErr
                    ? T3Colors.amberOf(context).withValues(alpha: 0.55)
                    : badgeColor.withValues(alpha: 0.35),
                width: 0.9,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (st.isHandingOff)
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: badgeColor,
                    ),
                  )
                else
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Icon(
                      _engineIcon(engine),
                      size: 11.5,
                      color: badgeColor,
                    ),
                  ),
                const SizedBox(width: 7),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: T3Colors.ink(context),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isQuotaErr
                        ? T3Colors.amberOf(context)
                        : online
                            ? T3Colors.greenOf(context)
                            : T3Colors.inkMuted(context),
                  ),
                ),
                const SizedBox(width: 5),
                Icon(
                  CupertinoIcons.chevron_up_chevron_down,
                  size: 11,
                  color: T3Colors.inkMuted(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AgentSwitcherDialog extends StatefulWidget {
  const _AgentSwitcherDialog({
    required this.state,
    required this.activeSession,
    required this.autoContinue,
    required this.onAutoContinueChanged,
    required this.engineIcon,
    required this.engineSubtitle,
  });

  final AgentState state;
  final AgentSessionSummary activeSession;
  final bool autoContinue;
  final ValueChanged<bool> onAutoContinueChanged;
  final IconData Function(AgentEngineId) engineIcon;
  final String Function(AgentEngineId) engineSubtitle;

  @override
  State<_AgentSwitcherDialog> createState() => _AgentSwitcherDialogState();
}

class _AgentSwitcherDialogState extends State<_AgentSwitcherDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  late bool _autoContinue;

  @override
  void initState() {
    super.initState();
    _autoContinue = widget.autoContinue;
    unawaited(widget.state.refreshSharedMemoryState());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _handoffTo(AgentEngineId target, {String? targetProfile}) {
    Navigator.of(context).pop();
    unawaited(
      widget.state.handoffActiveSession(
        target,
        targetProfile: targetProfile,
        reason: widget.state.activeErrorLooksLikeQuota
            ? 'quota_exhausted'
            : 'manual',
        autoContinue: _autoContinue,
      ),
    );
  }

  void _openFreshSession(AgentEngineId target, {String? profile}) {
    Navigator.of(context).pop();
    widget.state.selectEngine(target);
    if (profile != null && target == AgentEngineId.hermes) {
      widget.state.selectHermesProfile(profile);
    }
    unawaited(
      widget.state.startNewSession(
        engine: target,
        hermesProfile: profile,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final query = _searchCtrl.text.trim().toLowerCase();
    final memRes = st.activeMemoryState;
    final capsuleTok = (memRes?['capsule_tokens_est'] as num?)?.toInt() ?? 0;
    final hasWarmCapsule =
        memRes?['state'] != null && capsuleTok > 0;

    final hermesEngine =
        st.engines.where((e) => e.id == AgentEngineId.hermes).firstOrNull;
    final hermesProfiles = (hermesEngine?.profiles ?? const <AgentProfileOption>[])
        .where(
          (p) =>
              query.isEmpty ||
              p.name.toLowerCase().contains(query) ||
              p.id.toLowerCase().contains(query) ||
              'hermes'.contains(query),
        )
        .toList();

    final filteredEngines = AgentEngineId.values.where((e) {
      if (query.isEmpty) return true;
      return e.displayName.toLowerCase().contains(query) ||
          e.shortLabel.toLowerCase().contains(query) ||
          widget.engineSubtitle(e).toLowerCase().contains(query);
    }).toList();

    return Dialog(
      backgroundColor: T3Colors.surface(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: T3Colors.border(context), width: 0.9),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
              child: Row(
                children: [
                  Icon(
                    CupertinoIcons.arrow_right_arrow_left_circle_fill,
                    size: 18,
                    color: T3Colors.accent(context),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Chuyển đổi Agent làm việc',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: T3Colors.ink(context),
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'Môi trường HQ AI Studio · Đồng bộ Bộ nhớ chung',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: T3Colors.inkMuted(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      CupertinoIcons.xmark,
                      size: 14,
                      color: T3Colors.inkMuted(context),
                    ),
                  ),
                ],
              ),
            ),

            // Shared Memory Readiness Strip
            Container(
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: T3Colors.activeWash(context),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: T3Colors.accent(context).withValues(alpha: 0.25),
                  width: 0.75,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    CupertinoIcons.bolt_horizontal_circle_fill,
                    size: 14,
                    color: T3Colors.accent(context),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      hasWarmCapsule
                          ? 'Bộ nhớ chung sẵn sàng (~$capsuleTok tok) — Agent mới tiếp nối ngay không đọc lại transcript.'
                          : 'Bộ nhớ chung sẽ tự đóng gói trạng thái nén (≤450 tok) khi chuyển.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: T3Colors.ink(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Search box
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                decoration: InputDecoration(
                  hintText: 'Tìm nhanh Engine hoặc Job Agent (dev, qc, design…)',
                  hintStyle: TextStyle(
                    fontSize: 12.5,
                    color: T3Colors.inkMuted(context),
                  ),
                  prefixIcon: Icon(
                    CupertinoIcons.search,
                    size: 14,
                    color: T3Colors.inkMuted(context),
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  filled: true,
                  fillColor: T3Colors.elevated(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),

            Divider(height: 1, color: T3Colors.border(context)),

            // Scrollable Agent List
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                children: [
                  if (filteredEngines.isNotEmpty) ...[
                    _sectionHeader(context, 'CORE AGENT ENGINES'),
                    for (final e in filteredEngines) _buildEngineTile(context, e),
                  ],
                  if (hermesProfiles.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _sectionHeader(context, 'HERMES JOB AGENTS TRÊN MÁY'),
                    for (final p in hermesProfiles)
                      _buildProfileTile(context, p),
                  ],
                ],
              ),
            ),

            Divider(height: 1, color: T3Colors.border(context)),

            // Footer: Auto-continue toggle
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tự động tiếp tục công việc ngay sau khi chuyển',
                      style: TextStyle(
                        fontSize: 12,
                        color: T3Colors.inkSecondary(context),
                      ),
                    ),
                  ),
                  Transform.scale(
                    scale: 0.78,
                    child: Switch.adaptive(
                      value: _autoContinue,
                      onChanged: (v) {
                        setState(() => _autoContinue = v);
                        widget.onAutoContinueChanged(v);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: T3Colors.inkMuted(context),
        ),
      ),
    );
  }

  Widget _buildEngineTile(BuildContext context, AgentEngineId engine) {
    final st = widget.state;
    final isCurrent = widget.activeSession.engine == engine &&
        (engine != AgentEngineId.hermes ||
            (widget.activeSession.profile ?? '').isEmpty);
    final info = st.engines.where((x) => x.id == engine).firstOrNull;
    final online = info?.available ?? false;
    final badgeColor = T3Colors.engineBadgeColor(context, engine);

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: isCurrent ? T3Colors.activeWash(context) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: isCurrent
            ? Border.all(
                color: badgeColor.withValues(alpha: 0.4),
                width: 0.8,
              )
            : null,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: isCurrent ? null : () => _handoffTo(engine),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  widget.engineIcon(engine),
                  size: 15,
                  color: badgeColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          engine.displayName,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: T3Colors.ink(context),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: online
                                ? T3Colors.greenOf(context)
                                : T3Colors.inkMuted(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      widget.engineSubtitle(engine),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: T3Colors.inkMuted(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (isCurrent)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Đang dùng',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: badgeColor,
                    ),
                  ),
                )
              else ...[
                IconButton(
                  tooltip: 'Mở phiên mới với ${engine.shortLabel}',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  onPressed: () => _openFreshSession(engine),
                  icon: Icon(
                    CupertinoIcons.plus_circle,
                    size: 16,
                    color: T3Colors.inkMuted(context),
                  ),
                ),
                const SizedBox(width: 2),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: T3Colors.elevated(context),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    'Chuyển',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: T3Colors.ink(context),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProfileTile(BuildContext context, AgentProfileOption profile) {
    final isCurrent = widget.activeSession.engine == AgentEngineId.hermes &&
        widget.activeSession.profile == profile.id;
    final badgeColor =
        T3Colors.engineBadgeColor(context, AgentEngineId.hermes);

    return Container(
      margin: const EdgeInsets.only(bottom: 3),
      decoration: BoxDecoration(
        color: isCurrent ? T3Colors.activeWash(context) : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: isCurrent
            ? null
            : () => _handoffTo(AgentEngineId.hermes, targetProfile: profile.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              Icon(
                CupertinoIcons.person_crop_circle_fill,
                size: 18,
                color: badgeColor,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  profile.name,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: T3Colors.ink(context),
                  ),
                ),
              ),
              Text(
                'Hermes',
                style: TextStyle(
                  fontSize: 10.5,
                  color: T3Colors.inkMuted(context),
                ),
              ),
              const SizedBox(width: 8),
              if (!isCurrent)
                IconButton(
                  tooltip: 'Mở phiên mới (${profile.name})',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 26, minHeight: 26),
                  padding: EdgeInsets.zero,
                  onPressed: () => _openFreshSession(
                    AgentEngineId.hermes,
                    profile: profile.id,
                  ),
                  icon: Icon(
                    CupertinoIcons.plus_circle,
                    size: 15,
                    color: T3Colors.inkMuted(context),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
