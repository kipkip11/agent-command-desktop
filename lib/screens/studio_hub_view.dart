import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/agent_models.dart';
import '../services/agent_state.dart';
import '../widgets/t3_theme.dart';

enum StudioHubTab { skills, plugins, repos, agents, connections, routines }

/// Controls whether [StudioHubView] renders the 3-tab asset vault (`Kho Studio`)
/// or one of the promoted top-level workspaces (`Agent & Group`, `Link`, `Lịch trình`).
enum StudioSectionMode { vault, agents, links, schedules }

/// Unified HQ AI Studio Views:
/// - `StudioSectionMode.vault`: Kho Studio (Skills · Plugins · Kho Repo)
/// - `StudioSectionMode.agents`: Agent & Group (Job Agents & Multi-Agent Council/Pipeline/DAG)
/// - `StudioSectionMode.links`: Link (Unified Connections — HQ Agent, Hermes & MCP)
/// - `StudioSectionMode.schedules`: Lịch trình (Automated Routines — Hermes Cron & HQ Scheduler)
class StudioHubView extends StatefulWidget {
  const StudioHubView({
    super.key,
    required this.state,
    required this.onOpenThread,
    this.mode = StudioSectionMode.vault,
  });

  final AgentState state;
  final VoidCallback onOpenThread;
  final StudioSectionMode mode;

  @override
  State<StudioHubView> createState() => _StudioHubViewState();
}

class _StudioHubViewState extends State<StudioHubView> {
  static const List<String> _coreAgents = ['hq', 'hermes', 'harness', 'antigravity'];

  late StudioHubTab _tab;
  bool _loading = false;
  String? _statusMsg;

  List<Map<String, dynamic>> _skills = const [];
  List<Map<String, dynamic>> _plugins = const [];
  List<Map<String, dynamic>> _repos = const [];
  List<String> _repoCategories = const [];
  String _selectedCategory = 'all';
  String _repoSearchQuery = '';
  Map<String, dynamic>? _autoscanState;
  bool _autoscanBusy = false;
  List<Map<String, dynamic>> _agents = const [];
  List<Map<String, dynamic>> _agentGroups = const [];
  Map<String, dynamic>? _activeGroupDetail;
  List<Map<String, dynamic>> _connections = const [];
  List<Map<String, dynamic>> _routines = const [];

  final TextEditingController _groupMsgCtrl = TextEditingController();
  final TextEditingController _repoSearchCtrl = TextEditingController();

  StudioHubTab _defaultTabForMode(StudioSectionMode mode) {
    return switch (mode) {
      StudioSectionMode.vault => StudioHubTab.skills,
      StudioSectionMode.agents => StudioHubTab.agents,
      StudioSectionMode.links => StudioHubTab.connections,
      StudioSectionMode.schedules => StudioHubTab.routines,
    };
  }

  @override
  void initState() {
    super.initState();
    _tab = _defaultTabForMode(widget.mode);
    unawaited(_refreshTab());
  }

