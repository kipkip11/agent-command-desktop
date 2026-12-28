import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/agent_state.dart';
import '../widgets/t3_theme.dart';

enum _AiosTab { policy, tasks, usage, errors, proposals }

/// HQ AI Studio — Unified AI-OS PRO Control Center.
/// Connects directly to SSOT `hq-agent --aios rpc` through `/v1/aios/*`:
/// Upgradeable Policy Engine (Presets + Draft/Activate/Rollback + Export/Import),
/// Task State Machine & QC Gate, Token Usage/Budget, Errors/DLQ, and Skill Proposals.
class StudioAiosView extends StatefulWidget {
  const StudioAiosView({super.key, required this.state});

  final AgentState state;

  @override
  State<StudioAiosView> createState() => _StudioAiosViewState();
}

class _StudioAiosViewState extends State<StudioAiosView> {
  _AiosTab _tab = _AiosTab.policy;
  bool _loading = false;
  String? _statusMsg;
  bool _statusIsError = false;

  Map<String, dynamic> _health = const {};
  Map<String, dynamic> _presets = const {};
  Map<String, dynamic> _effectivePolicy = const {};
  Map<String, dynamic> _draftConfig = const {};
  String _draftPreset = 'standard';
  String _policyScope = 'global';
  final TextEditingController _scopeIdCtrl = TextEditingController();
  final TextEditingController _policyNameCtrl = TextEditingController();
  final TextEditingController _policyReasonCtrl = TextEditingController();

