import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import '../widgets/t3_theme.dart';

enum StudioHubTab { skills, plugins, repos, agents, connections, routines }

/// Unified HQ AI Studio Hub (Library · GitHub Repo Vault · Job Agents & Multi-Agent Groups · Connections · Routines).
/// Keeps every cross-agent resource in one clean, non-overlapping workspace.
class StudioHubView extends StatefulWidget {
  const StudioHubView({
    super.key,
    required this.state,
    required this.onOpenThread,
  });

  final AgentState state;
  final VoidCallback onOpenThread;

  @override
  State<StudioHubView> createState() => _StudioHubViewState();
}

class _StudioHubViewState extends State<StudioHubView> {
  static const List<String> _coreAgents = ['hq', 'hermes', 'harness', 'antigravity'];

  StudioHubTab _tab = StudioHubTab.skills;
  bool _loading = false;
  String? _statusMsg;

  List<Map<String, dynamic>> _skills = const [];
  List<Map<String, dynamic>> _plugins = const [];
  List<Map<String, dynamic>> _repos = const [];
  List<String> _repoCategories = const [];
  String _selectedCategory = 'all';
  List<Map<String, dynamic>> _agents = const [];
  List<Map<String, dynamic>> _agentGroups = const [];
  Map<String, dynamic>? _activeGroupDetail;
  List<Map<String, dynamic>> _connections = const [];
  List<Map<String, dynamic>> _routines = const [];

