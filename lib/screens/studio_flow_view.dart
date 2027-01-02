import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import '../widgets/t3_theme.dart';

/// Live animated architecture & data-flow diagram displaying real operational
/// activity across HQ AI Studio (Inputs · Agents · Gateway/MCP · Data Stores).
class StudioFlowView extends StatefulWidget {
  const StudioFlowView({
    super.key,
    required this.state,
    required this.onNavigateTarget,
  });

  final AgentState state;
  final void Function(String target) onNavigateTarget;

  @override
  State<StudioFlowView> createState() => _StudioFlowViewState();
}

class _FlowNodeData {
  const _FlowNodeData({
    required this.id,
    required this.col,
    required this.row,
    required this.group,
    required this.label,
    required this.subtitle,
    required this.badge,
    required this.navTarget,
    required this.eventCount,
    required this.active,
  });

  final String id;
  final int col;
  final int row;
  final String group;
  final String label;
  final String subtitle;
  final String badge;
  final String navTarget;
  final int eventCount;
  final bool active;

  factory _FlowNodeData.fromJson(Map<String, dynamic> j) => _FlowNodeData(
        id: (j['id'] ?? '').toString(),
        col: (j['col'] as num?)?.toInt() ?? 0,
        row: (j['row'] as num?)?.toInt() ?? 0,
        group: (j['group'] ?? 'store').toString(),
        label: (j['label'] ?? '').toString(),
        subtitle: (j['subtitle'] ?? '').toString(),
        badge: (j['badge'] ?? '').toString(),
        navTarget: (j['nav_target'] ?? 'threads').toString(),
        eventCount: (j['event_count'] as num?)?.toInt() ?? 0,
        active: j['active'] == true,
      );
}

class _FlowEdgeData {
  const _FlowEdgeData({
    required this.id,
    required this.source,
    required this.target,
    required this.category,
    required this.eventCount,
  });

  final String id;
  final String source;
  final String target;
  final String category;
  final int eventCount;

  factory _FlowEdgeData.fromJson(Map<String, dynamic> j) => _FlowEdgeData(
        id: (j['id'] ?? '').toString(),
        source: (j['source'] ?? '').toString(),
        target: (j['target'] ?? '').toString(),
        category: (j['category'] ?? 'run').toString(),
        eventCount: (j['event_count'] as num?)?.toInt() ?? 0,
      );
}

class _FlowPulse {
  _FlowPulse({
    required this.edgeId,
    required this.kind,
    required this.startedAtMs,
    this.durationMs = 1500,
    this.label = '',
  });

  final String edgeId;
  final String kind;
  final int startedAtMs;
  final int durationMs;
  final String label;

  double progress(int nowMs) =>
      ((nowMs - startedAtMs) / durationMs).clamp(0.0, 1.0);

  bool isExpired(int nowMs) => (nowMs - startedAtMs) > (durationMs + 420);
}

