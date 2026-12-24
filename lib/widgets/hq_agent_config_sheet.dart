import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/agent_state.dart';
import 't3_theme.dart';

Future<void> showHqAgentConfigSheet(
  BuildContext context, {
  required AgentState state,
  required Color accent,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _HqAgentConfigSheet(state: state, accent: accent),
  );
}

class _HqAgentConfigSheet extends StatefulWidget {
  const _HqAgentConfigSheet({required this.state, required this.accent});

  final AgentState state;
  final Color accent;

  @override
  State<_HqAgentConfigSheet> createState() => _HqAgentConfigSheetState();
}

class _HqAgentConfigSheetState extends State<_HqAgentConfigSheet> {
  bool _loading = true;
  bool _saving = false;
  bool _importing = false;
  String? _error;
  String? _statusBanner;
  int _tab = 0; // 0 = Providers & Custom API, 1 = Agent & MCP

  String _activeProviderId = '';
  String _activeModel = '';
  bool _binaryInstalled = false;
  String _binaryPath = '';
  bool _loadSkills = true;

  List<Map<String, dynamic>> _providers = [];
  List<Map<String, dynamic>> _mcpServers = [];
  List<Map<String, dynamic>> _presets = [];

  final TextEditingController _systemPromptCtrl = TextEditingController();
  final TextEditingController _maxTurnsCtrl = TextEditingController(text: '40');
  final TextEditingController _temperatureCtrl =
      TextEditingController(text: '0.2');
  final TextEditingController _maxTokensCtrl =
      TextEditingController(text: '8192');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _systemPromptCtrl.dispose();
    _maxTurnsCtrl.dispose();
    _temperatureCtrl.dispose();
    _maxTokensCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.state.fetchHqAgentConfig();
      if (!mounted) return;
      _applyServerConfig(data);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Không tải được cấu hình HQ Agent: $e';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyServerConfig(Map<String, dynamic> data) {
    final rawProviders = (data['providers'] as List?) ?? const [];
    final rawMcps = (data['mcp_servers'] as List?) ?? const [];
    final rawPresets = (data['presets'] as List?) ?? const [];