  @override
  void didUpdateWidget(covariant StudioHubView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) {
      _tab = _defaultTabForMode(widget.mode);
      _statusMsg = null;
      unawaited(_refreshTab());
    }
  }

  @override
  void dispose() {
    _groupMsgCtrl.dispose();
    _repoSearchCtrl.dispose();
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
          _autoscanState = await c.fetchRepoAutoscan();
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

  InputDecoration _dialogInputDecoration(
    BuildContext context, {
    required String label,
    String? hint,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: T3Colors.elevated(context),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: T3Colors.border(context), width: 0.8),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: T3Colors.border(context), width: 0.8),
      ),
    );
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
          width: 480,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: _dialogInputDecoration(ctx, label: 'Tên Skill (slug)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  decoration: _dialogInputDecoration(ctx, label: 'Mô tả ngắn'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: bodyCtrl,
                  maxLines: 6,
                  decoration: _dialogInputDecoration(
                    ctx,
                    label: 'Nội dung hướng dẫn (Markdown)',
                  ),
                ),
              ],
            ),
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
            width: 480,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: urlCtrl,
                    decoration: _dialogInputDecoration(
                      ctx,
                      label: 'URL Repo GitHub',
                      hint: 'https://github.com/owner/repo',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: category.isEmpty ? null : category,
                    decoration: _dialogInputDecoration(
                      ctx,
                      label: 'Phân loại tính năng (để trống = tự nhận diện)',
                    ),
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
                  const SizedBox(height: 14),
                  const Text(
                    'Áp dụng cho Agent:',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _coreAgents
                        .map(
                          (a) => FilterChip(
                            label: Text(a.toUpperCase(), style: const TextStyle(fontSize: 11.5)),
                            selected: selectedAgents.contains(a),
                            onSelected: (v) =>
                                setD(() => v ? selectedAgents.add(a) : selectedAgents.remove(a)),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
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
            width: 480,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: _dialogInputDecoration(
                      ctx,
                      label: 'Tên Agent (VD: Backend Reviewer, SEO Writer)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: engine,
                    decoration: _dialogInputDecoration(ctx, label: 'Động cơ nền (Engine)'),
                    items: const [
                      DropdownMenuItem(
                        value: 'hermes',
                        child: Text('Hermes Agent (tạo profile thật trên máy)'),
                      ),
                      DropdownMenuItem(
                        value: 'hq',
                        child: Text('HQ Agent (Rust native siêu nhanh)'),
                      ),
                      DropdownMenuItem(value: 'harness', child: Text('DeepSeek Harness')),
                      DropdownMenuItem(value: 'antigravity', child: Text('Antigravity IDE')),
                    ],
                    onChanged: (v) => setD(() => engine = v ?? 'hermes'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: roleCtrl,
                    decoration: _dialogInputDecoration(ctx, label: 'Vai trò ngắn'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: promptCtrl,
                    maxLines: 4,
                    decoration: _dialogInputDecoration(ctx, label: 'System Prompt / SOUL.md'),
                  ),
                ],
              ),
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
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: _dialogInputDecoration(ctx, label: 'Tên Nhóm Agent'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: mode,
                    decoration: _dialogInputDecoration(ctx, label: 'Chế độ điều phối'),
                    items: const [
                      DropdownMenuItem(
                        value: 'parallel_council',
                        child: Text('Hội đồng song song (Tất cả cùng phân tích)'),
                      ),
                      DropdownMenuItem(
                        value: 'sequential_pipeline',
                        child: Text('Dây chuyền tuần tự (A → B → C)'),
                      ),
                      DropdownMenuItem(
                        value: 'lead_dag',
                        child: Text('Lead DAG (Tự chia việc & tổng hợp)'),
                      ),
                      DropdownMenuItem(
                        value: 'mention_manual',
                        child: Text('Gọi theo @mention thủ công'),
                      ),
                    ],
                    onChanged: (v) => setD(() => mode = v ?? 'parallel_council'),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Chọn thành viên trong Nhóm:',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _agents.map((a) {
                      final aid = a['agent_id'].toString();
                      return FilterChip(
                        label: Text(
                          '${a['name']} (${a['engine']})',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        selected: selected.contains(aid),
                        onSelected: (v) =>
                            setD(() => v ? selected.add(aid) : selected.remove(aid)),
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
            width: 480,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: _dialogInputDecoration(ctx, label: 'Tên Lịch trình'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: source,
                    decoration: _dialogInputDecoration(ctx, label: 'Agent thực thi'),
                    items: const [
                      DropdownMenuItem(value: 'hq', child: Text('HQ Agent (Scheduler)')),
                      DropdownMenuItem(value: 'hermes', child: Text('Hermes Agent (Cron)')),
                    ],
                    onChanged: (v) => setD(() => source = v ?? 'hq'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: cronCtrlText,
                    onChanged: (v) => cronCtrlText = v,
                    decoration: _dialogInputDecoration(
                      ctx,
                      label: source == 'hermes'
                          ? 'Biểu thức Cron (VD: 0 8 * * *)'
                          : 'Chu kỳ lặp (giây, VD: 3600)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: promptCtrl,
                    maxLines: 4,
                    decoration: _dialogInputDecoration(
                      ctx,
                      label: 'Prompt công việc cần tự động chạy',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tạo Lịch trình')),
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
          if (source == 'hermes')
            'cron_expr': cronCtrlText.trim()
          else
            'interval_secs': int.tryParse(cronCtrlText.trim()) ?? 3600,
        });
        _toast('Đã tạo Lịch trình "${nameCtrl.text.trim()}"!');
        await _refreshTab();
      } catch (e) {
        _toast('Lỗi tạo Lịch trình: $e');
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

  (IconData, String, String) _headerMeta() {
    return switch (widget.mode) {
      StudioSectionMode.vault => (
          CupertinoIcons.layers_alt_fill,
          'Kho Studio · Skills, Plugins & Kho Repo',
          'Kho tài nguyên dùng chung đồng bộ cho HQ Agent, Hermes, DeepSeek Harness & Antigravity IDE',
        ),
      StudioSectionMode.agents => (
          CupertinoIcons.person_2_square_stack_fill,
          'Agent & Group · Điều phối Đa Agent',
          'Tạo Job Agent theo chuyên môn và ghép Nhóm Multi-Agent cùng phân tích, lập trình, phản biện',
        ),
      StudioSectionMode.links => (
          CupertinoIcons.link_circle_fill,
          'Link · Kết nối Hợp nhất',
          'Quản lý tập trung toàn bộ kênh kết nối của HQ Agent, Hermes Agent và máy chủ MCP',
        ),
      StudioSectionMode.schedules => (
          CupertinoIcons.clock_fill,
          'Lịch trình · Tự động hóa (Routines)',
          'Quản lý các tác vụ định kỳ chạy tự động trên Hermes Cron và HQ Scheduler',
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final topPad = Platform.isMacOS ? 38.0 : 16.0;
    final accent = T3Colors.accent(context);
    final muted = T3Colors.inkMuted(context);
    final (headerIcon, headerTitle, headerSubtitle) = _headerMeta();

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(22, topPad, 20, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(headerIcon, size: 20, color: accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headerTitle,
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                            color: T3Colors.ink(context),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _statusMsg ?? headerSubtitle,
                          softWrap: true,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.38,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Làm mới',
                    onPressed: _refreshTab,
                    icon: Icon(
                      CupertinoIcons.refresh,
                      size: 16,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ],
              ),
              if (widget.mode == StudioSectionMode.vault) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _tabChip(StudioHubTab.skills, CupertinoIcons.sparkles, 'Skills'),
                    _tabChip(StudioHubTab.plugins, CupertinoIcons.cube_fill, 'Plugins'),
                    _tabChip(StudioHubTab.repos, CupertinoIcons.cube_box_fill, 'Kho Repo'),
                  ],
                ),
              ],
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
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        setState(() => _tab = tab);
        unawaited(_refreshTab());
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? T3Colors.activeWash(context) : T3Colors.elevated(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? accent.withValues(alpha: 0.48) : T3Colors.border(context),
            width: 0.85,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: selected ? accent : T3Colors.inkSecondary(context)),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                height: 1.25,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? T3Colors.ink(context) : T3Colors.inkSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _agentAssignmentRow(String kind, String itemId, List<String> assigned) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: _coreAgents.map((aid) {
        final on = assigned.contains(aid);
        return InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: () => unawaited(
            _toggleAgentBinding(kind: kind, itemId: itemId, current: assigned, agent: aid),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
            decoration: BoxDecoration(
              color: on ? T3Colors.activeWash(context) : T3Colors.elevated(context),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: on
                    ? T3Colors.accent(context).withValues(alpha: 0.48)
                    : T3Colors.border(context),
                width: 0.8,
              ),
            ),
            child: Text(
              aid.toUpperCase(),
              style: TextStyle(
                fontSize: 11,
                height: 1.2,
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
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 96),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              'Kho Skills (${_skills.length})',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: T3Colors.ink(context),
              ),
            ),
            FilledButton.icon(
              onPressed: _openCreateSkillDialog,
              icon: const Icon(CupertinoIcons.plus, size: 14),
              label: const Text('Tạo Skill mới', style: TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final s in _skills)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T3Colors.border(context), width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${s['name']}',
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.3,
                              fontWeight: FontWeight.w700,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: T3Colors.elevated(context),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${s['slug']}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontFamily: T3Colors.monoFontFamily,
                                fontFamilyFallback: T3Colors.monoFontFallback,
                                color: T3Colors.inkSecondary(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () => unawaited(_compileSkill(s['slug'].toString())),
                      icon: const Icon(CupertinoIcons.arrow_right_circle, size: 14),
                      label: const Text('Chuyển → Plugin', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                if ((s['description'] ?? '').toString().trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SelectableText(
                    (s['description'] ?? '').toString().trim(),
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.44,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _agentAssignmentRow(
                  'skill',
                  s['slug'].toString(),
                  ((s['assigned_agents'] as List?) ?? const []).map((e) => e.toString()).toList(),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPluginsTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 96),
      children: [
        Text(
          'Kho Plugins dùng chung (${_plugins.length})',
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: T3Colors.ink(context),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'HQ Agent nạp hot-reload trực tiếp; Hermes, Harness & Antigravity dùng qua Studio Vault MCP (/v1/mcp/vault).',
          softWrap: true,
          style: TextStyle(fontSize: 12.5, height: 1.4, color: T3Colors.inkMuted(context)),
        ),
        const SizedBox(height: 14),
        if (_plugins.isEmpty)
          Text(
            'Chưa có Plugin nào. Hãy vào tab Skills và bấm "Chuyển → Plugin" để tạo ngay!',
            style: TextStyle(fontSize: 13, height: 1.4, color: T3Colors.inkMuted(context)),
          ),
        for (final p in _plugins)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T3Colors.border(context), width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${p['name']} · v${p['version']}',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: T3Colors.ink(context),
                      ),
                    ),
                    if (p['has_harness_bundle'] == true)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: T3Colors.activeWash(context),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Harness Bundle',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: T3Colors.accent(context),
                          ),
                        ),
                      ),
                  ],
                ),
                if ((p['description'] ?? '').toString().trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  SelectableText(
                    (p['description'] ?? '').toString().trim(),
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.44,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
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

  Future<void> _toggleAutoscanEnabled(bool enabled) async {
    try {
      final res = await widget.state.client.saveRepoAutoscan({'enabled': enabled});
      if (mounted) {
        setState(() => _autoscanState = res);
      }
      _toast(
        enabled
            ? 'Đã BẬT quét & tự nạp GitHub Repo định kỳ!'
            : 'Đã TẮT quét GitHub Repo tự động.',
      );
    } catch (e) {
      _toast('Lỗi lưu cấu hình Auto-Scan: $e');
    }
  }

  Future<void> _runAutoscanNow() async {
    if (_autoscanBusy) return;
    setState(() => _autoscanBusy = true);
    _toast('Đang quét GitHub & tự động lọc/nạp Repo đạt chuẩn…');
    try {
      final cats = _selectedCategory == 'all' ? null : <String>[_selectedCategory];
      final res = await widget.state.client.runRepoAutoscan(categories: cats);
      await _refreshTab();
      _toast((res['message'] ?? 'Đã hoàn tất quét Repo tự động.').toString());
    } catch (e) {
      _toast('Lỗi quét Repo tự động: $e');
    } finally {
      if (mounted) setState(() => _autoscanBusy = false);
    }
  }

  Future<void> _openAutoscanConfigDialog() async {
    final cfg = (_autoscanState?['config'] as Map?)?.cast<String, dynamic>() ?? const {};
    bool enabled = cfg['enabled'] == true;
    int intervalHours = (cfg['interval_hours'] as num?)?.toInt() ?? 24;
    final starsCtrl = TextEditingController(text: '${(cfg['min_stars'] as num?)?.toInt() ?? 1000}');
    final sizeCtrl = TextEditingController(text: '${(cfg['max_size_mb'] as num?)?.toInt() ?? 45}');
    final perRunCtrl = TextEditingController(text: '${(cfg['max_new_per_scan'] as num?)?.toInt() ?? 3}');
    final maxTotalCtrl = TextEditingController(text: '${(cfg['max_total_repos'] as num?)?.toInt() ?? 60}');
    final allCats = _repoCategories.isNotEmpty
        ? _repoCategories
        : const [
            'ui-design',
            'mobile-flutter',
            'ai-agents',
            'scraping-data',
            'backend-api',
            'security-qa',
            'devops-infra',
            'tools-cli',
          ];
    final selectedCats = Set<String>.from(
      ((cfg['categories'] as List?) ?? allCats).map((e) => e.toString()),
    );
    final selectedAgents = Set<String>.from(
      ((cfg['assigned_agents'] as List?) ?? _coreAgents).map((e) => e.toString()),
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: T3Colors.surface(ctx),
          title: const Text('Cấu hình Quét Repo Tự Động (Auto-Scan)'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Bật tự động quét định kỳ', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                    subtitle: const Text(
                      'Tự động săn repo GitHub đạt chuẩn, kiểm tra bảo mật, clone nhẹ & lập chỉ mục FTS5.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: enabled,
                    onChanged: (v) => setD(() => enabled = v),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: [6, 12, 24, 72].contains(intervalHours) ? intervalHours : 24,
                    decoration: _dialogInputDecoration(ctx, label: 'Chu kỳ tự động quét'),
                    items: const [
                      DropdownMenuItem(value: 6, child: Text('Mỗi 6 giờ')),
                      DropdownMenuItem(value: 12, child: Text('Mỗi 12 giờ')),
                      DropdownMenuItem(value: 24, child: Text('Mỗi 24 giờ (Khuyến nghị)')),
                      DropdownMenuItem(value: 72, child: Text('Mỗi 3 ngày (72 giờ)')),
                    ],
                    onChanged: (v) => setD(() => intervalHours = v ?? 24),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: starsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: _dialogInputDecoration(ctx, label: 'Số sao tối thiểu (⭐)'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: sizeCtrl,
                          keyboardType: TextInputType.number,
                          decoration: _dialogInputDecoration(ctx, label: 'Giới hạn MB/repo'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: perRunCtrl,
                          keyboardType: TextInputType.number,
                          decoration: _dialogInputDecoration(ctx, label: 'Repo mới tối đa / đợt'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: maxTotalCtrl,
                          keyboardType: TextInputType.number,
                          decoration: _dialogInputDecoration(ctx, label: 'Trần tổng toàn Kho'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text('Danh mục quét:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: allCats
                        .map(
                          (cat) => FilterChip(
                            label: Text(cat, style: const TextStyle(fontSize: 11.5)),
                            selected: selectedCats.contains(cat),
                            onSelected: (v) => setD(() => v ? selectedCats.add(cat) : selectedCats.remove(cat)),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  const Text('Tự gán cho Agent:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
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
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lưu cấu hình')),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        final res = await widget.state.client.saveRepoAutoscan({
          'enabled': enabled,
          'interval_hours': intervalHours,
          'min_stars': int.tryParse(starsCtrl.text.trim()) ?? 1000,
          'max_size_mb': int.tryParse(sizeCtrl.text.trim()) ?? 45,
          'max_new_per_scan': int.tryParse(perRunCtrl.text.trim()) ?? 3,
          'max_total_repos': int.tryParse(maxTotalCtrl.text.trim()) ?? 60,
          'categories': selectedCats.toList(),
          'assigned_agents': selectedAgents.toList(),
        });
        if (mounted) setState(() => _autoscanState = res);
        _toast('Đã lưu cấu hình Quét Repo Tự Động!');
      } catch (e) {
        _toast('Lỗi lưu cấu hình: $e');
      }
    }
    starsCtrl.dispose();
    sizeCtrl.dispose();
    perRunCtrl.dispose();
    maxTotalCtrl.dispose();
  }

  Future<void> _openDiscoverReposDialog() async {
    final queryCtrl = TextEditingController();
    List<Map<String, dynamic>> candidates = const [];
    bool searching = true;
    String? errMsg;
    final addingUrls = <String>{};
    final addedUrls = <String>{};

    Future<void> runSearch(StateSetter setD) async {
      setD(() {
        searching = true;
        errMsg = null;
      });
      try {
        final cats = _selectedCategory == 'all' ? null : <String>[_selectedCategory];
        final list = await widget.state.client.discoverVaultRepos(
          categories: cats,
          query: queryCtrl.text.trim(),
          limit: 20,
        );
        setD(() {
          candidates = list;
          searching = false;
        });
      } catch (e) {
        setD(() {
          errMsg = '$e';
          searching = false;
        });
      }
    }

    bool triggeredInitial = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          if (!triggeredInitial) {
            triggeredInitial = true;
            unawaited(runSearch(setD));
          }
          return AlertDialog(
            backgroundColor: T3Colors.surface(ctx),
            title: const Text('Quét & Gợi ý Repo GitHub chất lượng'),
            content: SizedBox(
              width: 620,
              height: 460,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: queryCtrl,
                          onSubmitted: (_) => unawaited(runSearch(setD)),
                          decoration: _dialogInputDecoration(
                            ctx,
                            label: 'Từ khóa tùy chọn (để trống = quét theo danh mục đang chọn)',
                            hint: 'VD: flutter ui, design system, mcp server, rust cli…',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: searching ? null : () => unawaited(runSearch(setD)),
                        icon: const Icon(CupertinoIcons.search, size: 14),
                        label: const Text('Quét', style: TextStyle(fontSize: 12.5)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (searching)
                    const Expanded(
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(strokeWidth: 2.2),
                            SizedBox(height: 10),
                            Text('Đang quét GitHub & lọc theo tiêu chuẩn sao + dung lượng nhẹ…', style: TextStyle(fontSize: 12.5)),
                          ],
                        ),
                      ),
                    )
                  else if (errMsg != null)
                    Expanded(
                      child: Center(
                        child: Text('Lỗi quét GitHub: $errMsg', style: TextStyle(color: T3Colors.redOf(ctx), fontSize: 12.5)),
                      ),
                    )
                  else if (candidates.isEmpty)
                    const Expanded(
                      child: Center(
                        child: Text(
                          'Không còn repo mới nào phù hợp (hoặc tất cả đã nằm trong Kho Repo). Hãy thử từ khóa khác.',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.separated(
                        itemCount: candidates.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final c = candidates[idx];
                          final url = (c['url'] ?? '').toString();
                          final isAdding = addingUrls.contains(url);
                          final isAdded = addedUrls.contains(url);
                          return Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: T3Colors.elevated(ctx),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: T3Colors.border(ctx), width: 0.75),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            '${c['full_name']}',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: T3Colors.ink(ctx),
                                            ),
                                          ),
                                          Text(
                                            '⭐ ${c['stars']} · ${c['size_mb']} MB · ${c['category']}',
                                            style: TextStyle(fontSize: 11, color: T3Colors.inkMuted(ctx)),
                                          ),
                                        ],
                                      ),
                                      if ((c['description'] ?? '').toString().isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          '${c['description']}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 11.5, color: T3Colors.inkSecondary(ctx)),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (isAdded)
                                  Chip(
                                    label: const Text('Đã nạp', style: TextStyle(fontSize: 11)),
                                    backgroundColor: T3Colors.greenOf(ctx).withValues(alpha: 0.16),
                                  )
                                else
                                  FilledButton.tonalIcon(
                                    onPressed: isAdding
                                        ? null
                                        : () async {
                                            setD(() => addingUrls.add(url));
                                            try {
                                              await widget.state.client.addVaultRepo(
                                                url: url,
                                                category: (c['category'] ?? '').toString(),
                                                assignedAgents: _coreAgents,
                                              );
                                              setD(() {
                                                addingUrls.remove(url);
                                                addedUrls.add(url);
                                              });
                                              unawaited(_refreshTab());
                                            } catch (e) {
                                              setD(() => addingUrls.remove(url));
                                              _toast('Lỗi nạp ${c['full_name']}: $e');
                                            }
                                          },
                                    icon: isAdding
                                        ? const SizedBox(
                                            width: 12,
                                            height: 12,
                                            child: CircularProgressIndicator(strokeWidth: 1.8),
                                          )
                                        : const Icon(CupertinoIcons.cloud_download, size: 14),
                                    label: Text(isAdding ? 'Đang nạp' : 'Nạp', style: const TextStyle(fontSize: 11.5)),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng')),
            ],
          );
        },
      ),
    );
    queryCtrl.dispose();
  }

  Widget _buildReposTab(BuildContext context) {
    final cats = ['all', ..._repoCategories];
    final accent = T3Colors.accent(context);
    final cfg = (_autoscanState?['config'] as Map?)?.cast<String, dynamic>() ?? const {};
    final autoscanEnabled = cfg['enabled'] == true;
    final intervalHours = (cfg['interval_hours'] as num?)?.toInt() ?? 24;
    final maxTotal = (cfg['max_total_repos'] as num?)?.toInt() ?? 60;
    final minStars = (cfg['min_stars'] as num?)?.toInt() ?? 1000;
    final maxMb = (cfg['max_size_mb'] as num?)?.toInt() ?? 45;
    final lastSummary = (cfg['last_summary'] ?? '').toString().trim();

    final q = _repoSearchQuery.trim().toLowerCase();
    final filteredRepos = q.isEmpty
        ? _repos
        : _repos.where((r) {
            final hay = '${r['slug']} ${r['category']} ${r['description']} ${r['url']}'.toLowerCase();
            return hay.contains(q);
          }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 96),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              'Kho Repo GitHub (${filteredRepos.length}/${_repos.length})',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: T3Colors.ink(context),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _openDiscoverReposDialog,
                  icon: const Icon(CupertinoIcons.sparkles, size: 14),
                  label: const Text('Quét gợi ý', style: TextStyle(fontSize: 12.5)),
                ),
                OutlinedButton.icon(
                  onPressed: _autoscanBusy ? null : _runAutoscanNow,
                  icon: _autoscanBusy
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 1.8),
                        )
                      : const Icon(CupertinoIcons.arrow_2_circlepath, size: 14),
                  label: Text(
                    _autoscanBusy ? 'Đang quét…' : 'Quét & Tự nạp ngay',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _openAddRepoDialog,
                  icon: const Icon(CupertinoIcons.plus, size: 14),
                  label: const Text('Thêm Repo GitHub', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Auto-Scan Control Banner
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: T3Colors.surface(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: autoscanEnabled ? accent.withValues(alpha: 0.4) : T3Colors.border(context),
              width: 0.9,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    CupertinoIcons.antenna_radiowaves_left_right,
                    size: 16,
                    color: autoscanEnabled ? accent : T3Colors.inkMuted(context),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      autoscanEnabled
                          ? 'Quét Repo tự động: ĐANG BẬT (mỗi ${intervalHours}h · ≥$minStars⭐ · ≤${maxMb}MB · trần $maxTotal repo)'
                          : 'Quét Repo tự động: ĐANG TẮT (bật để hệ thống tự săn & kiểm duyệt repo mới định kỳ)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: T3Colors.ink(context),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _openAutoscanConfigDialog,
                    icon: const Icon(CupertinoIcons.slider_horizontal_3, size: 14),
                    label: const Text('Cấu hình', style: TextStyle(fontSize: 12)),
                  ),
                  Switch.adaptive(
                    value: autoscanEnabled,
                    onChanged: (v) => unawaited(_toggleAutoscanEnabled(v)),
                  ),
                ],
              ),
              if (lastSummary.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'Lần quét gần nhất: $lastSummary',
                  style: TextStyle(fontSize: 11.5, color: T3Colors.inkSecondary(context)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Fast search bar inside Repo Vault
        TextField(
          controller: _repoSearchCtrl,
          onChanged: (v) => setState(() => _repoSearchQuery = v),
          decoration: _dialogInputDecoration(
            context,
            label: 'Tìm nhanh trong Kho Repo',
            hint: 'Nhập tên repo, danh mục hoặc từ khóa…',
          ).copyWith(
            prefixIcon: Icon(CupertinoIcons.search, size: 15, color: T3Colors.inkMuted(context)),
            suffixIcon: _repoSearchQuery.isNotEmpty
                ? IconButton(
                    icon: const Icon(CupertinoIcons.xmark_circle_fill, size: 15),
                    onPressed: () {
                      _repoSearchCtrl.clear();
                      setState(() => _repoSearchQuery = '');
                    },
                  )
                : null,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: cats.map((cat) {
            final sel = _selectedCategory == cat;
            return InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                setState(() => _selectedCategory = cat);
                unawaited(_refreshTab());
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: sel ? T3Colors.activeWash(context) : T3Colors.elevated(context),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: sel ? accent.withValues(alpha: 0.45) : T3Colors.border(context),
                    width: 0.8,
                  ),
                ),
                child: Text(
                  cat == 'all' ? 'Tất cả' : cat,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.25,
                    fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                    color: sel ? T3Colors.ink(context) : T3Colors.inkSecondary(context),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        if (filteredRepos.isEmpty)
          Text(
            _repos.isEmpty
                ? 'Chưa có Repo nào. Bấm "Quét & Tự nạp ngay" hoặc "Thêm Repo GitHub" để xây dựng Kho Repo.'
                : 'Không có Repo nào khớp từ khóa "$_repoSearchQuery".',
            style: TextStyle(fontSize: 13, height: 1.4, color: T3Colors.inkMuted(context)),
          ),
        for (final r in filteredRepos)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T3Colors.border(context), width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${r['slug']}',
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.3,
                              fontWeight: FontWeight.w700,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: T3Colors.elevated(context),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${r['category']}',
                              style: TextStyle(
                                fontSize: 11,
                                color: T3Colors.inkSecondary(context),
                              ),
                            ),
                          ),
                          Text(
                            '${r['file_count']} files · ~${r['card_tokens_est']} tok',
                            style: TextStyle(fontSize: 11.5, color: T3Colors.inkMuted(context)),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Xóa repo khỏi kho',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(CupertinoIcons.trash, size: 15, color: T3Colors.inkMuted(context)),
                      onPressed: () async {
                        await widget.state.client.deleteVaultRepo(r['slug'].toString());
                        await _refreshTab();
                      },
                    ),
                  ],
                ),
                if ((r['description'] ?? '').toString().trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  SelectableText(
                    (r['description'] ?? '').toString().trim(),
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.44,
                      color: T3Colors.inkSecondary(context),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final leftWidth = constraints.maxWidth < 880 ? 296.0 : 364.0;
        return Row(
          children: [
            // Left: Discovered & Custom Job Agents + Multi-Agent Groups list
            SizedBox(
              width: leftWidth,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Job Agents (${_agents.length})',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: T3Colors.ink(context),
                          ),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _openCreateAgentDialog,
                        icon: const Icon(CupertinoIcons.person_add, size: 13.5),
                        label: const Text('+ Agent', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (final a in _agents)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: T3Colors.surface(context),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: T3Colors.border(context), width: 0.8),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${a['name']} (${a['engine']})',
                                  softWrap: true,
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.32,
                                    fontWeight: FontWeight.w700,
                                    color: T3Colors.ink(context),
                                  ),
                                ),
                                if ((a['role'] ?? '').toString().trim().isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    (a['role'] ?? '').toString().trim(),
                                    softWrap: true,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.38,
                                      color: T3Colors.inkSecondary(context),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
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
                            child: const Text('Chat', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Nhóm Multi-Agent (${_agentGroups.length})',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: T3Colors.ink(context),
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: _openCreateAgentGroupDialog,
                        icon: const Icon(CupertinoIcons.plus, size: 13.5),
                        label: const Text('+ Group', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (final g in _agentGroups)
                    InkWell(
                      borderRadius: BorderRadius.circular(11),
                      onTap: () async {
                        final det = await widget.state.client
                            .fetchAgentGroupDetail(g['group_id'].toString());
                        if (mounted) setState(() => _activeGroupDetail = det);
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: _activeGroupDetail?['group_id'] == g['group_id']
                              ? T3Colors.activeWash(context)
                              : T3Colors.surface(context),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: T3Colors.border(context), width: 0.8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${g['name']}',
                              softWrap: true,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.32,
                                fontWeight: FontWeight.w700,
                                color: T3Colors.ink(context),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${g['mode']} · ${(g['members'] as List?)?.length ?? 0} Agents',
                              softWrap: true,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.32,
                                color: T3Colors.inkMuted(context),
                              ),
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
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Chọn một Nhóm Multi-Agent bên trái hoặc bấm "+ Group"\nđể ghép Hermes + Harness + Antigravity IDE + Job Agents cùng làm việc.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            color: T3Colors.inkMuted(context),
                          ),
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${_activeGroupDetail!['name']}',
                                      softWrap: true,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        height: 1.3,
                                        fontWeight: FontWeight.w700,
                                        color: T3Colors.ink(context),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Chế độ: ${_activeGroupDetail!['mode']} · Thành viên: ${((_activeGroupDetail!['members'] as List?) ?? const []).map((m) => m['name']).join(', ')}',
                                      softWrap: true,
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.38,
                                        color: T3Colors.inkMuted(context),
                                      ),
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
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                            children: [
                              for (final m
                                  in ((_activeGroupDetail!['messages'] as List?) ?? const []))
                                Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: m['sender_role'] == 'user'
                                        ? T3Colors.userBubble(context)
                                        : T3Colors.surface(context),
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(
                                      color: T3Colors.border(context),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${m['sender_name'] ?? m['sender_role']}${m['engine'] != null && m['engine'].toString().isNotEmpty ? ' · ${m['engine']}' : ''}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: T3Colors.accent(context),
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      SelectableText(
                                        (m['content'] ?? '').toString(),
                                        style: TextStyle(
                                          fontSize: 13,
                                          height: 1.44,
                                          color: T3Colors.ink(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: T3Colors.border(context)),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _groupMsgCtrl,
                                  onSubmitted: (_) => unawaited(_sendGroupMessage()),
                                  decoration: InputDecoration(
                                    hintText:
                                        'Giao việc cho cả nhóm hoặc gõ @hermes @harness @antigravity…',
                                    filled: true,
                                    fillColor: T3Colors.elevated(context),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 13,
                                      vertical: 11,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: _sendGroupMessage,
                                child: const Text('Gửi Nhóm'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildConnectionsTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 96),
      children: [
        Text(
          'Danh sách Kết nối (${_connections.length}) — HQ Agent · Hermes · MCP',
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: T3Colors.ink(context),
          ),
        ),
        const SizedBox(height: 14),
        if (_connections.isEmpty)
          Text(
            'Chưa có kết nối nào được cấu hình.',
            style: TextStyle(fontSize: 13, height: 1.4, color: T3Colors.inkMuted(context)),
          ),
        for (final c in _connections)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T3Colors.border(context), width: 0.8),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    c['enabled'] == true
                        ? CupertinoIcons.checkmark_circle_fill
                        : CupertinoIcons.circle,
                    size: 17,
                    color: c['enabled'] == true
                        ? T3Colors.greenOf(context)
                        : T3Colors.inkMuted(context),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${c['name']}',
                        softWrap: true,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.32,
                          fontWeight: FontWeight.w700,
                          color: T3Colors.ink(context),
                        ),
                      ),
                      const SizedBox(height: 3),
                      SelectableText(
                        '${c['summary']}',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.42,
                          color: T3Colors.inkSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: T3Colors.elevated(context),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${c['engine']}'.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: T3Colors.inkMuted(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildRoutinesTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 96),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              'Lịch trình tự động (${_routines.length}) · Hermes Cron & HQ Scheduler',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: T3Colors.ink(context),
              ),
            ),
            FilledButton.icon(
              onPressed: _openCreateRoutineDialog,
              icon: const Icon(CupertinoIcons.plus, size: 14),
              label: const Text('Tạo Lịch trình', style: TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_routines.isEmpty)
          Text(
            'Chưa có lịch trình nào. Bấm "Tạo Lịch trình" để lên lịch tác vụ tự động.',
            style: TextStyle(fontSize: 13, height: 1.4, color: T3Colors.inkMuted(context)),
          ),
        for (final r in _routines)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T3Colors.border(context), width: 0.8),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${r['name']}',
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.32,
                              fontWeight: FontWeight.w700,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: T3Colors.activeWash(context),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${r['source']} · ${r['schedule_display']}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: T3Colors.accent(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        (r['prompt'] ?? '').toString(),
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.44,
                          color: T3Colors.inkSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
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
                  tooltip: 'Xóa Lịch trình',
                  icon: Icon(CupertinoIcons.trash, size: 15, color: T3Colors.inkMuted(context)),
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