class _StudioFlowViewState extends State<StudioFlowView>
    with SingleTickerProviderStateMixin {
  static const Size _canvasSize = Size(1160, 640);
  static const double _nodeW = 196;
  static const double _nodeH = 74;

  static const List<String> _colTitles = [
    'ĐẦU VÀO & KÍCH HOẠT',
    'AGENTS & NHÓM AI',
    'GATEWAY & CẦU MCP',
    'KHO DỮ LIỆU THỰC TẾ',
  ];

  // Fallback topology so the diagram renders cleanly even before first snapshot completes.
  static const List<Map<String, dynamic>> _fallbackNodes = [
    {'id': 'user', 'col': 0, 'row': 0, 'group': 'input', 'label': 'Desktop / iOS', 'subtitle': 'Phiên chat & thao tác', 'badge': 'Sẵn sàng', 'nav_target': 'threads'},
    {'id': 'schedules', 'col': 0, 'row': 1, 'group': 'input', 'label': 'Lịch trình', 'subtitle': 'Hermes Cron & HQ Scheduler', 'badge': '0 lịch', 'nav_target': 'schedules'},
    {'id': 'connections', 'col': 0, 'row': 2, 'group': 'input', 'label': 'Kết nối ngoài', 'subtitle': 'Telegram · Discord · GitHub', 'badge': '0 bật', 'nav_target': 'links'},
    {'id': 'hq', 'col': 1, 'row': 0, 'group': 'agent', 'label': 'HQ Agent', 'subtitle': 'Native Engine', 'badge': 'Sẵn sàng', 'nav_target': 'threads'},
    {'id': 'hermes', 'col': 1, 'row': 1, 'group': 'agent', 'label': 'Hermes', 'subtitle': 'CLI & Cron Agent', 'badge': 'Sẵn sàng', 'nav_target': 'threads'},
    {'id': 'harness', 'col': 1, 'row': 2, 'group': 'agent', 'label': 'Harness', 'subtitle': 'DeepSeek / Claude CLI', 'badge': 'Sẵn sàng', 'nav_target': 'threads'},
    {'id': 'antigravity', 'col': 1, 'row': 3, 'group': 'agent', 'label': 'Antigravity', 'subtitle': 'IDE & ACP Agent', 'badge': 'Sẵn sàng', 'nav_target': 'threads'},
    {'id': 'muse', 'col': 1, 'row': 4, 'group': 'agent', 'label': 'Muse AI', 'subtitle': 'ACP v1 Agent', 'badge': 'Sẵn sàng', 'nav_target': 'threads'},
    {'id': 'groups', 'col': 1, 'row': 5, 'group': 'agent', 'label': 'Nhóm AI', 'subtitle': 'Multi-Agent / War Room', 'badge': 'Multi-Agent', 'nav_target': 'groups'},
    {'id': 'gateway', 'col': 2, 'row': 0, 'group': 'bridge', 'label': 'Agent Gateway', 'subtitle': 'FastAPI :8765 · /ws/events', 'badge': 'Online :8765', 'nav_target': 'settings'},
    {'id': 'mcp_memory', 'col': 2, 'row': 1, 'group': 'bridge', 'label': 'Memory MCP', 'subtitle': '/v1/mcp/memory', 'badge': '0 lượt', 'nav_target': 'studio'},
    {'id': 'mcp_vault', 'col': 2, 'row': 2, 'group': 'bridge', 'label': 'Vault MCP', 'subtitle': '/v1/mcp/vault', 'badge': '0 lượt', 'nav_target': 'studio'},
    {'id': 'memory_state', 'col': 3, 'row': 0, 'group': 'store', 'label': 'Working State', 'subtitle': 'Episodes & trạng thái phiên', 'badge': '—', 'nav_target': 'threads'},
    {'id': 'memory_facts', 'col': 3, 'row': 1, 'group': 'store', 'label': 'Shared Facts', 'subtitle': 'FTS5 + sqlite-vec', 'badge': '—', 'nav_target': 'studio'},
    {'id': 'vault_skills', 'col': 3, 'row': 2, 'group': 'store', 'label': 'Skills & Plugins', 'subtitle': 'Kho biên dịch dùng chung', 'badge': '—', 'nav_target': 'studio'},
    {'id': 'vault_repos', 'col': 3, 'row': 3, 'group': 'store', 'label': 'Kho Repo', 'subtitle': 'GitHub FTS5 local index', 'badge': '—', 'nav_target': 'studio'},
    {'id': 'telemetry', 'col': 3, 'row': 4, 'group': 'store', 'label': 'Telemetry', 'subtitle': 'Token & tốc độ tok/s', 'badge': '—', 'nav_target': 'threads'},
  ];

  late final Ticker _ticker;
  final TransformationController _transformCtrl = TransformationController();
  StreamSubscription<Map<String, dynamic>>? _flowSub;
  final Set<String> _seenEventIds = <String>{};
  final List<Timer> _replayTimers = <Timer>[];

  List<_FlowNodeData> _nodes =
      _fallbackNodes.map(_FlowNodeData.fromJson).toList();
  List<_FlowEdgeData> _edges = const [];
  Map<String, dynamic> _stats = const {};
  List<Map<String, dynamic>> _events = const [];
  final Map<String, int> _liveEdgeCounts = <String, int>{};
  final Map<String, int> _liveNodeCounts = <String, int>{};
  final Map<String, int> _nodeFlashMs = <String, int>{};
  final Map<String, String> _nodeFlashKind = <String, String>{};
  final List<_FlowPulse> _pulses = <_FlowPulse>[];

  bool _loading = false;
  bool _motionPaused = false;
  bool _inspectorOpen = true;
  String _kindFilter = 'all'; // all | write | read | mcp | sync | run
  String? _selectedNodeId;
  String? _hoveredNodeId;
  int _nowMs = 0;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _nowMs = DateTime.now().millisecondsSinceEpoch;
    _ticker = createTicker(_onTick);
    _flowSub = widget.state.flowEvents.listen(_onLiveEvent);
    unawaited(_loadSnapshot());
  }

  @override
  void dispose() {
    _cancelReplayTimers();
    _flowSub?.cancel();
    _ticker.dispose();
    _transformCtrl.dispose();
    super.dispose();
  }

  void _cancelReplayTimers() {
    for (final t in _replayTimers) {
      t.cancel();
    }
    _replayTimers.clear();
  }

  void _ensureTickerRunning() {
    if (!_ticker.isActive && mounted && !_motionPaused) {
      _ticker.start();
    }
  }

  void _onTick(Duration _) {
    if (!mounted) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _pulses.removeWhere((p) => p.isExpired(now));
    _nodeFlashMs.removeWhere((_, ts) => (now - ts) > 1650);
    setState(() {
      _nowMs = now;
    });
    if (_pulses.isEmpty && _nodeFlashMs.isEmpty && _ticker.isActive) {
      _ticker.stop();
    }
  }

  Future<void> _loadSnapshot() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _errorMsg = null;
    });
    final snap = await widget.state.client.fetchStudioFlowSnapshot();
    if (!mounted) return;
    if (snap == null || snap['ok'] != true) {
      setState(() {
        _loading = false;
        _errorMsg = widget.state.isConnected
            ? 'Không lấy được snapshot luồng (kiểm tra Gateway đã khởi động lại với bản mới).'
            : 'Chưa kết nối Gateway.';
      });
      return;
    }

    final nodesRaw = (snap['nodes'] as List?) ?? const [];
    final edgesRaw = (snap['edges'] as List?) ?? const [];
    final evsRaw = (snap['recent_events'] as List?) ?? const [];

    setState(() {
      if (nodesRaw.isNotEmpty) {
        _nodes = nodesRaw
            .whereType<Map<String, dynamic>>()
            .map(_FlowNodeData.fromJson)
            .toList();
      }
      _edges = edgesRaw
          .whereType<Map<String, dynamic>>()
          .map(_FlowEdgeData.fromJson)
          .toList();
      _stats = (snap['stats'] as Map?)?.cast<String, dynamic>() ?? const {};
      _events = evsRaw.whereType<Map<String, dynamic>>().toList().reversed.toList();
      for (final ev in _events) {
        final id = (ev['id'] ?? '').toString();
        if (id.isNotEmpty) _seenEventIds.add(id);
      }
      _loading = false;
    });
  }

  void _onLiveEvent(Map<String, dynamic> ev) {
    if (!mounted) return;
    final eid = (ev['id'] ?? '').toString();
    if (eid.isNotEmpty && !_seenEventIds.add(eid)) return;
    if (_seenEventIds.length > 400) {
      _seenEventIds.remove(_seenEventIds.first);
    }

    final hops = ((ev['hops'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.contains('->'))
        .toList();
    final kind = (ev['kind'] ?? 'run').toString();
    final label = (ev['label'] ?? '').toString();

    setState(() {
      _events = [ev, ..._events];
      if (_events.length > 100) {
        _events = _events.sublist(0, 100);
      }
      for (final h in hops) {
        _liveEdgeCounts[h] = (_liveEdgeCounts[h] ?? 0) + 1;
        final parts = h.split('->');
        if (parts.length == 2) {
          _liveNodeCounts[parts[0]] = (_liveNodeCounts[parts[0]] ?? 0) + 1;
          _liveNodeCounts[parts[1]] = (_liveNodeCounts[parts[1]] ?? 0) + 1;
        }
      }
    });

    _spawnPulsesForEvent(ev, fallbackLabel: label, fallbackKind: kind);
  }

  void _spawnPulsesForEvent(
    Map<String, dynamic> ev, {
    String fallbackLabel = '',
    String fallbackKind = 'run',
  }) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final hops = ((ev['hops'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.contains('->'))
        .toList();
    if (hops.isEmpty) {
      final s = (ev['source'] ?? '').toString();
      final t = (ev['target'] ?? '').toString();
      if (s.isNotEmpty && t.isNotEmpty) hops.add('$s->$t');
    }
    final kind = (ev['kind'] ?? fallbackKind).toString();
    final label = (ev['label'] ?? fallbackLabel).toString();
    final baseNow = DateTime.now().millisecondsSinceEpoch;

    if (_motionPaused || reduceMotion) {
      // Accessibility / reduced motion: static highlight flash only.
      setState(() {
        _nowMs = baseNow;
        for (final h in hops) {
          final parts = h.split('->');
          for (final nid in parts) {
            _nodeFlashMs[nid] = baseNow;
            _nodeFlashKind[nid] = kind;
          }
        }
      });
      return;
    }

    for (var i = 0; i < hops.length; i++) {
      final hop = hops[i];
      final parts = hop.split('->');
      final delayMs = i * 260;
      _pulses.add(
        _FlowPulse(
          edgeId: hop,
          kind: kind,
          startedAtMs: baseNow + delayMs,
          durationMs: 1350,
          label: i == hops.length - 1 ? label : '',
        ),
      );
      if (parts.length == 2) {
        _nodeFlashMs[parts[0]] = baseNow + delayMs;
        _nodeFlashKind[parts[0]] = kind;
        _nodeFlashMs[parts[1]] = baseNow + delayMs + 280;
        _nodeFlashKind[parts[1]] = kind;
      }
    }
    _ensureTickerRunning();
    setState(() {
      _nowMs = baseNow;
    });
  }

  void _replayRecentRealEvents() {
    _cancelReplayTimers();
    if (_events.isEmpty) return;
    final batch = _events.take(12).toList().reversed.toList();
    for (var i = 0; i < batch.length; i++) {
      final ev = batch[i];
      final t = Timer(Duration(milliseconds: i * 420), () {
        if (!mounted) return;
        _spawnPulsesForEvent(ev);
      });
      _replayTimers.add(t);
    }
  }

  Map<String, Rect> _computeNodeRects() {
    final byCol = <int, List<_FlowNodeData>>{};
    for (final n in _nodes) {
      byCol.putIfAbsent(n.col, () => []).add(n);
    }
    for (final list in byCol.values) {
      list.sort((a, b) => a.row.compareTo(b.row));
    }

    const padX = 48.0;
    const topY = 74.0;
    const bottomPad = 36.0;
    final usableW = _canvasSize.width - padX * 2 - _nodeW;
    final colStep = usableW / 3.0;
    final availH = _canvasSize.height - topY - bottomPad;

    final out = <String, Rect>{};
    byCol.forEach((col, items) {
      final x = padX + col * colStep;
      final n = items.length;
      final gap = n <= 1 ? 0.0 : (availH - n * _nodeH) / (n + 1);
      for (var i = 0; i < n; i++) {
        final y = topY + gap * (i + 1) + i * _nodeH;
        out[items[i].id] = Rect.fromLTWH(x, y, _nodeW, _nodeH);
      }
    });
    return out;
  }

  Color _kindColor(BuildContext context, String kind) => switch (kind) {
        'write' => T3Colors.accent(context),
        'read' => T3Colors.greenOf(context),
        'sync' => T3Colors.amberOf(context),
        'error' => T3Colors.redOf(context),
        'mcp' => T3Colors.accentSecondary(context),
        _ => T3Colors.engineBadgeColor(context, AgentEngineId.hq),
      };

  IconData _nodeIcon(String id) => switch (id) {
        'user' => CupertinoIcons.person_crop_circle,
        'schedules' => CupertinoIcons.clock_fill,
        'connections' => CupertinoIcons.link_circle_fill,
        'hq' => CupertinoIcons.bolt_fill,
        'hermes' => CupertinoIcons.compass_fill,
        'harness' => CupertinoIcons.hammer_fill,
        'antigravity' => CupertinoIcons.sparkles,
        'muse' => CupertinoIcons.wand_stars,
        'groups' => CupertinoIcons.person_3_fill,
        'gateway' => CupertinoIcons.arrow_branch,
        'mcp_memory' => CupertinoIcons.cube_box_fill,
        'mcp_vault' => CupertinoIcons.layers_alt_fill,
        'memory_state' => CupertinoIcons.doc_text_fill,
        'memory_facts' => CupertinoIcons.search_circle_fill,
        'vault_skills' => CupertinoIcons.wrench_fill,
        'vault_repos' => CupertinoIcons.folder_fill,
        'telemetry' => CupertinoIcons.speedometer,
        _ => CupertinoIcons.circle_fill,
      };

  bool _eventMatchesFilter(Map<String, dynamic> ev) {
    if (_kindFilter == 'all') return true;
    final k = (ev['kind'] ?? '').toString();
    if (_kindFilter == 'mcp') {
      return (ev['via'] ?? '').toString().startsWith('mcp_');
    }
    return k == _kindFilter;
  }

  @override
  Widget build(BuildContext context) {
    final rects = _computeNodeRects();
    final filteredEvents = _events.where(_eventMatchesFilter).toList();
    final focusNodeId = _hoveredNodeId ?? _selectedNodeId;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return ColoredBox(
      color: T3Colors.canvas(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTopToolbar(context, reduceMotion: reduceMotion),
          Divider(height: 1, thickness: 0.75, color: T3Colors.border(context)),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final showRightPanel = _inspectorOpen && constraints.maxWidth >= 900;
                return Row(
                  children: [
                    Expanded(
                      child: Stack(
                        children: [
                          if (_errorMsg != null)
                            Positioned(
                              top: 12,
                              left: 16,
                              right: 16,
                              child: _InlineWarningBanner(message: _errorMsg!),
                            ),
                          Positioned.fill(
                            child: InteractiveViewer(
                              transformationController: _transformCtrl,
                              constrained: false,
                              boundaryMargin: const EdgeInsets.all(140),
                              minScale: 0.45,
                              maxScale: 2.0,
                              child: SizedBox(
                                width: _canvasSize.width,
                                height: _canvasSize.height,
                                child: Stack(
                                  children: [
                                    // Column headers
                                    _buildColumnHeaders(context),
                                    // Animated Bézier connections + pulses
                                    Positioned.fill(
                                      child: RepaintBoundary(
                                        child: CustomPaint(
                                          painter: _FlowEdgesPainter(
                                            edges: _edges,
                                            rects: rects,
                                            pulses: _pulses,
                                            nowMs: _nowMs,
                                            focusNodeId: focusNodeId,
                                            kindFilter: _kindFilter,
                                            liveEdgeCounts: _liveEdgeCounts,
                                            baseBorderColor: T3Colors.border(context),
                                            kindColorBuilder: (k) => _kindColor(context, k),
                                            isDark: T3Colors.isDark(context),
                                            reduceMotion: reduceMotion || _motionPaused,
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Interactive Node Cards
                                    for (final node in _nodes)
                                      if (rects[node.id] != null)
                                        _buildNodePositioned(
                                          context,
                                          node: node,
                                          rect: rects[node.id]!,
                                          isSelected: _selectedNodeId == node.id,
                                          isDimmed: focusNodeId != null &&
                                              focusNodeId != node.id &&
                                              !_edges.any((e) =>
                                                  (e.source == focusNodeId && e.target == node.id) ||
                                                  (e.target == focusNodeId && e.source == node.id)),
                                        ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (showRightPanel) ...[
                      VerticalDivider(
                        width: 1,
                        thickness: 0.75,
                        color: T3Colors.border(context),
                      ),
                      SizedBox(
                        width: 300,
                        child: _buildSidePanel(context, filteredEvents),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopToolbar(BuildContext context, {required bool reduceMotion}) {
    final accent = T3Colors.accent(context);
    final repos = (_stats['repos'] as num?)?.toInt() ?? 0;
    final files = (_stats['repo_files'] as num?)?.toInt() ?? 0;
    final facts = (_stats['facts'] as num?)?.toInt() ?? 0;
    final episodes = (_stats['episodes'] as num?)?.toInt() ?? 0;

    return Container(
      color: T3Colors.surface(context),
      padding: EdgeInsets.fromLTRB(20, Platform.isMacOS ? 18 : 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Sơ đồ vận hành trực tiếp',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.25,
                        color: T3Colors.ink(context),
                      ),
                    ),
                    _StatusPill(
                      icon: widget.state.isConnected
                          ? CupertinoIcons.dot_radiowaves_left_right
                          : CupertinoIcons.wifi_slash,
                      label: widget.state.isConnected ? 'Live WS' : 'Offline',
                      color: widget.state.isConnected
                          ? T3Colors.greenOf(context)
                          : T3Colors.redOf(context),
                    ),
                    if (_stats.isNotEmpty)
                      Text(
                        '$repos repo · $files file · $episodes ep · $facts fact',
                        style: TextStyle(
                          fontSize: 12,
                          color: T3Colors.inkSecondary(context),
                          fontFeatures: T3Colors.tabularDigits,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Wrap(
                spacing: 4,
                children: [
                  _ToolbarIconBtn(
                    icon: _motionPaused || reduceMotion
                        ? CupertinoIcons.play_circle
                        : CupertinoIcons.pause_circle,
                    tooltip: _motionPaused
                        ? 'Tiếp tục hiệu ứng chuyển động'
                        : 'Tạm dừng hiệu ứng chuyển động',
                    active: _motionPaused,
                    onPressed: () {
                      setState(() {
                        _motionPaused = !_motionPaused;
                        if (_motionPaused && _ticker.isActive) {
                          _ticker.stop();
                        } else if (!_motionPaused && _pulses.isNotEmpty) {
                          _ensureTickerRunning();
                        }
                      });
                    },
                  ),
                  _ToolbarIconBtn(
                    icon: CupertinoIcons.goforward,
                    tooltip: 'Phát lại chuỗi hoạt động thật gần nhất',
                    onPressed: _events.isEmpty ? null : _replayRecentRealEvents,
                  ),
                  _ToolbarIconBtn(
                    icon: CupertinoIcons.arrow_counterclockwise,
                    tooltip: 'Đặt lại góc nhìn / zoom',
                    onPressed: () =>
                        _transformCtrl.value = Matrix4.identity(),
                  ),
                  _ToolbarIconBtn(
                    icon: CupertinoIcons.refresh,
                    tooltip: 'Làm mới số liệu thật từ Gateway',
                    onPressed: _loading ? null : () => unawaited(_loadSnapshot()),
                  ),
                  _ToolbarIconBtn(
                    icon: CupertinoIcons.sidebar_right,
                    tooltip: _inspectorOpen
                        ? 'Ẩn nhật ký & chi tiết node'
                        : 'Hiện nhật ký & chi tiết node',
                    active: _inspectorOpen,
                    onPressed: () =>
                        setState(() => _inspectorOpen = !_inspectorOpen),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Filter chips + Accessible legend (color + line style + label)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final f in const [
                ('all', 'Tất cả'),
                ('write', 'Ghi kho'),
                ('read', 'Lấy dùng'),
                ('mcp', 'MCP'),
                ('sync', 'Auto-Scan / Sync'),
                ('run', 'Điều phối'),
              ])
                _FilterChipBtn(
                  label: f.$2,
                  selected: _kindFilter == f.$1,
                  accent: accent,
                  onTap: () => setState(() => _kindFilter = f.$1),
                ),
              const SizedBox(width: 8),
              _LegendItem(color: T3Colors.accent(context), styleLabel: 'GHI', dash: 'solid'),
              _LegendItem(color: T3Colors.greenOf(context), styleLabel: 'ĐỌC', dash: 'dashed'),
              _LegendItem(color: T3Colors.amberOf(context), styleLabel: 'SYNC', dash: 'dotdash'),
              _LegendItem(color: T3Colors.redOf(context), styleLabel: 'LỖI', dash: 'solid'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildColumnHeaders(BuildContext context) {
    const padX = 48.0;
    final usableW = _canvasSize.width - padX * 2 - _nodeW;
    final colStep = usableW / 3.0;

    return Stack(
      children: [
        for (var c = 0; c < _colTitles.length; c++)
          Positioned(
            left: padX + c * colStep,
            top: 26,
            width: _nodeW,
            child: Center(
              child: Text(
                _colTitles[c],
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: T3Colors.inkMuted(context),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildNodePositioned(
    BuildContext context, {
    required _FlowNodeData node,
    required Rect rect,
    required bool isSelected,
    required bool isDimmed,
  }) {
    final flashTs = _nodeFlashMs[node.id];
    final flashAge = flashTs == null ? 99999 : (_nowMs - flashTs);
    final isFlashing = flashAge >= 0 && flashAge < 1400;
    final flashKind = _nodeFlashKind[node.id] ?? 'run';
    final flashColor = _kindColor(context, flashKind);
    final totalHits = node.eventCount + (_liveNodeCounts[node.id] ?? 0);

    final baseAccent = switch (node.group) {
      'input' => T3Colors.inkSecondary(context),
      'agent' => T3Colors.engineBadgeColor(
          context,
          AgentEngineId.fromWire(node.id),
        ),
      'bridge' => T3Colors.accentSecondary(context),
      _ => T3Colors.accent(context),
    };
    final ringColor = isFlashing
        ? flashColor
        : (isSelected ? T3Colors.accent(context) : (node.active ? T3Colors.greenOf(context) : T3Colors.border(context)));

    return Positioned(
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      child: Semantics(
        button: true,
        selected: isSelected,
        label: '${node.label}. ${node.subtitle}. ${node.badge}. $totalHits lượt hoạt động.',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hoveredNodeId = node.id),
          onExit: (_) => setState(() {
            if (_hoveredNodeId == node.id) _hoveredNodeId = null;
          }),
          child: GestureDetector(
            onTap: () => setState(() {
              _selectedNodeId = _selectedNodeId == node.id ? null : node.id;
              _inspectorOpen = true;
            }),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: isDimmed ? 0.38 : 1.0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: T3Colors.surface(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: ringColor,
                    width: (isSelected || isFlashing || node.active) ? 1.6 : 0.9,
                  ),
                  boxShadow: [
                    if (isFlashing)
                      BoxShadow(
                        color: flashColor.withValues(alpha: 0.32),
                        blurRadius: 18,
                        spreadRadius: 1,
                      )
                    else
                      ...T3Colors.quietShadow(context),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: baseAccent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Icon(_nodeIcon(node.id), size: 13, color: baseAccent),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            node.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: T3Colors.ink(context),
                            ),
                          ),
                        ),
                        if (totalHits > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: (isFlashing ? flashColor : T3Colors.elevated(context))
                                  .withValues(alpha: isFlashing ? 0.18 : 1.0),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '$totalHits',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                fontFeatures: T3Colors.tabularDigits,
                                color: isFlashing ? flashColor : T3Colors.inkSecondary(context),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      node.badge.isNotEmpty ? node.badge : node.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: node.active ? T3Colors.greenOf(context) : T3Colors.inkSecondary(context),
                        fontFeatures: T3Colors.tabularDigits,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSidePanel(BuildContext context, List<Map<String, dynamic>> filteredEvents) {
    final selected = _selectedNodeId == null
        ? null
        : _nodes.where((n) => n.id == _selectedNodeId).firstOrNull;
    final visibleEvents = selected == null
        ? filteredEvents
        : filteredEvents.where((ev) {
            return ev['source'] == selected.id ||
                ev['target'] == selected.id ||
                ev['via'] == selected.id;
          }).toList();

    return ColoredBox(
      color: T3Colors.sidebar(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (selected != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 10, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(_nodeIcon(selected.id), size: 15, color: T3Colors.accent(context)),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          selected.label,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: T3Colors.ink(context),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Bỏ chọn node',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        icon: const Icon(CupertinoIcons.xmark, size: 13),
                        onPressed: () => setState(() => _selectedNodeId = null),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    selected.subtitle,
                    style: TextStyle(fontSize: 11.5, color: T3Colors.inkSecondary(context)),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _StatusPill(
                        icon: CupertinoIcons.gauge,
                        label: selected.badge.isEmpty ? 'Sẵn sàng' : selected.badge,
                        color: T3Colors.accent(context),
                      ),
                      _StatusPill(
                        icon: CupertinoIcons.waveform_path,
                        label: '${selected.eventCount + (_liveNodeCounts[selected.id] ?? 0)} lượt',
                        color: T3Colors.inkSecondary(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(CupertinoIcons.arrow_up_right_square, size: 14),
                      label: const Text('Mở mục liên quan', style: TextStyle(fontSize: 12)),
                      onPressed: () => widget.onNavigateTarget(selected.navTarget),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, thickness: 0.75, color: T3Colors.border(context)),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(
              children: [
                Text(
                  selected == null ? 'NHẬT KÝ TRỰC TIẾP' : 'HOẠT ĐỘNG NODE',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: T3Colors.inkMuted(context),
                  ),
                ),
                const Spacer(),
                Text(
                  '${visibleEvents.length}',
                  style: TextStyle(
                    fontSize: 11,
                    fontFeatures: T3Colors.tabularDigits,
                    color: T3Colors.inkMuted(context),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: visibleEvents.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'Chưa có sự kiện phù hợp.\nKhi Agent gọi MCP, đọc/ghi kho hoặc gửi phiên, từng đường nối sẽ tự sáng & chuyển động tại đây.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: T3Colors.inkMuted(context),
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
                    itemCount: visibleEvents.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (ctx, idx) {
                      final ev = visibleEvents[idx];
                      final kind = (ev['kind'] ?? 'run').toString();
                      final color = _kindColor(ctx, kind);
                      final ts = T3Colors.relativeTime(ev['ts']?.toString());
                      final label = (ev['label'] ?? '').toString();
                      final detail = (ev['detail'] ?? '').toString();
                      final src = (ev['source'] ?? '').toString();
                      final via = (ev['via'] ?? '').toString();
                      final dst = (ev['target'] ?? '').toString();
                      final pathTxt = via.isNotEmpty ? '$src → $via → $dst' : '$src → $dst';
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _spawnPulsesForEvent(ev),
                        child: Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: T3Colors.surface(ctx),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: T3Colors.border(ctx), width: 0.75),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      switch (kind) {
                                        'write' => 'GHI',
                                        'read' => 'ĐỌC',
                                        'sync' => 'SYNC',
                                        'error' => 'LỖI',
                                        _ => 'RUN',
                                      },
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: color,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      pathTxt,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontFamily: T3Colors.monoFontFamily,
                                        fontFamilyFallback: T3Colors.monoFontFallback,
                                        color: T3Colors.inkMuted(ctx),
                                      ),
                                    ),
                                  ),
                                  if (ts.isNotEmpty)
                                    Text(
                                      ts,
                                      style: TextStyle(fontSize: 10, color: T3Colors.inkMuted(ctx)),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: T3Colors.ink(ctx),
                                ),
                              ),
                              if (detail.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  detail,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11, color: T3Colors.inkSecondary(ctx)),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _FlowEdgesPainter extends CustomPainter {
  _FlowEdgesPainter({
    required this.edges,
    required this.rects,
    required this.pulses,
    required this.nowMs,
    required this.focusNodeId,
    required this.kindFilter,
    required this.liveEdgeCounts,
    required this.baseBorderColor,
    required this.kindColorBuilder,
    required this.isDark,
    required this.reduceMotion,
  });

  final List<_FlowEdgeData> edges;
  final Map<String, Rect> rects;
  final List<_FlowPulse> pulses;
  final int nowMs;
  final String? focusNodeId;
  final String kindFilter;
  final Map<String, int> liveEdgeCounts;
  final Color baseBorderColor;
  final Color Function(String kind) kindColorBuilder;
  final bool isDark;
  final bool reduceMotion;

  Path _buildCurve(Rect from, Rect to) {
    final sameCol = (from.left - to.left).abs() < 40;
    final p = Path();
    if (sameCol) {
      final start = Offset(from.center.dx, from.bottom);
      final end = Offset(to.center.dx, to.top);
      p.moveTo(start.dx, start.dy);
      p.cubicTo(
        start.dx,
        start.dy + 22,
        end.dx,
        end.dy - 22,
        end.dx,
        end.dy,
      );
      return p;
    }
    final goingRight = to.center.dx > from.center.dx;
    final start = Offset(goingRight ? from.right : from.left, from.center.dy);
    final end = Offset(goingRight ? to.left : to.right, to.center.dy);
    final dx = (end.dx - start.dx).abs() * 0.48;
    p.moveTo(start.dx, start.dy);
    p.cubicTo(
      goingRight ? start.dx + dx : start.dx - dx,
      start.dy,
      goingRight ? end.dx - dx : end.dx + dx,
      end.dy,
      end.dx,
      end.dy,
    );
    return p;
  }

  void _drawDashed(Canvas canvas, Path path, Paint paint, String pattern) {
    if (pattern == 'solid') {
      canvas.drawPath(path, paint);
      return;
    }
    final segs = pattern == 'dashed' ? const [6.0, 5.0] : const [8.0, 4.0, 2.0, 4.0];
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      var i = 0;
      var draw = true;
      while (dist < metric.length) {
        final len = segs[i % segs.length];
        final next = math.min(dist + len, metric.length);
        if (draw) {
          canvas.drawPath(metric.extractPath(dist, next), paint);
        }
        dist = next;
        i++;
        draw = !draw;
      }
    }
  }

  void _drawArrowHead(Canvas canvas, PathMetric metric, Color color, double size) {
    if (metric.length < 4) return;
    final tan = metric.getTangentForOffset(metric.length - 1);
    if (tan == null) return;
    final angle = math.atan2(tan.vector.dy, tan.vector.dx);
    final tip = tan.position;
    final arrow = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(
        tip.dx - size * math.cos(angle - 0.48),
        tip.dy - size * math.sin(angle - 0.48),
      )
      ..lineTo(
        tip.dx - size * math.cos(angle + 0.48),
        tip.dy - size * math.sin(angle + 0.48),
      )
      ..close();
    canvas.drawPath(arrow, Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final activeEdgeMap = <String, _FlowPulse>{};
    for (final pulse in pulses) {
      if (!pulse.isExpired(nowMs)) {
        activeEdgeMap[pulse.edgeId] = pulse;
      }
    }

    // 1. Base topology edges
    for (final e in edges) {
      final from = rects[e.source];
      final to = rects[e.target];
      if (from == null || to == null) continue;
      final path = _buildCurve(from, to);

      final matchesFilter = kindFilter == 'all' || e.category == kindFilter;
      final touchesFocus = focusNodeId != null &&
          (e.source == focusNodeId || e.target == focusNodeId);
      final isHighlighted = touchesFocus || activeEdgeMap.containsKey(e.id);
      final hasHistory = (e.eventCount + (liveEdgeCounts[e.id] ?? 0)) > 0;

      double opacity = isDark ? 0.24 : 0.22;
      if (!matchesFilter) {
        opacity = 0.05;
      } else if (focusNodeId != null && !touchesFocus) {
        opacity = 0.07;
      } else if (isHighlighted) {
        opacity = 0.85;
      } else if (hasHistory) {
        opacity = isDark ? 0.45 : 0.38;
      }

      final baseColor = isHighlighted
          ? kindColorBuilder(activeEdgeMap[e.id]?.kind ?? e.category)
          : (hasHistory ? kindColorBuilder(e.category) : baseBorderColor);
      final pattern = switch (e.category) {
        'read' => 'dashed',
        'sync' => 'dotdash',
        _ => 'solid',
      };

      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isHighlighted ? 2.1 : (hasHistory ? 1.45 : 1.0)
        ..strokeCap = StrokeCap.round
        ..color = baseColor.withValues(alpha: opacity);

      _drawDashed(canvas, path, paint, pattern);

      if (isHighlighted || touchesFocus) {
        final metrics = path.computeMetrics().toList();
        if (metrics.isNotEmpty) {
          _drawArrowHead(canvas, metrics.last, baseColor.withValues(alpha: opacity), 7.5);
        }
      }
    }

    // 2. Animated traveling pulses for real flow events
    if (reduceMotion) return;
    for (final pulse in pulses) {
      final parts = pulse.edgeId.split('->');
      if (parts.length != 2) continue;
      final from = rects[parts[0]];
      final to = rects[parts[1]];
      if (from == null || to == null) continue;
      final t = pulse.progress(nowMs);
      if (t <= 0 || t >= 1) continue;

      final color = kindColorBuilder(pulse.kind);
      final path = _buildCurve(from, to);
      final metrics = path.computeMetrics().toList();
      if (metrics.isEmpty) continue;
      final metric = metrics.first;
      final dist = metric.length * t;
      final trailStart = math.max(0.0, dist - 56.0);

      // Glowing comet trail
      final trail = metric.extractPath(trailStart, dist);
      canvas.drawPath(
        trail,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round
          ..color = color.withValues(alpha: 0.72),
      );

      // Comet head
      final pos = metric.getTangentForOffset(dist)?.position;
      if (pos != null) {
        canvas.drawCircle(
          pos,
          9.5,
          Paint()..color = color.withValues(alpha: 0.24),
        );
        canvas.drawCircle(
          pos,
          4.4,
          Paint()..color = color,
        );
        canvas.drawCircle(
          pos,
          2.0,
          Paint()..color = Colors.white.withValues(alpha: 0.92),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FlowEdgesPainter oldDelegate) =>
      oldDelegate.nowMs != nowMs ||
      oldDelegate.focusNodeId != focusNodeId ||
      oldDelegate.kindFilter != kindFilter ||
      oldDelegate.edges != edges ||
      oldDelegate.pulses.length != pulses.length ||
      oldDelegate.reduceMotion != reduceMotion;
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.28), width: 0.75),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
              fontFeatures: T3Colors.tabularDigits,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChipBtn extends StatelessWidget {
  const _FilterChipBtn({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 28),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.14) : T3Colors.elevated(context),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? accent.withValues(alpha: 0.48) : T3Colors.border(context),
            width: 0.8,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? accent : T3Colors.inkSecondary(context),
          ),
        ),
      ),
    );
  }
}

class _ToolbarIconBtn extends StatelessWidget {
  const _ToolbarIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      style: active
          ? IconButton.styleFrom(
              backgroundColor: T3Colors.activeWash(context),
              foregroundColor: T3Colors.accent(context),
            )
          : null,
      icon: Icon(icon, size: 17),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.styleLabel,
    required this.dash,
  });

  final Color color;
  final String styleLabel;
  final String dash;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: const Size(18, 6),
          painter: _LegendLinePainter(color: color, dash: dash),
        ),
        const SizedBox(width: 4),
        Text(
          styleLabel,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: T3Colors.inkSecondary(context),
          ),
        ),
      ],
    );
  }
}

class _LegendLinePainter extends CustomPainter {
  _LegendLinePainter({required this.color, required this.dash});
  final Color color;
  final String dash;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    if (dash == 'solid') {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    } else if (dash == 'dashed') {
      canvas.drawLine(Offset(0, y), Offset(6, y), p);
      canvas.drawLine(Offset(10, y), Offset(17, y), p);
    } else {
      canvas.drawLine(Offset(0, y), Offset(7, y), p);
      canvas.drawCircle(Offset(11, y), 1.2, p);
      canvas.drawLine(Offset(14, y), Offset(18, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _LegendLinePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.dash != dash;
}

class _InlineWarningBanner extends StatelessWidget {
  const _InlineWarningBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final c = T3Colors.amberOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: 0.32), width: 0.8),
      ),
      child: Row(
        children: [
          Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 15, color: c),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12, color: T3Colors.ink(context)),
            ),
          ),
        ],
      ),
    );
  }
}
