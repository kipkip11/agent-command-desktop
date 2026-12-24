import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import 'antigravity_accounts_sheet.dart';
import 'hq_agent_config_sheet.dart';
import 't3_theme.dart';

Future<void> showModelAndQuotaSheet(
  BuildContext context, {
  required AgentState state,
  required Color accent,
}) async {
  await state.refreshQuota();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: T3Colors.surface(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => _ModelQuotaSheetBody(state: state, accent: accent),
  );
}

class _ModelQuotaSheetBody extends StatefulWidget {
  const _ModelQuotaSheetBody({required this.state, required this.accent});

  final AgentState state;
  final Color accent;

  @override
  State<_ModelQuotaSheetBody> createState() => _ModelQuotaSheetBodyState();
}

class _ModelQuotaSheetBodyState extends State<_ModelQuotaSheetBody> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onStateChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  static Color _quotaColor(double pct) {
    if (pct >= 50) return T3Colors.green;
    if (pct >= 20) return T3Colors.amber;
    return T3Colors.red;
  }

  static String _formatTokens(int count) {
    if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(2)}M';
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}K';
    return '$count';
  }

  static String _formatReset(String? iso) {
    if (iso == null || iso.trim().isEmpty) return '';
    final dt = DateTime.tryParse(iso.trim())?.toLocal();
    if (dt == null) return '';
    final diff = dt.difference(DateTime.now());
    final hm =
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    if (diff.isNegative) return 'Sắp reset';
    if (diff.inDays >= 1) {
      final remHours = diff.inHours % 24;
      return 'còn ${diff.inDays}n ${remHours}g ($hm)';
    }
    if (diff.inHours >= 1) {
      final remMins = diff.inMinutes % 60;
      return 'còn ${diff.inHours}g ${remMins}p ($hm)';
    }
    return 'còn ${diff.inMinutes.clamp(1, 59)}p ($hm)';
  }

  List<(String, List<AgentModelOption>)> _groupedModels(
    List<AgentModelOption> all,
  ) {
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? all
        : all.where((m) {
            return m.name.toLowerCase().contains(q) ||
                m.id.toLowerCase().contains(q) ||
                (m.group ?? '').toLowerCase().contains(q);
          }).toList();

    final map = <String, List<AgentModelOption>>{};
    for (final m in filtered) {
      final grp = (m.group ?? '').trim().isNotEmpty ? m.group!.trim() : 'Khác';
      map.putIfAbsent(grp, () => []).add(m);
    }
    return map.entries.map((e) => (e.key, e.value)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final activeEngine = st.selectedEngine;
    final engStatus = st.engines.where((e) => e.id == activeEngine).firstOrNull;
    final quota = st.quotaFor(activeEngine);
    final models = engStatus?.models ?? const <AgentModelOption>[];
    final grouped = _groupedModels(models);

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: (_, scrollCtrl) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
            child: Column(
            children: [
              // Header row: title + done button (Apple HIG Sheets)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 10, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Model & Token Quota',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          Text(
                            '${engStatus?.name ?? activeEngine.displayName} • ${models.length} model khả dụng',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: T3Colors.inkSecondary(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Xong'),
                    ),
                  ],
                ),
              ),

              // Engine Switcher (Segmented pills)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    for (final eng in AgentEngineId.values) ...[
                      Expanded(
                        child: _EngineSegmentChip(
                          label: eng.shortLabel,
                          selected: activeEngine == eng,
                          available: st.isEngineAvailable(eng),
                          accent: widget.accent,
                          onTap: () {
                            st.selectEngine(eng);
                            st.refreshQuota(engine: eng);
                          },
                        ),
                      ),
                      if (eng != AgentEngineId.values.last)
                        const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Search bar (Apple HIG Searching)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: CupertinoSearchTextField(
                  controller: _searchCtrl,
                  placeholder: 'Tìm model theo tên hoặc dòng (Neon, Opus, DeepSeek...)',
                  onChanged: (val) => setState(() => _query = val),
                ),
              ),
              const SizedBox(height: 10),

              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  children: [
                    _buildQuotaAndAccountCard(context, st, activeEngine, engStatus, quota),
                    const SizedBox(height: 14),

                    // Default option
                    _buildModelRow(
                      context,
                      title: 'Mặc định theo Engine',
                      subtitle: 'Tự động dùng model cấu hình mặc định trên máy chủ',
                      selected: st.selectedModelId == null,
                      onTap: () {
                        st.selectModel(null);
                        Navigator.of(context).pop();
                      },
                    ),

                    if (grouped.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            models.isEmpty
                                ? 'Engine ${activeEngine.displayName} chưa sẵn sàng hoặc chưa có model trên máy này.'
                                : 'Không tìm thấy model khớp "$_query".',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: T3Colors.inkSecondary(context),
                            ),
                          ),
                        ),
                      )
                    else
                      for (final (groupName, items) in grouped) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
                          child: Text(
                            '${groupName.toUpperCase()} (${items.length})',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                              color: T3Colors.inkMuted(context),
                            ),
                          ),
                        ),
                        Container(
                          decoration: BoxDecoration(
                            color: T3Colors.sidebar(context),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: T3Colors.border(context)),
                          ),
                          child: Column(
                            children: [
                              for (var i = 0; i < items.length; i++) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    indent: 14,
                                    color: T3Colors.border(context),
                                  ),
                                _buildModelRow(
                                  context,
                                  title: items[i].name,
                                  subtitle: items[i].id != items[i].name
                                      ? items[i].id
                                      : (items[i].description ?? ''),
                                  selected: st.selectedModelId == items[i].id,
                                  inGroup: true,
                                  onTap: () {
                                    st.selectModel(items[i].id);
                                    Navigator.of(context).pop();
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                  ],
                ),
              ),
            ],
          ),
          ),
        );
      },
    );
  }

  Widget _buildQuotaAndAccountCard(
    BuildContext context,
    AgentState st,
    AgentEngineId engine,
    AgentEngineStatus? engStatus,
    AgentEngineQuota? quota,
  ) {
    final email = quota?.accountEmail ?? engStatus?.accountEmail;
    final tier = quota?.accountTier ?? engStatus?.accountTier;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: T3Colors.sidebar(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: T3Colors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.gauge,
                size: 16,
                color: widget.accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  engine == AgentEngineId.antigravity
                      ? 'Quota Model & Tài khoản ACP'
                      : (engine == AgentEngineId.hq
                          ? 'HQ Agent (Rust) · Custom API & MCP'
                          : 'Token Usage & Ngữ cảnh'),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: T3Colors.ink(context),
                  ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: st.isReconnectingEngine
                    ? null
                    : () => st.reconnectEngine(engine),
                icon: st.isReconnectingEngine
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(CupertinoIcons.arrow_2_circlepath, size: 13),
                label: Text(
                  engine == AgentEngineId.hermes ? 'Kết nối lại' : 'Reset ACP',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Cập nhật Quota ngay',
                onPressed: st.isRefreshingQuota
                    ? null
                    : () => st.refreshQuota(force: true, engine: engine),
                icon: st.isRefreshingQuota
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(CupertinoIcons.refresh, size: 16),
              ),
            ],
          ),
          if (email != null && email.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  CupertinoIcons.person_crop_circle_fill,
                  size: 13,
                  color: T3Colors.inkSecondary(context),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    tier != null && tier.isNotEmpty ? '$email • $tier' : email,
                    style: TextStyle(
                      fontSize: 12,
                      color: T3Colors.inkSecondary(context),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          if (engine == AgentEngineId.hq) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () => showHqAgentConfigSheet(
                  context,
                  state: st,
                  accent: widget.accent,
                ),
                icon: const Icon(CupertinoIcons.slider_horizontal_3, size: 16),
                label: const Text('Cấu hình Custom API, Providers & MCP'),
              ),
            ),
          ],
          if (engine == AgentEngineId.antigravity &&
              st.supportsAntigravityProfiles) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final prof in st.antigravityProfiles)
                        ChoiceChip(
                          label: Text(
                            prof.name,
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: prof.id == st.activeAntigravityProfileId,
                          visualDensity: VisualDensity.compact,
                          onSelected: st.isManagingAntigravityProfile
                              ? null
                              : (sel) {
                                  if (!sel ||
                                      prof.id ==
                                          st.activeAntigravityProfileId) {
                                    return;
                                  }
                                  if (!prof.isDefault && !prof.signedIn) {
                                    final parentNav = Navigator.of(context);
                                    final parentCtx = parentNav.context;
                                    parentNav.pop();
                                    showAntigravityAccountsSheet(
                                      parentCtx,
                                      state: st,
                                      accent: widget.accent,
                                    );
                                    return;
                                  }
                                  st.activateAntigravityProfile(prof.id);
                                },
                        ),
                    ],
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(44, 36),
                  ),
                  onPressed: () {
                    final parentNav = Navigator.of(context);
                    final parentCtx = parentNav.context;
                    parentNav.pop();
                    showAntigravityAccountsSheet(
                      parentCtx,
                      state: st,
                      accent: widget.accent,
                    );
                  },
                  icon: const Icon(CupertinoIcons.person_2, size: 14),
                  label: const Text(
                    'Tài khoản',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
          if (engine == AgentEngineId.antigravity) ...[
            const SizedBox(height: 10),
            if (quota == null || (quota.groups.isEmpty && quota.error == null))
              Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Đang đọc quota từ agy usage --json (lần đầu mất ~4s)…',
                      style: TextStyle(
                        fontSize: 12,
                        color: T3Colors.inkSecondary(context),
                      ),
                    ),
                  ),
                ],
              )
            else if (quota.groups.isEmpty && quota.error != null)
              Text(
                'Không lấy được quota: ${quota.error}',
                style: const TextStyle(fontSize: 12, color: T3Colors.amber),
              )
            else
              for (final grp in quota.groups) ...[
                Text(
                  grp.name,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: T3Colors.ink(context),
                  ),
                ),
                const SizedBox(height: 6),
                for (final bucket in grp.buckets) _buildBucketGauge(context, bucket),
                const SizedBox(height: 8),
              ],
          ] else ...[
            const SizedBox(height: 8),
            _buildSessionTokenStats(context, quota?.tokenUsage ?? const {}),
          ],
        ],
      ),
    );
  }

  Widget _buildBucketGauge(BuildContext context, AgentQuotaBucket bucket) {
    final pct = bucket.remainingPercent;
    final frac = (bucket.remainingFraction ?? 0.0).clamp(0.0, 1.0);
    final barColor = pct == null ? T3Colors.inkMuted(context) : _quotaColor(pct);
    final resetStr = _formatReset(bucket.resetTime);
    final windowLabel = bucket.window == '5h'
        ? 'Cửa sổ 5 giờ'
        : (bucket.window == 'weekly' ? 'Giới hạn tuần' : bucket.name);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        label: '$windowLabel còn ${pct?.round() ?? 0}% $resetStr',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    windowLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ),
                if (resetStr.isNotEmpty)
                  Text(
                    '$resetStr • ',
                    style: TextStyle(
                      fontSize: 11,
                      color: T3Colors.inkMuted(context),
                    ),
                  ),
                Text(
                  pct == null ? '—' : '${pct.round()}%',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: barColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: frac,
                minHeight: 7,
                backgroundColor: T3Colors.elevated(context),
                valueColor: AlwaysStoppedAnimation<Color>(barColor),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSessionTokenStats(
    BuildContext context,
    Map<String, dynamic> usage,
  ) {
    final sess = usage['session'];
    final totals = usage['totals'];
    final rows = <Widget>[];

    if (sess is Map<String, dynamic>) {
      final inp = (sess['input_tokens'] as num?)?.toInt() ?? 0;
      final outp = (sess['output_tokens'] as num?)?.toInt() ?? 0;
      final cache = (sess['cache_read_tokens'] as num?)?.toInt() ?? 0;
      final surface = (sess['surface_tokens'] as num?)?.toInt() ?? 0;
      rows.add(
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            _tokenPill(context, 'Phiên In', _formatTokens(inp)),
            _tokenPill(context, 'Phiên Out', _formatTokens(outp)),
            if (cache > 0) _tokenPill(context, 'Cache hit', _formatTokens(cache)),
            if (surface > 0) _tokenPill(context, 'Context', _formatTokens(surface)),
          ],
        ),
      );
    }

    if (totals is Map<String, dynamic>) {
      final inp = (totals['input_tokens'] as num?)?.toInt() ?? 0;
      final outp = (totals['output_tokens'] as num?)?.toInt() ?? 0;
      if (inp + outp > 0) {
        if (rows.isNotEmpty) rows.add(const SizedBox(height: 8));
        rows.add(
          Text(
            'Tổng gần đây: ${_formatTokens(inp)} input • ${_formatTokens(outp)} output',
            style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context)),
          ),
        );
      }
    }

    if (rows.isEmpty) {
      return Text(
        'Chưa có thống kê token cho phiên hiện tại (bấm Refresh sau khi chạy lệnh).',
        style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context)),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }

  Widget _tokenPill(BuildContext context, String label, String val) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: T3Colors.elevated(context),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$label: $val',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: T3Colors.ink(context),
        ),
      ),
    );
  }

  Widget _buildModelRow(
    BuildContext context, {
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
    bool inGroup = false,
  }) {
    final child = InkWell(
      onTap: onTap,
      borderRadius: inGroup ? BorderRadius.zero : BorderRadius.circular(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: T3Colors.ink(context),
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: T3Colors.inkMuted(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (selected)
                Icon(
                  CupertinoIcons.checkmark_alt,
                  size: 18,
                  color: widget.accent,
                ),
            ],
          ),
        ),
      ),
    );

    if (inGroup) return child;
    return Container(
      decoration: BoxDecoration(
        color: T3Colors.sidebar(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: selected ? widget.accent : T3Colors.border(context)),
      ),
      child: child,
    );
  }
}

class _EngineSegmentChip extends StatelessWidget {
  const _EngineSegmentChip({
    required this.label,
    required this.selected,
    required this.available,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool available;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dotColor = available ? T3Colors.greenOf(context) : T3Colors.inkMuted(context);
    return Material(
      color: selected ? accent.withValues(alpha: 0.16) : T3Colors.elevated(context),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Container(
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? accent : T3Colors.border(context),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dotColor,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? accent : T3Colors.ink(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