  List<Map<String, dynamic>> _policies = const [];
  List<Map<String, dynamic>> _tasks = const [];
  Map<String, dynamic> _usage = const {};
  List<Map<String, dynamic>> _errors = const [];
  List<Map<String, dynamic>> _dlq = const [];
  List<Map<String, dynamic>> _proposals = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_refreshAll());
  }

  @override
  void dispose() {
    _scopeIdCtrl.dispose();
    _policyNameCtrl.dispose();
    _policyReasonCtrl.dispose();
    super.dispose();
  }

  void _setStatus(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMsg = msg;
      _statusIsError = isError;
    });
  }

  Map<String, dynamic> _deepCopyMap(Map<dynamic, dynamic> src) {
    return jsonDecode(jsonEncode(src)) as Map<String, dynamic>;
  }

  Future<void> _refreshAll() async {
    if (_loading) return;
    setState(() => _loading = true);
    final c = widget.state.client;
    try {
      final scopeId = _scopeIdCtrl.text.trim();
      final results = await Future.wait([
        c.fetchAiosHealth(),
        c.fetchAiosPolicyPresets(),
        c.fetchAiosEffectivePolicy(
          projectId: _policyScope == 'project' ? scopeId : '',
          groupId: _policyScope == 'group' ? scopeId : '',
        ),
        c.fetchAiosPolicies(),
        c.fetchAiosTasks(),
        c.fetchAiosUsage(days: 7),
        c.fetchAiosErrors(),
        c.fetchAiosDlq(),
        c.fetchAiosProposals(),
      ]);
      if (!mounted) return;
      final eff = results[2];
      final cfg = eff['config'] is Map ? _deepCopyMap(eff['config'] as Map) : <String, dynamic>{};
      setState(() {
        _health = results[0];
        _presets = (results[1]['presets'] as Map?)?.cast<String, dynamic>() ?? const {};
        _effectivePolicy = eff;
        _draftConfig = cfg;
        _draftPreset = (eff['preset'] ?? 'standard').toString();
        _policies = ((results[3]['policies'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _tasks = ((results[4]['tasks'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _usage = results[5];
        _errors = ((results[6]['errors'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _dlq = ((results[7]['dlq'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _proposals = ((results[8]['proposals'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      });
    } catch (e) {
      _setStatus('Lỗi tải dữ liệu AI-OS PRO: $e', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _syncMcpAll() async {
    try {
      final res = await widget.state.client.syncAiosMcpAll();
      final ok = res['ok'] == true;
      _setStatus(
        ok
            ? 'Đã đồng bộ MCP AI-OS PRO (/v1/mcp/aios) cho cả 4 Engine!'
            : 'Đồng bộ MCP gặp lỗi: ${res['error'] ?? ''}',
        isError: !ok,
      );
    } catch (e) {
      _setStatus('Lỗi đồng bộ MCP: $e', isError: true);
    }
  }

  Future<void> _recoverTasks() async {
    try {
      final res = await widget.state.client.recoverAiosTasks();
      _setStatus('Đã khôi phục ${res['recovered_count'] ?? 0} task treo về BLOCKED.');
      await _refreshAll();
    } catch (e) {
      _setStatus('Lỗi khôi phục task: $e', isError: true);
    }
  }

  Future<void> _createBackup() async {
    try {
      final res = await widget.state.client.createAiosBackup();
      if (res['ok'] == true) {
        _setStatus('Đã tạo backup SHA-256: ${res['backup_path']}');
      } else {
        _setStatus('Backup thất bại: ${res['error']}', isError: true);
      }
    } catch (e) {
      _setStatus('Lỗi backup: $e', isError: true);
    }
  }

  void _applyPresetToDraft(String preset) {
    final p = _presets[preset];
    if (p is Map) {
      setState(() {
        _draftPreset = preset;
        _draftConfig = _deepCopyMap(p);
        if (_policyNameCtrl.text.trim().isEmpty) {
          _policyNameCtrl.text = 'Policy $preset';
        }
      });
      _setStatus('Đã nạp mẫu "$preset" vào bản nháp. Bấm "Lưu & Kích hoạt" để áp dụng.');
    }
  }

  Future<void> _savePolicyDraft({required bool activateNow}) async {
    final c = widget.state.client;
    try {
      final scopeId = _policyScope == 'global' ? '' : _scopeIdCtrl.text.trim();
      if (_policyScope != 'global' && scopeId.isEmpty) {
        _setStatus('Cần nhập Project ID / Group ID khi scope khác global.', isError: true);
        return;
      }
      final draft = await c.saveAiosPolicyDraft({
        'scope': _policyScope,
        'scope_id': scopeId,
        'preset': _draftPreset,
        'name': _policyNameCtrl.text.trim().isEmpty
            ? 'Policy $_draftPreset'
            : _policyNameCtrl.text.trim(),
        'reason': _policyReasonCtrl.text.trim().isEmpty
            ? 'Cập nhật từ HQ AI Studio'
            : _policyReasonCtrl.text.trim(),
        'config': _draftConfig,
        'created_by': 'user',
      });
      final pid = (draft['policy_id'] ?? '').toString();
      if (activateNow && pid.isNotEmpty) {
        await c.activateAiosPolicy(pid, confirm: true);
        _setStatus('Đã lưu và kích hoạt cơ chế "$pid" (v${draft['version']}).');
      } else {
        _setStatus('Đã lưu bản nháp "$pid" (v${draft['version']}).');
      }
      _policyReasonCtrl.clear();
      await _refreshAll();
    } catch (e) {
      _setStatus('Không thể lưu cơ chế: $e', isError: true);
    }
  }

  Future<void> _rollbackPolicy() async {
    try {
      final scopeId = _policyScope == 'global' ? '' : _scopeIdCtrl.text.trim();
      final res = await widget.state.client.rollbackAiosPolicy(
        scope: _policyScope,
        scopeId: scopeId,
      );
      _setStatus('Đã rollback về "${res['name'] ?? res['policy_id']}" (v${res['version']}).');
      await _refreshAll();
    } catch (e) {
      _setStatus('Rollback thất bại: $e', isError: true);
    }
  }

  Future<void> _exportPolicyJson() async {
    try {
      final res = await widget.state.client.exportAiosPolicy(
        projectId: _policyScope == 'project' ? _scopeIdCtrl.text.trim() : '',
        groupId: _policyScope == 'group' ? _scopeIdCtrl.text.trim() : '',
      );
      final pretty = const JsonEncoder.withIndent('  ').convert(res['policy'] ?? res);
      await Clipboard.setData(ClipboardData(text: pretty));
      _setStatus('Đã sao chép JSON cơ chế AI-OS PRO vào clipboard.');
    } catch (e) {
      _setStatus('Xuất JSON thất bại: $e', isError: true);
    }
  }

  Future<void> _showImportPolicyDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nhập JSON Cơ chế AI-OS PRO'),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: ctrl,
            maxLines: 10,
            decoration: const InputDecoration(
              hintText: 'Dán JSON đã xuất (policy object hoặc config JSON)...',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Nhập bản nháp')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final parsed = jsonDecode(ctrl.text.trim());
      if (parsed is! Map<String, dynamic>) {
        _setStatus('JSON phải là object.', isError: true);
        return;
      }
      final res = await widget.state.client.importAiosPolicy(
        parsed,
        scope: _policyScope,
        scopeId: _policyScope == 'global' ? '' : _scopeIdCtrl.text.trim(),
      );
      _setStatus('Đã nhập bản nháp ${res['policy_id']} (v${res['version']}).');
      await _refreshAll();
    } catch (e) {
      _setStatus('Nhập JSON lỗi: $e', isError: true);
    }
  }

  Future<void> _showAddCustomRoleDialog() async {
    final idCtrl = TextEditingController();
    final aliasCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final ctxCtrl = TextEditingController();
    bool canWrite = false;
    bool canExec = true;
    bool canQc = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Thêm vai trò AI-OS PRO tùy chỉnh'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: idCtrl,
                  decoration: const InputDecoration(labelText: 'ID vai trò (vd: security)'),
                ),
                TextField(
                  controller: aliasCtrl,
                  decoration: const InputDecoration(labelText: 'Alias (vd: @security)'),
                ),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Tên tiếng Việt'),
                ),
                TextField(
                  controller: ctxCtrl,
                  decoration: const InputDecoration(labelText: 'Ngữ cảnh tối thiểu'),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Được sửa file workspace'),
                  value: canWrite,
                  onChanged: (v) => setD(() => canWrite = v),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Được chạy công cụ (tools)'),
                  value: canExec,
                  onChanged: (v) => setD(() => canExec = v),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Được chấm QC Gate'),
                  value: canQc,
                  onChanged: (v) => setD(() => canQc = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Thêm vào bản nháp')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final rid = idCtrl.text.trim().toLowerCase().replaceAll('@', '');
    if (rid.isEmpty) return;
    setState(() {
      _draftPreset = 'custom';
      final roles = List<Map<String, dynamic>>.from(
        ((_draftConfig['roles'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)),
      );
      roles.removeWhere((r) => r['id'] == rid);
      roles.add({
        'id': rid,
        'alias': aliasCtrl.text.trim().isEmpty ? '@$rid' : aliasCtrl.text.trim(),
        'title_vi': titleCtrl.text.trim().isEmpty ? rid : titleCtrl.text.trim(),
        'can_write_workspace': canWrite,
        'can_execute_tools': canExec,
        'can_issue_qc': canQc,
        'can_complete_task': false,
        'can_approve': false,
        'min_context': ctxCtrl.text.trim(),
      });
      _draftConfig['roles'] = roles;
      final stages = List<String>.from(((_draftConfig['pipeline_stages'] as List?) ?? const []).map((e) => e.toString()));
      if (!stages.contains(rid)) stages.add(rid);
      _draftConfig['pipeline_stages'] = stages;
    });
    _setStatus('Đã thêm vai trò "@$rid" vào bản nháp. Bấm "Lưu & Kích hoạt" để áp dụng.');
  }

  Future<void> _showCreateTaskDialog() async {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tạo Task AI-OS PRO mới'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Tiêu đề task'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: descCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Mô tả / mục tiêu'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tạo task')),
        ],
      ),
    );
    if (ok != true || titleCtrl.text.trim().isEmpty) return;
    try {
      final res = await widget.state.client.createAiosTask({
        'title': titleCtrl.text.trim(),
        'description': descCtrl.text.trim().isEmpty ? titleCtrl.text.trim() : descCtrl.text.trim(),
        'project_id': 'default',
        'priority': 'P2',
      });
      _setStatus('Đã tạo ${res['task_id']}.');
      await _refreshAll();
    } catch (e) {
      _setStatus('Tạo task lỗi: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = (_health['db'] as Map?)?.cast<String, dynamic>() ?? const {};
    final activePol = (_health['active_policy'] as Map?)?.cast<String, dynamic>() ?? const {};
    final accent = T3Colors.accent(context);

    return Scaffold(
      backgroundColor: T3Colors.canvas(context),
      body: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
            decoration: BoxDecoration(
              color: T3Colors.canvas(context),
              border: Border(bottom: BorderSide(color: T3Colors.border(context), width: 0.75)),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(CupertinoIcons.shield_lefthalf_fill, color: accent, size: 18),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'AI-OS PRO Control Center',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _pill(
                            context,
                            '${activePol['preset'] ?? _effectivePolicy['preset'] ?? 'standard'} · v${activePol['version'] ?? _effectivePolicy['version'] ?? 1}',
                            accent,
                          ),
                          const SizedBox(width: 6),
                          _pill(
                            context,
                            'DB: ${db['integrity'] ?? '...'}',
                            (db['integrity'] == 'ok') ? Colors.green : Colors.orange,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'SSOT hq-agent v${_health['version'] ?? '6.8.0'} · ${db['tasks'] ?? 0} task · ${db['evidence'] ?? 0} EVD · ${db['policies'] ?? 0} policy · ${_health['roles_count'] ?? 6} vai trò · ${db['dlq'] ?? 0} DLQ',
                        style: TextStyle(fontSize: 11.5, color: T3Colors.inkMuted(context)),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: _syncMcpAll,
                  icon: const Icon(CupertinoIcons.link, size: 14),
                  label: const Text('Sync MCP 4 Agent', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 4),
                TextButton.icon(
                  onPressed: _recoverTasks,
                  icon: const Icon(CupertinoIcons.arrow_counterclockwise, size: 14),
                  label: const Text('Khôi phục treo', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 4),
                TextButton.icon(
                  onPressed: _createBackup,
                  icon: const Icon(CupertinoIcons.archivebox, size: 14),
                  label: const Text('Backup DB', style: TextStyle(fontSize: 12)),
                ),
                IconButton(
                  tooltip: 'Làm mới',
                  onPressed: _loading ? null : _refreshAll,
                  icon: _loading
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(CupertinoIcons.refresh, size: 16),
                ),
              ],
            ),
          ),

          // Status banner
          if (_statusMsg != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
              color: (_statusIsError ? Colors.red : accent).withValues(alpha: 0.1),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _statusMsg!,
                      style: TextStyle(
                        fontSize: 12,
                        color: _statusIsError ? Colors.red.shade400 : T3Colors.ink(context),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(CupertinoIcons.xmark, size: 13),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => setState(() => _statusMsg = null),
                  ),
                ],
              ),
            ),

          // Tabs
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: T3Colors.border(context), width: 0.6)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _tabChip(_AiosTab.policy, 'Cơ chế (Policy)', CupertinoIcons.slider_horizontal_3),
                  _tabChip(_AiosTab.tasks, 'Tasks (${_tasks.length})', CupertinoIcons.checkmark_square),
                  _tabChip(_AiosTab.usage, 'Usage & Budget', CupertinoIcons.chart_bar),
                  _tabChip(_AiosTab.errors, 'Lỗi & DLQ (${_errors.length + _dlq.length})', CupertinoIcons.exclamationmark_triangle),
                  _tabChip(_AiosTab.proposals, 'Skill Proposals (${_proposals.length})', CupertinoIcons.sparkles),
                ],
              ),
            ),
          ),

          // Body
          Expanded(
            child: switch (_tab) {
              _AiosTab.policy => _buildPolicyTab(context),
              _AiosTab.tasks => _buildTasksTab(context),
              _AiosTab.usage => _buildUsageTab(context),
              _AiosTab.errors => _buildErrorsTab(context),
              _AiosTab.proposals => _buildProposalsTab(context),
            },
          ),
        ],
      ),
    );
  }

  Widget _tabChip(_AiosTab t, String label, IconData icon) {
    final selected = _tab == t;
    final accent = T3Colors.accent(context);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() => _tab = t),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.14) : T3Colors.elevated(context),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? accent.withValues(alpha: 0.45) : T3Colors.border(context),
              width: 0.75,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 13.5, color: selected ? accent : T3Colors.inkSecondary(context)),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.2,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? accent : T3Colors.ink(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPolicyTab(BuildContext context) {
    final qc = (_draftConfig['qc'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final budget = (_draftConfig['budget'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final events = (_draftConfig['events'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final roles = ((_draftConfig['roles'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final stages = ((_draftConfig['pipeline_stages'] as List?) ?? const []).map((e) => e.toString()).toList();

    void setQc(String k, bool v) {
      setState(() {
        _draftPreset = 'custom';
        final next = Map<String, dynamic>.from(qc)..[k] = v;
        _draftConfig['qc'] = next;
      });
    }

    void setBudget(String k, dynamic v) {
      setState(() {
        _draftPreset = 'custom';
        final next = Map<String, dynamic>.from(budget)..[k] = v;
        _draftConfig['budget'] = next;
      });
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // Scope & Presets
        _card(
          context,
          title: 'Nâng cấp & Tùy biến Cơ chế AI-OS PRO',
          subtitle: 'Mọi thay đổi được lưu theo version, hỗ trợ áp dụng theo Global / Project / Group và Rollback 1 chạm.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 150,
                    child: DropdownButtonFormField<String>(
                      initialValue: _policyScope,
                      decoration: const InputDecoration(labelText: 'Phạm vi (Scope)', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'global', child: Text('Global (Mặc định)')),
                        DropdownMenuItem(value: 'project', child: Text('Project')),
                        DropdownMenuItem(value: 'group', child: Text('Group')),
                      ],
                      onChanged: (v) {
                        setState(() => _policyScope = v ?? 'global');
                        unawaited(_refreshAll());
                      },
                    ),
                  ),
                  if (_policyScope != 'global')
                    SizedBox(
                      width: 180,
                      child: TextField(
                        controller: _scopeIdCtrl,
                        decoration: InputDecoration(
                          labelText: _policyScope == 'project' ? 'Project ID' : 'Group ID',
                          isDense: true,
                        ),
                      ),
                    ),
                  SizedBox(
                    width: 200,
                    child: TextField(
                      controller: _policyNameCtrl,
                      decoration: const InputDecoration(labelText: 'Tên phiên bản', isDense: true),
                    ),
                  ),
                  SizedBox(
                    width: 240,
                    child: TextField(
                      controller: _policyReasonCtrl,
                      decoration: const InputDecoration(labelText: 'Lý do nâng cấp', isDense: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => _applyPresetToDraft('standard'),
                    child: const Text('Nạp mẫu Chuẩn (Standard)'),
                  ),
                  OutlinedButton(
                    onPressed: () => _applyPresetToDraft('strict'),
                    child: const Text('Nạp mẫu Nghiêm ngặt (Strict)'),
                  ),
                  OutlinedButton(
                    onPressed: () => _applyPresetToDraft('fast'),
                    child: const Text('Nạp mẫu Nhanh (Fast)'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _exportPolicyJson,
                    icon: const Icon(CupertinoIcons.share, size: 13),
                    label: const Text('Xuất JSON'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _showImportPolicyDialog,
                    icon: const Icon(CupertinoIcons.tray_arrow_down, size: 13),
                    label: const Text('Nhập JSON'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // QC Gate Rules + Budget + Retry
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _card(
                context,
                title: 'QC Gate & Phê duyệt',
                child: Column(
                  children: [
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Bắt buộc đủ mọi AC'),
                      value: qc['require_all_ac'] == true,
                      onChanged: (v) => setQc('require_all_ac', v),
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Bắt buộc exit_code = 0'),
                      value: qc['require_exit_code_zero'] != false,
                      onChanged: (v) => setQc('require_exit_code_zero', v),
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Chặn khi vi phạm phạm vi Git'),
                      value: qc['block_on_scope_violation'] != false,
                      onChanged: (v) => setQc('block_on_scope_violation', v),
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Cho phép @qc chuyển COMPLETED'),
                      value: qc['allow_qc_complete'] != false,
                      onChanged: (v) => setQc('allow_qc_complete', v),
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Bắt buộc User duyệt COMPLETED'),
                      value: qc['require_user_approval'] == true,
                      onChanged: (v) => setQc('require_user_approval', v),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _card(
                context,
                title: 'Ngân sách & Event/DLQ',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: (budget['mode'] == 'block') ? 'block' : 'warn',
                      decoration: const InputDecoration(labelText: 'Hành động vượt ngân sách', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'warn', child: Text('Cảnh báo mềm (warn)')),
                        DropdownMenuItem(value: 'block', child: Text('Tạm dừng task (block)')),
                      ],
                      onChanged: (v) => setBudget('mode', v ?? 'warn'),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Giới hạn mặc định: ${budget['max_calls'] ?? 12} lượt gọi · ${budget['max_input_tokens'] ?? 80000} in / ${budget['max_output_tokens'] ?? 20000} out tokens',
                      style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context)),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Retry trước khi vào DLQ: ${events['max_retries'] ?? 3} lần · Tự phục hồi khi restart: ${events['auto_recover_on_restart'] != false ? "Bật" : "Tắt"}',
                      style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context)),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Thứ tự Pipeline hiện tại:',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: T3Colors.ink(context)),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final s in stages) _pill(context, '@$s', T3Colors.accent(context)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Roles & Custom Roles
        _card(
          context,
          title: 'Vai trò & Ranh giới quyền (${roles.length})',
          trailing: OutlinedButton.icon(
            onPressed: _showAddCustomRoleDialog,
            icon: const Icon(CupertinoIcons.plus, size: 13),
            label: const Text('Thêm vai trò', style: TextStyle(fontSize: 12)),
          ),
          child: Column(
            children: [
              for (final r in roles)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      _pill(context, '${r['alias'] ?? r['id']}', T3Colors.accent(context)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${r['title_vi'] ?? r['id']} · ${r['min_context'] ?? ''}',
                          style: TextStyle(fontSize: 12.2, color: T3Colors.ink(context)),
                        ),
                      ),
                      Text(
                        '${r['can_write_workspace'] == true ? "Ghi file" : "Read-only"}${r['can_issue_qc'] == true ? " · QC" : ""}',
                        style: TextStyle(fontSize: 11.2, color: T3Colors.inkMuted(context)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Action bar
        Row(
          children: [
            FilledButton.icon(
              onPressed: () => _savePolicyDraft(activateNow: true),
              icon: const Icon(CupertinoIcons.checkmark_seal_fill, size: 15),
              label: const Text('Lưu & Kích hoạt ngay'),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: () => _savePolicyDraft(activateNow: false),
              child: const Text('Chỉ lưu bản nháp'),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: _rollbackPolicy,
              icon: const Icon(CupertinoIcons.arrow_uturn_left, size: 14),
              label: const Text('Rollback bản trước'),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Version history
        _card(
          context,
          title: 'Lịch sử phiên bản Cơ chế (${_policies.length})',
          child: _policies.isEmpty
              ? Text(
                  'Đang dùng preset mặc định (standard). Lưu phiên bản mới để bắt đầu lịch sử nâng cấp.',
                  style: TextStyle(fontSize: 12, color: T3Colors.inkMuted(context)),
                )
              : Column(
                  children: [
                    for (final p in _policies)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${p['name']} (v${p['version']}) · [${p['scope']}${p['scope_id'] != '' ? ':${p['scope_id']}' : ''}]',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${p['policy_id']} · preset=${p['preset']} · by=${p['created_by']} · ${p['reason']}',
                          style: TextStyle(fontSize: 11.2, color: T3Colors.inkMuted(context)),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _pill(
                              context,
                              '${p['status']}',
                              p['status'] == 'active'
                                  ? Colors.green
                                  : (p['status'] == 'draft' ? Colors.orange : Colors.grey),
                            ),
                            if (p['status'] != 'active') ...[
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: () async {
                                  await widget.state.client.activateAiosPolicy('${p['policy_id']}', confirm: true);
                                  _setStatus('Đã kích hoạt ${p['policy_id']}.');
                                  await _refreshAll();
                                },
                                child: const Text('Kích hoạt', style: TextStyle(fontSize: 11.5)),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildTasksTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            FilledButton.icon(
              onPressed: _showCreateTaskDialog,
              icon: const Icon(CupertinoIcons.plus, size: 14),
              label: const Text('Tạo Task AI-OS PRO'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_tasks.isEmpty)
          _card(
            context,
            title: 'Chưa có task nào',
            child: Text(
              'Hãy tạo task mới tại đây hoặc chạy 1 nhóm Multi-Agent ở chế độ "AI-OS PRO".',
              style: TextStyle(fontSize: 12, color: T3Colors.inkMuted(context)),
            ),
          ),
        for (final t in _tasks)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _card(
              context,
              title: '${t['task_id']} · ${t['title']}',
              subtitle: 'project=${t['project_id']} · priority=${t['priority']} · cập nhật: ${t['updated_at']}',
              trailing: _pill(
                context,
                '${t['status']}',
                t['status'] == 'COMPLETED' || t['status'] == 'PASSED'
                    ? Colors.green
                    : (t['status'] == 'FAILED' || t['status'] == 'BLOCKED' || t['status'] == 'BLOCKED_BUDGET'
                        ? Colors.red
                        : T3Colors.accent(context)),
              ),
              child: Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () async {
                      final res = await widget.state.client.evaluateAiosQc('${t['task_id']}');
                      _setStatus('QC ${t['task_id']}: ${res['qc_status']} — ${res['decision'] ?? ''}');
                      await _refreshAll();
                    },
                    child: const Text('Chạy QC Gate'),
                  ),
                  if (t['status'] == 'PASSED')
                    FilledButton(
                      onPressed: () async {
                        try {
                          await widget.state.client.transitionAiosTask(
                            '${t['task_id']}',
                            toState: 'COMPLETED',
                            actor: 'user',
                            reason: 'User duyệt hoàn tất trên Desktop',
                          );
                          _setStatus('Đã duyệt COMPLETED cho ${t['task_id']}.');
                          await _refreshAll();
                        } catch (e) {
                          _setStatus('Không thể duyệt: $e', isError: true);
                        }
                      },
                      child: const Text('Duyệt COMPLETED'),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildUsageTab(BuildContext context) {
    final records = ((_usage['records'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _card(
          context,
          title: 'Token Usage (7 ngày qua)',
          subtitle: 'Tổng Input: ${_usage['total_input_tokens'] ?? 0} · Tổng Output: ${_usage['total_output_tokens'] ?? 0} · Bản ghi: ${records.length}',
          trailing: OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: const JsonEncoder.withIndent('  ').convert(_usage)),
              );
              _setStatus('Đã sao chép báo cáo Usage JSON.');
            },
            icon: const Icon(CupertinoIcons.doc_on_doc, size: 13),
            label: const Text('Copy JSON'),
          ),
          child: records.isEmpty
              ? Text('Chưa có bản ghi token nào.', style: TextStyle(fontSize: 12, color: T3Colors.inkMuted(context)))
              : Column(
                  children: [
                    for (final r in records.take(40))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${r['task_id'] ?? '-'} · @${r['agent']} (${r['provider']}/${r['model']})',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Text(
                          'in=${r['input_tokens']} · out=${r['output_tokens']}',
                          style: TextStyle(fontSize: 11.5, color: T3Colors.inkSecondary(context)),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildErrorsTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _card(
          context,
          title: 'Error Log (${_errors.length})',
          child: _errors.isEmpty
              ? Text('Không có lỗi nào được ghi nhận.', style: TextStyle(fontSize: 12, color: T3Colors.inkMuted(context)))
              : Column(
                  children: [
                    for (final e in _errors)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('[${e['category']}] ${e['symptom']}', style: const TextStyle(fontSize: 12)),
                        subtitle: Text('task=${e['task_id']} · agent=${e['agent']} · status=${e['status']}', style: const TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 14),
        _card(
          context,
          title: 'Dead-Letter Queue (${_dlq.length})',
          child: _dlq.isEmpty
              ? Text('DLQ trống — toàn bộ event xử lý ổn định.', style: TextStyle(fontSize: 12, color: T3Colors.inkMuted(context)))
              : Column(
                  children: [
                    for (final d in _dlq)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${d['event_id']} · ${d['event_type']}', style: const TextStyle(fontSize: 12)),
                        subtitle: Text('${d['error_reason']}', style: const TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildProposalsTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _card(
          context,
          title: 'Skill Proposals (${_proposals.length})',
          subtitle: 'Vòng đời an toàn: draft → test_proposal (testing) → User duyệt kích hoạt (approved).',
          child: _proposals.isEmpty
              ? Text('Chưa có đề xuất Skill nào.', style: TextStyle(fontSize: 12, color: T3Colors.inkMuted(context)))
              : Column(
                  children: [
                    for (final p in _proposals)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${p['skill_name']} v${p['version']} (${p['proposal_id']})', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                        subtitle: Text('status=${p['status']} · ${p['description'] ?? ''}', style: const TextStyle(fontSize: 11.2)),
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            if (p['status'] == 'draft')
                              OutlinedButton(
                                onPressed: () async {
                                  await widget.state.client.testAiosProposal('${p['proposal_id']}');
                                  _setStatus('Đã kiểm thử ${p['proposal_id']}.');
                                  await _refreshAll();
                                },
                                child: const Text('Kiểm thử'),
                              ),
                            if (p['status'] == 'testing')
                              FilledButton(
                                onPressed: () async {
                                  await widget.state.client.approveAiosProposal('${p['proposal_id']}');
                                  _setStatus('Đã kích hoạt Skill ${p['skill_name']}.');
                                  await _refreshAll();
                                },
                                child: const Text('Duyệt'),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _pill(BuildContext context, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 0.6),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.8, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }

  Widget _card(
    BuildContext context, {
    required String title,
    String? subtitle,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: T3Colors.surface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: T3Colors.border(context), width: 0.75),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: T3Colors.ink(context),
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 11.4, color: T3Colors.inkMuted(context)),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