    setState(() {
      _binaryInstalled = data['binary_installed'] == true;
      _binaryPath = (data['binary_path'] ?? '').toString();
      _activeProviderId = (data['active_provider_id'] ?? '').toString();
      _activeModel = (data['active_model'] ?? '').toString();
      _loadSkills = data['load_workspace_skills'] != false;
      _systemPromptCtrl.text = (data['system_prompt'] ?? '').toString();
      _maxTurnsCtrl.text = (data['max_turns'] ?? 40).toString();
      _temperatureCtrl.text =
          data['temperature'] == null ? '' : data['temperature'].toString();
      _maxTokensCtrl.text =
          data['max_tokens'] == null ? '' : data['max_tokens'].toString();

      _providers = rawProviders
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      _mcpServers = rawMcps
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      _presets = rawPresets
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    });
  }

  Future<void> _save({String? successMessage}) async {
    setState(() {
      _saving = true;
      _error = null;
      _statusBanner = null;
    });
    try {
      final maxTurns = int.tryParse(_maxTurnsCtrl.text.trim()) ?? 40;
      final temp = double.tryParse(_temperatureCtrl.text.trim());
      final maxTokens = int.tryParse(_maxTokensCtrl.text.trim());
      final payload = <String, dynamic>{
        'active_provider_id': _activeProviderId,
        'active_model': _activeModel,
        'system_prompt': _systemPromptCtrl.text,
        'max_turns': maxTurns,
        'temperature': temp,
        'max_tokens': maxTokens,
        'load_workspace_skills': _loadSkills,
        'providers': _providers,
        'mcp_servers': _mcpServers,
      };
      final res = await widget.state.saveHqAgentConfig(payload);
      if (!mounted) return;
      _applyServerConfig(res);
      setState(() {
        _statusBanner = successMessage ?? 'Đã lưu cấu hình HQ Agent thành công.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Lưu cấu hình thất bại: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _importFromHermes() async {
    setState(() {
      _importing = true;
      _error = null;
      _statusBanner = null;
    });
    try {
      final res = await widget.state.importHqAgentFromHermes();
      if (!mounted) return;
      final cnt = (res['imported_count'] as num?)?.toInt() ?? 0;
      if (res['config'] is Map) {
        _applyServerConfig(Map<String, dynamic>.from(res['config'] as Map));
      }
      setState(() {
        _statusBanner = cnt > 0
            ? 'Đã nhập $cnt Custom Provider từ Hermes vào HQ Agent!'
            : 'Không tìm thấy Custom Provider mới trong ~/.hermes/config.yaml.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Nhập từ Hermes thất bại: $e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _openProviderEditor({Map<String, dynamic>? existing, int? index}) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => _ProviderEditorDialog(
        state: widget.state,
        accent: widget.accent,
        existing: existing,
        presets: _presets,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index != null && index >= 0 && index < _providers.length) {
        _providers[index] = result;
      } else {
        _providers.add(result);
      }
      final pid = (result['id'] ?? '').toString();
      final defModel = (result['default_model'] ?? '').toString();
      if (_activeProviderId.isEmpty || result['_set_active'] == true) {
        _activeProviderId = pid;
        if (defModel.isNotEmpty) {
          _activeModel = '$pid::$defModel';
        }
      }
      result.remove('_set_active');
    });
    await _save(successMessage: 'Đã cập nhật Provider "${result['name']}".');
  }

  Future<void> _openMcpEditor({Map<String, dynamic>? existing, int? index}) async {
    final nameCtrl =
        TextEditingController(text: (existing?['name'] ?? '').toString());
    final cmdCtrl =
        TextEditingController(text: (existing?['command'] ?? '').toString());
    final argsCtrl = TextEditingController(
      text: ((existing?['args'] as List?) ?? const []).join(' '),
    );
    bool enabled = existing?['enabled'] != false;

    final saved = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(existing == null ? 'Thêm MCP Server (stdio)' : 'Sửa MCP Server'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên dịch vụ MCP',
                    hintText: 'VD: Filesystem, GitHub, Fetch...',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: cmdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Lệnh chạy (command)',
                    hintText: 'VD: npx, uvx, python3...',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: argsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tham số (args cách nhau bằng dấu cách)',
                    hintText: 'VD: -y @modelcontextprotocol/server-filesystem .',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Kích hoạt MCP Server này'),
                  value: enabled,
                  onChanged: (v) => setDlgState(() => enabled = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                final cmd = cmdCtrl.text.trim();
                if (name.isEmpty || cmd.isEmpty) return;
                final args = argsCtrl.text
                    .trim()
                    .split(RegExp(r'\s+'))
                    .where((s) => s.isNotEmpty)
                    .toList();
                Navigator.of(ctx).pop({
                  'id': existing?['id'] ?? name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
                  'name': name,
                  'transport': 'stdio',
                  'command': cmd,
                  'args': args,
                  'enabled': enabled,
                });
              },
              child: const Text('Lưu MCP'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    cmdCtrl.dispose();
    argsCtrl.dispose();

    if (saved == null || !mounted) return;
    setState(() {
      if (index != null && index >= 0 && index < _mcpServers.length) {
        _mcpServers[index] = saved;
      } else {
        _mcpServers.add(saved);
      }
    });
    await _save(successMessage: 'Đã cập nhật MCP Server "${saved['name']}".');
  }

  @override
  Widget build(BuildContext context) {
    final bg = T3Colors.surface(context);
    final border = T3Colors.border(context);

    return DraggableScrollableSheet(
      initialChildSize: 0.86,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      expand: false,
      builder: (context, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: border, width: 0.8)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: T3Colors.inkMuted(context).withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: widget.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        CupertinoIcons.bolt_fill,
                        color: widget.accent,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cấu hình HQ Agent (Rust)',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          Text(
                            _binaryInstalled
                                ? 'Sẵn sàng · Custom API, Tool tự trị & MCP'
                                : 'Chưa tìm thấy binary hq-agent trên máy đang chọn',
                            style: TextStyle(
                              fontSize: 12,
                              color: _binaryInstalled
                                  ? T3Colors.greenOf(context)
                                  : T3Colors.amberOf(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: _saving ? null : () => _save(),
                      child: _saving
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Lưu'),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(CupertinoIcons.xmark_circle_fill),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(child: Text('Custom API & Providers')),
                        selected: _tab == 0,
                        onSelected: (_) => setState(() => _tab = 0),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(child: Text('Agent & MCP Services')),
                        selected: _tab == 1,
                        onSelected: (_) => setState(() => _tab = 1),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: T3Colors.redOf(context).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: T3Colors.redOf(context).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: T3Colors.redOf(context),
                      ),
                    ),
                  ),
                ),
              if (_statusBanner != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: T3Colors.greenOf(context).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: T3Colors.greenOf(context).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      _statusBanner!,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: T3Colors.greenOf(context),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _tab == 0
                        ? _buildProvidersTab(scrollCtrl)
                        : _buildAgentAndMcpTab(scrollCtrl),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProvidersTab(ScrollController scrollCtrl) {
    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => _openProviderEditor(),
              icon: const Icon(CupertinoIcons.add, size: 16),
              label: const Text('Thêm Custom API / Provider'),
            ),
            OutlinedButton.icon(
              onPressed: _importing ? null : _importFromHermes,
              icon: _importing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(CupertinoIcons.cloud_download, size: 15),
              label: const Text('Nhập nhanh từ Hermes'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (int i = 0; i < _providers.length; i++) _buildProviderCard(i),
        if (_providers.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Chưa có Provider nào. Bấm "Thêm Custom API / Provider" để kết nối OpenAI-compatible, Anthropic, Gemini, DeepSeek, OpenRouter hoặc Ollama.',
              textAlign: TextAlign.center,
              style: TextStyle(color: T3Colors.inkSecondary(context)),
            ),
          ),
      ],
    );
  }

  Widget _buildProviderCard(int index) {
    final p = _providers[index];
    final id = (p['id'] ?? '').toString();
    final name = (p['name'] ?? id).toString();
    final kind = (p['kind'] ?? 'openai_compat').toString();
    final baseUrl = (p['base_url'] ?? '').toString();
    final hasKey = p['has_api_key'] == true ||
        ((p['api_key'] ?? '').toString().trim().isNotEmpty);
    final defModel = (p['default_model'] ?? '').toString();
    final models = ((p['models'] as List?) ?? const []).cast<dynamic>();
    final enabled = p['enabled'] != false;
    final isActive = id == _activeProviderId;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: T3Colors.sidebar(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isActive
              ? widget.accent.withValues(alpha: 0.6)
              : T3Colors.border(context),
          width: isActive ? 1.3 : 0.8,
        ),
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
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: T3Colors.ink(context),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: widget.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            kind,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: widget.accent,
                            ),
                          ),
                        ),
                        if (isActive) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: T3Colors.greenOf(context)
                                  .withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              'Mặc định',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: T3Colors.greenOf(context),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      baseUrl.isEmpty ? '(Chưa đặt Base URL)' : baseUrl,
                      style: TextStyle(
                        fontSize: 12,
                        color: T3Colors.inkSecondary(context),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Switch(
                value: enabled,
                onChanged: (v) {
                  setState(() => _providers[index]['enabled'] = v);
                  _save(successMessage: v ? 'Đã bật $name.' : 'Đã tắt $name.');
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Model: ${defModel.isEmpty ? "-" : defModel} (${models.length} models)',
                style: TextStyle(
                  fontSize: 12,
                  color: T3Colors.inkSecondary(context),
                ),
              ),
              Text(
                hasKey ? '• 🔑 Đã có API Key' : '• Chưa có API Key',
                style: TextStyle(
                  fontSize: 12,
                  color: hasKey
                      ? T3Colors.greenOf(context)
                      : T3Colors.amberOf(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (!isActive)
                OutlinedButton(
                  onPressed: () {
                    setState(() {
                      _providers[index]['enabled'] = true;
                      _activeProviderId = id;
                      if (defModel.isNotEmpty) {
                        _activeModel = '$id::$defModel';
                      }
                    });
                    _save(successMessage: 'Đã chọn $name làm Provider mặc định.');
                  },
                  child: const Text('Đặt mặc định'),
                ),
              OutlinedButton.icon(
                onPressed: () => _openProviderEditor(existing: p, index: index),
                icon: const Icon(CupertinoIcons.pencil, size: 14),
                label: const Text('Sửa / Quét Model'),
              ),
              if (_providers.length > 1)
                TextButton.icon(
                  onPressed: () {
                    setState(() => _providers.removeAt(index));
                    _save(successMessage: 'Đã xóa Provider "$name".');
                  },
                  icon: Icon(
                    CupertinoIcons.trash,
                    size: 14,
                    color: T3Colors.redOf(context),
                  ),
                  label: Text(
                    'Xóa',
                    style: TextStyle(color: T3Colors.redOf(context)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAgentAndMcpTab(ScrollController scrollCtrl) {
    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        Text(
          'Hành vi HQ Agent',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: T3Colors.ink(context),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _systemPromptCtrl,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'System Prompt',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _maxTurnsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Max Tool Turns',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _temperatureCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Temperature',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _maxTokensCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Max Tokens',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Tự động đọc AGENTS.md & Skills cục bộ'),
          subtitle: const Text('Nạp quy tắc workspace và ~/.agents/skills'),
          value: _loadSkills,
          onChanged: (v) => setState(() => _loadSkills = v),
        ),
        if (_binaryPath.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Binary: $_binaryPath',
            style: TextStyle(fontSize: 11.5, color: T3Colors.inkMuted(context)),
          ),
        ],
        const Divider(height: 28),
        Row(
          children: [
            Expanded(
              child: Text(
                'MCP Servers (Dịch vụ mở rộng)',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: () => _openMcpEditor(),
              icon: const Icon(CupertinoIcons.add, size: 15),
              label: const Text('Thêm MCP'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_mcpServers.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: T3Colors.sidebar(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: T3Colors.border(context)),
            ),
            child: Text(
              'Chưa kết nối MCP Server nào. Bạn có thể thêm bất kỳ MCP stdio server (VD: npx, uvx, python) để HQ Agent sử dụng thêm công cụ bên ngoài.',
              style: TextStyle(
                fontSize: 12.5,
                color: T3Colors.inkSecondary(context),
              ),
            ),
          ),
        for (int i = 0; i < _mcpServers.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text((_mcpServers[i]['name'] ?? _mcpServers[i]['id'] ?? '').toString()),
              subtitle: Text(
                '${_mcpServers[i]['command'] ?? ''} ${((_mcpServers[i]['args'] as List?) ?? const []).join(' ')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: _mcpServers[i]['enabled'] != false,
                    onChanged: (v) {
                      setState(() => _mcpServers[i]['enabled'] = v);
                      _save();
                    },
                  ),
                  IconButton(
                    icon: const Icon(CupertinoIcons.pencil, size: 18),
                    onPressed: () =>
                        _openMcpEditor(existing: _mcpServers[i], index: i),
                  ),
                  IconButton(
                    icon: Icon(
                      CupertinoIcons.trash,
                      size: 18,
                      color: T3Colors.redOf(context),
                    ),
                    onPressed: () {
                      setState(() => _mcpServers.removeAt(i));
                      _save();
                    },
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ProviderEditorDialog extends StatefulWidget {
  const _ProviderEditorDialog({
    required this.state,
    required this.accent,
    required this.presets,
    this.existing,
  });

  final AgentState state;
  final Color accent;
  final List<Map<String, dynamic>> presets;
  final Map<String, dynamic>? existing;

  @override
  State<_ProviderEditorDialog> createState() => _ProviderEditorDialogState();
}

class _ProviderEditorDialogState extends State<_ProviderEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _baseUrlCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _defaultModelCtrl;
  late final TextEditingController _modelsCtrl;
  late final TextEditingController _headersCtrl;

  String _kind = 'openai_compat';
  bool _enabled = true;
  bool _setActive = false;
  bool _obscureKey = true;
  bool _testing = false;
  String? _testMessage;
  bool _testOk = false;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _nameCtrl = TextEditingController(text: (ex?['name'] ?? '').toString());
    _baseUrlCtrl =
        TextEditingController(text: (ex?['base_url'] ?? '').toString());
    _apiKeyCtrl = TextEditingController(text: '');
    _defaultModelCtrl =
        TextEditingController(text: (ex?['default_model'] ?? '').toString());
    _modelsCtrl = TextEditingController(
      text: ((ex?['models'] as List?) ?? const []).join(', '),
    );
    final hdrs = (ex?['headers'] as Map?) ?? const {};
    _headersCtrl = TextEditingController(
      text: hdrs.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
    );
    _kind = (ex?['kind'] ?? 'openai_compat').toString();
    _enabled = ex?['enabled'] != false;
    _setActive = ex == null;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _baseUrlCtrl.dispose();
    _apiKeyCtrl.dispose();
    _defaultModelCtrl.dispose();
    _modelsCtrl.dispose();
    _headersCtrl.dispose();
    super.dispose();
  }

  Map<String, String> _parseHeaders() {
    final out = <String, String>{};
    for (final raw in _headersCtrl.text.split('\n')) {
      final line = raw.trim();
      final idx = line.indexOf(':');
      if (idx > 0) {
        final k = line.substring(0, idx).trim();
        final v = line.substring(idx + 1).trim();
        if (k.isNotEmpty) out[k] = v;
      }
    }
    return out;
  }

  void _applyPreset(Map<String, dynamic> preset) {
    setState(() {
      _nameCtrl.text = (preset['name'] ?? '').toString();
      _kind = (preset['kind'] ?? 'openai_compat').toString();
      _baseUrlCtrl.text = (preset['base_url'] ?? '').toString();
      _defaultModelCtrl.text = (preset['default_model'] ?? '').toString();
      _modelsCtrl.text = ((preset['models'] as List?) ?? const []).join(', ');
    });
  }

  Future<void> _testAndScanModels() async {
    setState(() {
      _testing = true;
      _testMessage = null;
    });
    try {
      final res = await widget.state.fetchHqAgentProviderModels({
        'provider_id': widget.existing?['id'] ?? '',
        'kind': _kind,
        'base_url': _baseUrlCtrl.text.trim(),
        'api_key': _apiKeyCtrl.text.trim(),
        'headers': _parseHeaders(),
      });
      if (!mounted) return;
      final ok = res['ok'] == true;
      final models = ((res['models'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((s) => s.isNotEmpty)
          .toList();
      final ms = res['latency_ms'];
      setState(() {
        _testOk = ok;
        if (ok) {
          _testMessage =
              'Kết nối thành công (${ms ?? 0}ms) · Tìm thấy ${models.length} model!';
          if (models.isNotEmpty) {
            _modelsCtrl.text = models.take(40).join(', ');
            if (_defaultModelCtrl.text.trim().isEmpty) {
              _defaultModelCtrl.text = models.first;
            }
          }
        } else {
          _testMessage = (res['error'] ?? 'Kết nối thất bại').toString();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testOk = false;
        _testMessage = 'Lỗi kiểm tra: $e';
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasSavedKey = widget.existing?['has_api_key'] == true;
    final maskedKey = (widget.existing?['api_key_masked'] ?? '').toString();

    return AlertDialog(
      title: Text(
        widget.existing == null
            ? 'Thêm Custom API / Provider'
            : 'Chỉnh sửa Provider',
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.existing == null && widget.presets.isNotEmpty) ...[
                Text(
                  'Mẫu nhanh (Preset)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: T3Colors.inkSecondary(context),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final pr in widget.presets)
                      ActionChip(
                        label: Text(
                          (pr['name'] ?? '').toString(),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        onPressed: () => _applyPreset(pr),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tên hiển thị',
                  hintText: 'VD: Toke Proxy, DeepSeek, Ollama...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _kind,
                decoration: const InputDecoration(
                  labelText: 'Giao thức API',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'openai_compat',
                    child: Text('OpenAI-Compatible (/v1/chat/completions)'),
                  ),
                  DropdownMenuItem(
                    value: 'anthropic',
                    child: Text('Anthropic Claude (/v1/messages)'),
                  ),
                  DropdownMenuItem(
                    value: 'gemini',
                    child: Text('Google Gemini (v1beta)'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _kind = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _baseUrlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Base URL',
                  hintText: 'https://toke.hoangquoc.click/v1',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _apiKeyCtrl,
                obscureText: _obscureKey,
                decoration: InputDecoration(
                  labelText: hasSavedKey
                      ? 'API Key (đang lưu: $maskedKey — để trống để giữ nguyên)'
                      : 'API Key',
                  hintText: 'sk-...',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureKey ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
                      size: 18,
                    ),
                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _testing ? null : _testAndScanModels,
                    icon: _testing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(CupertinoIcons.search, size: 15),
                    label: const Text('Kiểm tra & Quét Model (/models)'),
                  ),
                ],
              ),
              if (_testMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _testMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _testOk
                        ? T3Colors.greenOf(context)
                        : T3Colors.redOf(context),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _defaultModelCtrl,
                decoration: const InputDecoration(
                  labelText: 'Model mặc định',
                  hintText: 'VD: claude-sonnet-4, deepseek-chat, gpt-4.1-mini',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _modelsCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Danh sách Model (cách nhau bằng dấu phẩy)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _headersCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Custom Headers (tùy chọn, mỗi dòng "Key: Value")',
                  hintText: 'X-Title: HQ AI Studio',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Đặt làm Provider mặc định của HQ Agent'),
                value: _setActive,
                onChanged: (v) => setState(() => _setActive = v == true),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameCtrl.text.trim();
            final baseUrl = _baseUrlCtrl.text.trim();
            if (name.isEmpty || baseUrl.isEmpty) return;
            final models = _modelsCtrl.text
                .split(RegExp(r'[,\n]+'))
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList();
            final defModel = _defaultModelCtrl.text.trim().isNotEmpty
                ? _defaultModelCtrl.text.trim()
                : (models.isNotEmpty ? models.first : '');
            Navigator.of(context).pop({
              'id': widget.existing?['id'] ??
                  name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
              'name': name,
              'kind': _kind,
              'base_url': baseUrl,
              'api_key': _apiKeyCtrl.text.trim(),
              'default_model': defModel,
              'models': models,
              'headers': _parseHeaders(),
              'enabled': _enabled,
              '_set_active': _setActive,
            });
          },
          child: const Text('Lưu Provider'),
        ),
      ],
    );
  }
}