  final TextEditingController _groupMsgCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_refreshTab());
  }

  @override
  void dispose() {
    _groupMsgCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    setState(() => _statusMsg = msg);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
    );
  }

  Future<void> _refreshTab() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final c = widget.state.client;
    try {
      switch (_tab) {
        case StudioHubTab.skills:
          _skills = await c.fetchVaultSkills();
        case StudioHubTab.plugins:
          _plugins = await c.fetchVaultPlugins();
        case StudioHubTab.repos:
          final (repos, cats) = await c.fetchVaultRepos(category: _selectedCategory);
          _repos = repos;
          if (cats.isNotEmpty) _repoCategories = cats;
        case StudioHubTab.agents:
          _agents = await c.fetchStudioAgents();
          _agentGroups = await c.fetchAgentGroups();
          if (_activeGroupDetail != null) {
            final gid = _activeGroupDetail!['group_id']?.toString() ?? '';
            if (gid.isNotEmpty) {
              _activeGroupDetail = await c.fetchAgentGroupDetail(gid);
            }
          }
        case StudioHubTab.connections:
          _connections = await c.fetchStudioConnections();
        case StudioHubTab.routines:
          _routines = await c.fetchStudioRoutines();
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleAgentBinding({
    required String kind,
    required String itemId,
    required List<String> current,
    required String agent,
  }) async {
    final next = Set<String>.from(current);
    if (next.contains(agent)) {
      next.remove(agent);
    } else {
      next.add(agent);
    }
    final list = next.toList();
    final c = widget.state.client;
    try {
      if (kind == 'skill') {
        await c.setSkillAgents(itemId, list);
      } else if (kind == 'plugin') {
        await c.setPluginAgents(itemId, list);
      } else if (kind == 'repo') {
        await c.setRepoAgents(itemId, list);
      }
      await _refreshTab();
    } catch (e) {
      _toast('Lỗi cập nhật: $e');
    }
  }

  Future<void> _compileSkill(String slug) async {
    try {
      final res = await widget.state.client.compileSkillToPlugin(slug);
      _toast('Đã chuyển hóa "$slug" → Plugin "${res['plugin']?['id'] ?? slug}" (+ gói Harness)!');
      setState(() => _tab = StudioHubTab.plugins);
      await _refreshTab();
    } catch (e) {
      _toast('Chuyển hóa thất bại: $e');
    }
  }

  Future<void> _openCreateSkillDialog() async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: T3Colors.surface(ctx),
        title: const Text('Tạo Skill mới vào Kho HQ AI Studio'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Tên Skill (slug)')),
              const SizedBox(height: 8),
              TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Mô tả ngắn')),
              const SizedBox(height: 8),
              TextField(
                controller: bodyCtrl,
                maxLines: 6,
                decoration: const InputDecoration(labelText: 'Nội dung hướng dẫn (Markdown)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lưu vào Kho')),
        ],
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty && bodyCtrl.text.trim().isNotEmpty) {
      try {
        await widget.state.client.saveVaultSkill({
          'slug': nameCtrl.text.trim(),
          'name': nameCtrl.text.trim(),
          'description': descCtrl.text.trim(),
          'content': bodyCtrl.text.trim(),
          'assigned_agents': _coreAgents,
        });
        _toast('Đã tạo Skill và đồng bộ cho cả 4 Agent.');
        await _refreshTab();
      } catch (e) {
        _toast('Lỗi tạo Skill: $e');
      }
    }
    nameCtrl.dispose();
    descCtrl.dispose();
    bodyCtrl.dispose();
  }

  Future<void> _openAddRepoDialog() async {
    final urlCtrl = TextEditingController();
    String category = '';
    final selectedAgents = {'hq', 'hermes', 'harness'};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: T3Colors.surface(ctx),
          title: const Text('Thêm Repo GitHub vào Kho Repo'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'URL Repo GitHub',
                    hintText: 'https://github.com/owner/repo',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: category.isEmpty ? null : category,
                  decoration: const InputDecoration(labelText: 'Phân loại tính năng (để trống = tự nhận diện)'),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('Tự động phân loại')),
                    DropdownMenuItem(value: 'ui-design', child: Text('UI / Design')),
                    DropdownMenuItem(value: 'backend-api', child: Text('Backend / API')),
                    DropdownMenuItem(value: 'ai-agents', child: Text('AI / Agents')),
                    DropdownMenuItem(value: 'scraping-data', child: Text('Scraping / Data')),
                    DropdownMenuItem(value: 'mobile-flutter', child: Text('Mobile / Flutter')),
                    DropdownMenuItem(value: 'devops-infra', child: Text('DevOps / Infra')),
                    DropdownMenuItem(value: 'security-qa', child: Text('Security / QA')),
                    DropdownMenuItem(value: 'tools-cli', child: Text('Tools / CLI')),
                  ],
                  onChanged: (v) => setD(() => category = v ?? ''),
                ),
                const SizedBox(height: 12),
                const Text('Áp dụng cho Agent:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: _coreAgents
                      .map(
                        (a) => FilterChip(
                          label: Text(a.toUpperCase(), style: const TextStyle(fontSize: 11.5)),
                          selected: selectedAgents.contains(a),
                          onSelected: (v) => setD(() => v ? selectedAgents.add(a) : selectedAgents.remove(a)),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clone & Lập chỉ mục')),
          ],
        ),
      ),
    );
    if (ok == true && urlCtrl.text.trim().isNotEmpty) {
      setState(() => _loading = true);
      try {
        await widget.state.client.addVaultRepo(
          url: urlCtrl.text.trim(),
          category: category,
          assignedAgents: selectedAgents.toList(),
        );
        _toast('Đã nạp Repo, phân loại & lập chỉ mục FTS5/RepoMap xong!');
        await _refreshTab();
      } catch (e) {
        _toast('Lỗi nạp Repo: $e');
        if (mounted) setState(() => _loading = false);
      }
    }
    urlCtrl.dispose();
  }

  Future<void> _openCreateAgentDialog() async {
    final nameCtrl = TextEditingController();
    final roleCtrl = TextEditingController();
    final promptCtrl = TextEditingController();
    String engine = 'hermes';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: T3Colors.surface(ctx),
          title: const Text('Tạo Job Agent theo công việc'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Tên Agent (VD: Backend Reviewer, SEO Writer)')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: engine,
                  decoration: const InputDecoration(labelText: 'Động cơ nền (Engine)'),
                  items: const [
                    DropdownMenuItem(value: 'hermes', child: Text('Hermes Agent (tạo profile thật trên máy)')),
                    DropdownMenuItem(value: 'hq', child: Text('HQ Agent (Rust native siêu nhanh)')),
                    DropdownMenuItem(value: 'harness', child: Text('DeepSeek Harness')),
                    DropdownMenuItem(value: 'antigravity', child: Text('Antigravity IDE')),
                  ],
                  onChanged: (v) => setD(() => engine = v ?? 'hermes'),
                ),
                const SizedBox(height: 8),
                TextField(controller: roleCtrl, decoration: const InputDecoration(labelText: 'Vai trò ngắn')),
                const SizedBox(height: 8),
                TextField(
                  controller: promptCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'System Prompt / SOUL.md'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tạo Agent')),
          ],
        ),
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      try {
        await widget.state.client.createStudioAgent({
          'name': nameCtrl.text.trim(),
          'engine': engine,
          'role': roleCtrl.text.trim(),
          'system_prompt': promptCtrl.text.trim(),
        });
        _toast('Đã tạo Job Agent "${nameCtrl.text.trim()}"!');
        await _refreshTab();
      } catch (e) {
        _toast('Lỗi tạo Agent: $e');
      }
    }
    nameCtrl.dispose();
    roleCtrl.dispose();
    promptCtrl.dispose();
  }

  Future<void> _openCreateAgentGroupDialog() async {
    final nameCtrl = TextEditingController(text: 'Nhóm Trio (Hermes + Harness + Antigravity)');
    String mode = 'parallel_council';
    final selected = <String>{'core:hermes', 'core:harness', 'core:antigravity'};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: T3Colors.surface(ctx),
          title: const Text('Tạo Group Multi-Agent điều phối'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Tên Nhóm Agent')),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: mode,
                    decoration: const InputDecoration(labelText: 'Chế độ điều phối'),
                    items: const [
                      DropdownMenuItem(value: 'parallel_council', child: Text('Hội đồng song song (Tất cả cùng phân tích)')),
                      DropdownMenuItem(value: 'sequential_pipeline', child: Text('Dây chuyền tuần tự (A → B → C)')),
                      DropdownMenuItem(value: 'lead_dag', child: Text('Lead DAG (Tự chia việc & tổng hợp)')),
                      DropdownMenuItem(value: 'mention_manual', child: Text('Gọi theo @mention thủ công')),
                    ],
                    onChanged: (v) => setD(() => mode = v ?? 'parallel_council'),
                  ),
                  const SizedBox(height: 12),
                  const Text('Chọn thành viên trong Nhóm:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _agents.map((a) {
                      final aid = a['agent_id'].toString();
                      return FilterChip(
                        label: Text('${a['name']} (${a['engine']})', style: const TextStyle(fontSize: 11.5)),
                        selected: selected.contains(aid),
                        onSelected: (v) => setD(() => v ? selected.add(aid) : selected.remove(aid)),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tạo Nhóm')),
          ],
        ),
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty && selected.isNotEmpty) {
      try {
        final res = await widget.state.client.saveAgentGroup({
          'name': nameCtrl.text.trim(),
          'mode': mode,
          'members': selected.toList(),
          'workspace_cwd': widget.state.selectedWorkspace?.path ?? '',
        });
        _activeGroupDetail = res['group'] as Map<String, dynamic>?;
        _toast('Đã tạo Nhóm Agent "${nameCtrl.text.trim()}"!');
        await _refreshTab();
      } catch (e) {
        _toast('Lỗi tạo Nhóm: $e');
      }
    }
    nameCtrl.dispose();
  }

  Future<void> _openCreateRoutineDialog() async {
    final nameCtrl = TextEditingController();
    final promptCtrl = TextEditingController();
    String source = 'hq';
    String cronCtrlText = '0 8 * * *';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: T3Colors.surface(ctx),
          title: const Text('Tạo Lịch trình tự động (Routine)'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Tên Routine')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: source,
                  decoration: const InputDecoration(labelText: 'Agent thực thi'),
                  items: const [
                    DropdownMenuItem(value: 'hq', child: Text('HQ Agent (Scheduler)')),
                    DropdownMenuItem(value: 'hermes', child: Text('Hermes Agent (Cron)')),
                  ],
                  onChanged: (v) => setD(() => source = v ?? 'hq'),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  initialValue: cronCtrlText,
                  onChanged: (v) => cronCtrlText = v,
                  decoration: InputDecoration(
                    labelText: source == 'hermes' ? 'Biểu thức Cron (VD: 0 8 * * *)' : 'Chu kỳ lặp (giây, VD: 3600)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: promptCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'Prompt công việc cần tự động chạy'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tạo Routine')),
          ],
        ),
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty && promptCtrl.text.trim().isNotEmpty) {
      try {
        await widget.state.client.saveStudioRoutine({
          'source': source,
          'name': nameCtrl.text.trim(),
          'prompt': promptCtrl.text.trim(),
          if (source == 'hermes') 'cron_expr': cronCtrlText.trim() else 'interval_secs': int.tryParse(cronCtrlText.trim()) ?? 3600,
        });
        _toast('Đã tạo Routine "${nameCtrl.text.trim()}"!');
        await _refreshTab();
      } catch (e) {
        _toast('Lỗi tạo Routine: $e');
      }
    }
    nameCtrl.dispose();
    promptCtrl.dispose();
  }

  Future<void> _sendGroupMessage() async {
    final gid = _activeGroupDetail?['group_id']?.toString() ?? '';
    final txt = _groupMsgCtrl.text.trim();
    if (gid.isEmpty || txt.isEmpty) return;
    _groupMsgCtrl.clear();
    try {
      await widget.state.client.sendAgentGroupMessage(gid, txt);
      _activeGroupDetail = await widget.state.client.fetchAgentGroupDetail(gid);
      if (mounted) setState(() {});
      // Poll once after a short moment so agent replies appear cleanly
      Future<void>.delayed(const Duration(seconds: 3), () async {
        if (!mounted || _activeGroupDetail?['group_id'] != gid) return;
        final updated = await widget.state.client.fetchAgentGroupDetail(gid);
        if (mounted && updated != null) setState(() => _activeGroupDetail = updated);
      });
    } catch (e) {
      _toast('Lỗi gửi nhóm: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final topPad = Platform.isMacOS ? 34.0 : 14.0;
    final accent = T3Colors.accent(context);
    final muted = T3Colors.inkMuted(context);

    return Column(
      children: [
        // Studio Hub Header + 6 Segmented Tabs
        Padding(
          padding: EdgeInsets.fromLTRB(20, topPad, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(CupertinoIcons.layers_alt_fill, size: 19, color: accent),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'HQ AI Studio · Kho & Điều phối Hợp nhất',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: T3Colors.ink(context),
                          ),
                        ),
                        Text(
                          _statusMsg ?? 'Một kho dùng chung duy nhất cho HQ Agent, Hermes, DeepSeek Harness & Antigravity IDE',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Làm mới',
                    onPressed: _refreshTab,
                    icon: Icon(CupertinoIcons.refresh, size: 16, color: T3Colors.inkSecondary(context)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _tabChip(StudioHubTab.skills, CupertinoIcons.sparkles, 'Skills'),
                    _tabChip(StudioHubTab.plugins, CupertinoIcons.cube_fill, 'Plugins'),
                    _tabChip(StudioHubTab.repos, CupertinoIcons.cube_box_fill, 'Kho Repo'),
                    _tabChip(StudioHubTab.agents, CupertinoIcons.person_3_fill, 'Agents & Groups'),
                    _tabChip(StudioHubTab.connections, CupertinoIcons.link, 'Kết nối'),
                    _tabChip(StudioHubTab.routines, CupertinoIcons.clock_fill, 'Lịch trình'),
                  ],
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: T3Colors.border(context)),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : switch (_tab) {
                  StudioHubTab.skills => _buildSkillsTab(context),
                  StudioHubTab.plugins => _buildPluginsTab(context),
                  StudioHubTab.repos => _buildReposTab(context),
                  StudioHubTab.agents => _buildAgentsAndGroupsTab(context),
                  StudioHubTab.connections => _buildConnectionsTab(context),
                  StudioHubTab.routines => _buildRoutinesTab(context),
                },
        ),
      ],
    );
  }

  Widget _tabChip(StudioHubTab tab, IconData icon, String label) {
    final selected = _tab == tab;
    final accent = T3Colors.accent(context);
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: () {
          setState(() => _tab = tab);
          unawaited(_refreshTab());
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? T3Colors.activeWash(context) : T3Colors.elevated(context),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected ? accent.withValues(alpha: 0.45) : T3Colors.border(context),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13.5, color: selected ? accent : T3Colors.inkSecondary(context)),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? T3Colors.ink(context) : T3Colors.inkSecondary(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _agentAssignmentRow(String kind, String itemId, List<String> assigned) {
    return Wrap(
      spacing: 5,
      runSpacing: 4,
      children: _coreAgents.map((aid) {
        final on = assigned.contains(aid);
        return InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => unawaited(_toggleAgentBinding(kind: kind, itemId: itemId, current: assigned, agent: aid)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: on ? T3Colors.activeWash(context) : T3Colors.elevated(context),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: on ? T3Colors.accent(context).withValues(alpha: 0.45) : T3Colors.border(context),
                width: 0.75,
              ),
            ),
            child: Text(
              aid.toUpperCase(),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: on ? T3Colors.accent(context) : T3Colors.inkMuted(context),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildSkillsTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Row(
          children: [
            Text('Kho Skills (${_skills.length})', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
            const Spacer(),
            FilledButton.icon(
              onPressed: _openCreateSkillDialog,
              icon: const Icon(CupertinoIcons.plus, size: 14),
              label: const Text('Tạo Skill mới', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final s in _skills)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: T3Colors.border(context), width: 0.75),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${s['name']} (${s['slug']})', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
                      const SizedBox(height: 3),
                      Text(
                        (s['description'] ?? '').toString(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context)),
                      ),
                      const SizedBox(height: 8),
                      _agentAssignmentRow(
                        'skill',
                        s['slug'].toString(),
                        ((s['assigned_agents'] as List?) ?? const []).map((e) => e.toString()).toList(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: () => unawaited(_compileSkill(s['slug'].toString())),
                  icon: const Icon(CupertinoIcons.arrow_right_circle, size: 13.5),
                  label: const Text('Chuyển → Plugin', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPluginsTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Text('Kho Plugins dùng chung (${_plugins.length})', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
        const SizedBox(height: 4),
        Text(
          'HQ Agent nạp hot-reload trực tiếp; Hermes, Harness & Antigravity dùng qua Studio Vault MCP (/v1/mcp/vault).',
          style: TextStyle(fontSize: 12, color: T3Colors.inkMuted(context)),
        ),
        const SizedBox(height: 12),
        if (_plugins.isEmpty)
          Text('Chưa có Plugin nào. Hãy vào tab Skills và bấm "Chuyển → Plugin" để tạo ngay!', style: TextStyle(fontSize: 12.5, color: T3Colors.inkMuted(context))),
        for (final p in _plugins)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: T3Colors.border(context), width: 0.75),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('${p['name']} · v${p['version']}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
                    const SizedBox(width: 8),
                    if (p['has_harness_bundle'] == true)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: T3Colors.activeWash(context), borderRadius: BorderRadius.circular(5)),
                        child: Text('Harness Bundle', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: T3Colors.accent(context))),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text((p['description'] ?? '').toString(), style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context))),
                const SizedBox(height: 8),
                _agentAssignmentRow(
                  'plugin',
                  p['id'].toString(),
                  ((p['assigned_agents'] as List?) ?? const []).map((e) => e.toString()).toList(),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildReposTab(BuildContext context) {
    final cats = ['all', ..._repoCategories];
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Row(
          children: [
            Text('Kho Repo GitHub (${_repos.length})', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
            const Spacer(),
            FilledButton.icon(
              onPressed: _openAddRepoDialog,
              icon: const Icon(CupertinoIcons.plus, size: 14),
              label: const Text('Thêm Repo GitHub', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: cats.map((cat) {
              final sel = _selectedCategory == cat;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(cat == 'all' ? 'Tất cả' : cat, style: const TextStyle(fontSize: 11.5)),
                  selected: sel,
                  onSelected: (_) {
                    setState(() => _selectedCategory = cat);
                    unawaited(_refreshTab());
                  },
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),
        if (_repos.isEmpty)
          Text('Chưa có Repo nào. Bấm "Thêm Repo GitHub" để clone nhẹ, phân loại & gán cho các Agent sử dụng.', style: TextStyle(fontSize: 12.5, color: T3Colors.inkMuted(context))),
        for (final r in _repos)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: T3Colors.border(context), width: 0.75),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('${r['slug']}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: T3Colors.elevated(context), borderRadius: BorderRadius.circular(5)),
                      child: Text('${r['category']}', style: TextStyle(fontSize: 10.5, color: T3Colors.inkSecondary(context))),
                    ),
                    const Spacer(),
                    Text('${r['file_count']} files · ~${r['card_tokens_est']} tok', style: TextStyle(fontSize: 11, color: T3Colors.inkMuted(context))),
                    IconButton(
                      tooltip: 'Xóa repo khỏi kho',
                      icon: Icon(CupertinoIcons.trash, size: 14, color: T3Colors.inkMuted(context)),
                      onPressed: () async {
                        await widget.state.client.deleteVaultRepo(r['slug'].toString());
                        await _refreshTab();
                      },
                    ),
                  ],
                ),
                Text((r['description'] ?? '').toString(), style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context))),
                const SizedBox(height: 8),
                _agentAssignmentRow(
                  'repo',
                  r['slug'].toString(),
                  ((r['assigned_agents'] as List?) ?? const []).map((e) => e.toString()).toList(),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildAgentsAndGroupsTab(BuildContext context) {
    return Row(
      children: [
        // Left: Discovered & Custom Job Agents + Multi-Agent Groups list
        SizedBox(
          width: 360,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Text('Agents (${_agents.length})', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: _openCreateAgentDialog,
                    icon: const Icon(CupertinoIcons.person_add, size: 13),
                    label: const Text('+ Agent', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final a in _agents)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: T3Colors.surface(context),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: T3Colors.border(context), width: 0.75),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${a['name']} (${a['engine']})', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
                            Text(
                              (a['role'] ?? '').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: T3Colors.inkMuted(context)),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          final eng = AgentEngineId.fromWire(a['engine']?.toString());
                          final prof = (a['profile'] ?? '').toString();
                          unawaited(
                            widget.state.startNewSession(
                              engine: eng,
                              hermesProfile: prof.isNotEmpty ? prof : null,
                            ),
                          );
                          widget.onOpenThread();
                        },
                        child: const Text('Chat', style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text('Nhóm Multi-Agent (${_agentGroups.length})', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: _openCreateAgentGroupDialog,
                    icon: const Icon(CupertinoIcons.plus, size: 13),
                    label: const Text('+ Group', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final g in _agentGroups)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final det = await widget.state.client.fetchAgentGroupDetail(g['group_id'].toString());
                    if (mounted) setState(() => _activeGroupDetail = det);
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _activeGroupDetail?['group_id'] == g['group_id']
                          ? T3Colors.activeWash(context)
                          : T3Colors.surface(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: T3Colors.border(context), width: 0.75),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${g['name']}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
                        Text(
                          '${g['mode']} · ${(g['members'] as List?)?.length ?? 0} Agents',
                          style: TextStyle(fontSize: 11, color: T3Colors.inkMuted(context)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        VerticalDivider(width: 1, color: T3Colors.border(context)),
        // Right: Active Multi-Agent Group Chat Canvas
        Expanded(
          child: _activeGroupDetail == null
              ? Center(
                  child: Text(
                    'Chọn một Nhóm Multi-Agent bên trái hoặc bấm "+ Group"\nđể ghép Hermes + Harness + Antigravity IDE + Job Agents cùng làm việc.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: T3Colors.inkMuted(context)),
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${_activeGroupDetail!['name']}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
                                Text(
                                  'Chế độ: ${_activeGroupDetail!['mode']} · Thành viên: ${((_activeGroupDetail!['members'] as List?) ?? const []).map((m) => m['name']).join(', ')}',
                                  style: TextStyle(fontSize: 11.5, color: T3Colors.inkMuted(context)),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Làm mới tin nhắn nhóm',
                            onPressed: _refreshTab,
                            icon: const Icon(CupertinoIcons.refresh, size: 15),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: T3Colors.border(context)),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(14),
                        children: [
                          for (final m in ((_activeGroupDetail!['messages'] as List?) ?? const []))
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: m['sender_role'] == 'user' ? T3Colors.userBubble(context) : T3Colors.surface(context),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: T3Colors.border(context), width: 0.75),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${m['sender_name'] ?? m['sender_role']}${m['engine'] != null && m['engine'].toString().isNotEmpty ? ' · ${m['engine']}' : ''}',
                                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: T3Colors.accent(context)),
                                  ),
                                  const SizedBox(height: 4),
                                  SelectableText(
                                    (m['content'] ?? '').toString(),
                                    style: TextStyle(fontSize: 13, color: T3Colors.ink(context)),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: T3Colors.border(context)),
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _groupMsgCtrl,
                              onSubmitted: (_) => unawaited(_sendGroupMessage()),
                              decoration: InputDecoration(
                                hintText: 'Giao việc cho cả nhóm hoặc gõ @hermes @harness @antigravity…',
                                filled: true,
                                fillColor: T3Colors.elevated(context),
                                isDense: true,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(onPressed: _sendGroupMessage, child: const Text('Gửi Nhóm')),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildConnectionsTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Text('Kết nối hợp nhất (Connections — HQ Agent + Hermes + MCP)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
        const SizedBox(height: 12),
        for (final c in _connections)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: T3Colors.border(context), width: 0.75),
            ),
            child: Row(
              children: [
                Icon(
                  c['enabled'] == true ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                  size: 16,
                  color: c['enabled'] == true ? T3Colors.greenOf(context) : T3Colors.inkMuted(context),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${c['name']}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
                      Text('${c['summary']}', style: TextStyle(fontSize: 11.5, color: T3Colors.inkSecondary(context))),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(color: T3Colors.elevated(context), borderRadius: BorderRadius.circular(6)),
                  child: Text('${c['engine']}'.toUpperCase(), style: TextStyle(fontSize: 10.5, color: T3Colors.inkMuted(context))),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildRoutinesTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Row(
          children: [
            Text('Lịch trình tự động (Routines — Hermes Cron + HQ Scheduler: ${_routines.length})', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
            const Spacer(),
            FilledButton.icon(
              onPressed: _openCreateRoutineDialog,
              icon: const Icon(CupertinoIcons.plus, size: 14),
              label: const Text('Tạo Routine', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_routines.isEmpty)
          Text('Chưa có lịch trình nào.', style: TextStyle(fontSize: 12.5, color: T3Colors.inkMuted(context))),
        for (final r in _routines)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: T3Colors.border(context), width: 0.75),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('${r['name']}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: T3Colors.activeWash(context), borderRadius: BorderRadius.circular(5)),
                            child: Text('${r['source']} · ${r['schedule_display']}', style: TextStyle(fontSize: 10.5, color: T3Colors.accent(context))),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        (r['prompt'] ?? '').toString(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context)),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: r['enabled'] == true,
                  onChanged: (v) async {
                    await widget.state.client.saveStudioRoutine({
                      'id': r['id'],
                      'source': r['source'],
                      'enabled': v,
                    });
                    await _refreshTab();
                  },
                ),
                IconButton(
                  tooltip: 'Xóa Routine',
                  icon: Icon(CupertinoIcons.trash, size: 14, color: T3Colors.inkMuted(context)),
                  onPressed: () async {
                    await widget.state.client.deleteStudioRoutine(
                      r['id'].toString(),
                      source: r['source'].toString(),
                    );
                    await _refreshTab();
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }
}
