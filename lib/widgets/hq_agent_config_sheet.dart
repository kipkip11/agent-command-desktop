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
  int _tab = 0; // 0 = Custom API, 1 = Skills & Self-Learning, 2 = Plugins, MCP & Cron

  String _activeProviderId = '';
  String _activeModel = '';
  bool _binaryInstalled = false;
  String _binaryPath = '';
  bool _loadSkills = true;
  // v6.0 Logic-Driven Autonomy state
  String _autonomyMode = 'autonomous';
  bool _autoResolveAmbiguity = true;
  bool _allowTier2WithoutAsk = true;
  bool _hardBlockDestructive = true;

  List<Map<String, dynamic>> _providers = [];
  List<Map<String, dynamic>> _mcpServers = [];
  List<Map<String, dynamic>> _presets = [];

  // v2.0 Extensions state
  int _skillsTotal = 0;
  Map<String, dynamic> _skillsCounts = {};
  List<Map<String, dynamic>> _skills = [];
  List<Map<String, dynamic>> _plugins = [];
  List<Map<String, dynamic>> _memories = [];
  List<Map<String, dynamic>> _schedules = [];
  String _skillSearch = '';

  final TextEditingController _systemPromptCtrl = TextEditingController();
  final TextEditingController _soulCtrl = TextEditingController();
  final TextEditingController _maxTurnsCtrl = TextEditingController(text: '40');
  final TextEditingController _temperatureCtrl =
      TextEditingController(text: '0.2');
  final TextEditingController _maxTokensCtrl =
      TextEditingController(text: '8192');

  // v3.0 Bridges, Media & Browser CDP state
  bool _tgEnabled = false;
  bool _hasTgToken = false;
  String _tgTokenMasked = '';
  final TextEditingController _tgTokenCtrl = TextEditingController();
  final TextEditingController _tgAllowedCtrl = TextEditingController();
  final TextEditingController _discordWebhookCtrl = TextEditingController();
  final TextEditingController _customWebhookCtrl = TextEditingController();
  String _imageProvider = 'openai_compat';
  final TextEditingController _imageModelCtrl =
      TextEditingController(text: 'gpt-image-1');
  final TextEditingController _falKeyCtrl = TextEditingController();
  bool _hasFalKey = false;
  String _falKeyMasked = '';
  final TextEditingController _ttsVoiceCtrl =
      TextEditingController(text: 'vi-VN-HoaiMyNeural');
  final TextEditingController _cdpUrlCtrl = TextEditingController();
  final TextEditingController _cdpPortCtrl = TextEditingController(text: '9229');
  bool _auditing = false;
  String? _auditSummary;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _systemPromptCtrl.dispose();
    _soulCtrl.dispose();
    _maxTurnsCtrl.dispose();
    _temperatureCtrl.dispose();
    _maxTokensCtrl.dispose();
    _tgTokenCtrl.dispose();
    _tgAllowedCtrl.dispose();
    _discordWebhookCtrl.dispose();
    _customWebhookCtrl.dispose();
    _imageModelCtrl.dispose();
    _falKeyCtrl.dispose();
    _ttsVoiceCtrl.dispose();
    _cdpUrlCtrl.dispose();
    _cdpPortCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.state.fetchHqAgentConfig(),
        widget.state.fetchHqAgentExtensions().catchError((_) => <String, dynamic>{}),
      ]);
      if (!mounted) return;
      _applyServerConfig(results[0]);
      if (results[1].isNotEmpty) {
        _applyExtensions(results[1]);
      }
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
      final autonomy = data['autonomy'] is Map
          ? Map<String, dynamic>.from(data['autonomy'] as Map)
          : const <String, dynamic>{};
      final rawMode = (autonomy['mode'] ?? 'autonomous').toString();
      _autonomyMode =
          (rawMode == 'guarded' || rawMode == 'manual') ? rawMode : 'autonomous';
      _autoResolveAmbiguity = autonomy['auto_resolve_ambiguity'] != false;
      _allowTier2WithoutAsk = autonomy['allow_tier2_without_ask'] != false;
      _hardBlockDestructive = autonomy['hard_block_destructive'] != false;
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

      final bridges = data['bridges'] is Map
          ? Map<String, dynamic>.from(data['bridges'] as Map)
          : const <String, dynamic>{};
      _tgEnabled = bridges['telegram_enabled'] == true;
      _hasTgToken = bridges['has_telegram_token'] == true;
      _tgTokenMasked = (bridges['telegram_token_masked'] ?? '').toString();
      _tgTokenCtrl.clear();
      _tgAllowedCtrl.text =
          ((bridges['telegram_allowed_users'] as List?) ?? const []).join(', ');
      _discordWebhookCtrl.text =
          (bridges['discord_webhook_url'] ?? '').toString();
      _customWebhookCtrl.text =
          (bridges['custom_webhook_url'] ?? '').toString();

      final media = data['media'] is Map
          ? Map<String, dynamic>.from(data['media'] as Map)
          : const <String, dynamic>{};
      final ip = (media['image_provider'] ?? 'openai_compat').toString();
      _imageProvider = (ip == 'fal') ? 'fal' : 'openai_compat';
      _imageModelCtrl.text =
          (media['image_model'] ?? 'gpt-image-1').toString();
      _hasFalKey = media['has_fal_api_key'] == true;
      _falKeyMasked = (media['fal_api_key_masked'] ?? '').toString();
      _falKeyCtrl.clear();
      _ttsVoiceCtrl.text =
          (media['tts_voice'] ?? 'vi-VN-HoaiMyNeural').toString();

      final br = data['browser'] is Map
          ? Map<String, dynamic>.from(data['browser'] as Map)
          : const <String, dynamic>{};
      _cdpUrlCtrl.text = (br['cdp_url'] ?? '').toString();
      _cdpPortCtrl.text = (br['cdp_port'] ?? 9229).toString();
    });
  }

  void _applyExtensions(Map<String, dynamic> data) {
    setState(() {
      _skillsTotal = (data['skills_total'] as num?)?.toInt() ?? 0;
      _skillsCounts = (data['skills_counts'] is Map)
          ? Map<String, dynamic>.from(data['skills_counts'] as Map)
          : {};
      _skills = ((data['skills'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      _plugins = ((data['plugins'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      _memories = ((data['memories'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      _schedules = ((data['schedules'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      _soulCtrl.text = (data['soul_md'] ?? '').toString();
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
        'autonomy': {
          'mode': _autonomyMode,
          'auto_resolve_ambiguity': _autoResolveAmbiguity,
          'allow_tier2_without_ask': _allowTier2WithoutAsk,
          'hard_block_destructive': _hardBlockDestructive,
        },
        'providers': _providers,
        'mcp_servers': _mcpServers,
        'bridges': {
          'telegram_enabled': _tgEnabled,
          if (_tgTokenCtrl.text.trim().isNotEmpty)
            'telegram_bot_token': _tgTokenCtrl.text.trim(),
          'telegram_allowed_users': _tgAllowedCtrl.text
              .split(RegExp(r'[,\n]+'))
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList(),
          'discord_webhook_url': _discordWebhookCtrl.text.trim(),
          'custom_webhook_url': _customWebhookCtrl.text.trim(),
        },
        'media': {
          'image_provider': _imageProvider,
          'image_model': _imageModelCtrl.text.trim(),
          if (_falKeyCtrl.text.trim().isNotEmpty)
            'fal_api_key': _falKeyCtrl.text.trim(),
          'tts_voice': _ttsVoiceCtrl.text.trim(),
        },
        'browser': {
          'cdp_url': _cdpUrlCtrl.text.trim(),
          'cdp_port': int.tryParse(_cdpPortCtrl.text.trim()) ?? 9229,
        },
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
    final urlCtrl =
        TextEditingController(text: (existing?['url'] ?? '').toString());
    final hdrs = (existing?['headers'] as Map?) ?? const {};
    final headersCtrl = TextEditingController(
      text: hdrs.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
    );
    String transport = (existing?['transport'] ?? 'stdio').toString();
    if (transport != 'stdio' && transport != 'http') transport = 'stdio';
    bool enabled = existing?['enabled'] != false;

    final saved = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(existing == null ? 'Thêm MCP Server (stdio / HTTP)' : 'Sửa MCP Server'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tên dịch vụ MCP',
                      hintText: 'VD: Filesystem, Stitch, GitHub...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: transport,
                    decoration: const InputDecoration(
                      labelText: 'Giao thức kết nối',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'stdio', child: Text('Local stdio (npx / uvx / binary)')),
                      DropdownMenuItem(value: 'http', child: Text('Remote HTTP / Streamable SSE (URL)')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDlgState(() => transport = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  if (transport == 'stdio') ...[
                    TextField(
                      controller: cmdCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Lệnh chạy (command)',
                        hintText: 'VD: npx, uvx, python3...',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: argsCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tham số (args cách nhau bằng dấu cách)',
                        hintText: 'VD: -y @modelcontextprotocol/server-filesystem .',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ] else ...[
                    TextField(
                      controller: urlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'MCP Endpoint URL',
                        hintText: 'https://stitch.googleapis.com/mcp',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: headersCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Headers (mỗi dòng "Key: Value", VD Authorization)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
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
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                if (transport == 'stdio' && cmdCtrl.text.trim().isEmpty) return;
                if (transport == 'http' && urlCtrl.text.trim().isEmpty) return;
                final args = argsCtrl.text
                    .trim()
                    .split(RegExp(r'\s+'))
                    .where((s) => s.isNotEmpty)
                    .toList();
                final parsedHeaders = <String, String>{};
                for (final raw in headersCtrl.text.split('\n')) {
                  final idx = raw.indexOf(':');
                  if (idx > 0) {
                    final k = raw.substring(0, idx).trim();
                    final v = raw.substring(idx + 1).trim();
                    if (k.isNotEmpty) parsedHeaders[k] = v;
                  }
                }
                Navigator.of(ctx).pop({
                  'id': existing?['id'] ??
                      name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
                  'name': name,
                  'transport': transport,
                  'command': cmdCtrl.text.trim(),
                  'args': args,
                  'url': urlCtrl.text.trim(),
                  'headers': parsedHeaders,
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
    urlCtrl.dispose();
    headersCtrl.dispose();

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

  Future<void> _openCreateSkillDialog() async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tạo HQ Skill mới (SKILL.md)'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên Skill (slug, VD: deploy-flutter-ota)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Mô tả ngắn khi nào HQ Agent dùng Skill này',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyCtrl,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'Quy trình / Hướng dẫn chi tiết (Markdown)',
                    hintText: '# Bước 1...\n# Bước 2...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Lưu Skill'),
          ),
        ],
      ),
    );
    final name = nameCtrl.text.trim();
    final desc = descCtrl.text.trim();
    final body = bodyCtrl.text.trim();
    nameCtrl.dispose();
    descCtrl.dispose();
    bodyCtrl.dispose();
    if (ok != true || name.isEmpty || body.isEmpty || !mounted) return;
    try {
      final res = await widget.state.saveHqAgentSkill({
        'name': name,
        'description': desc,
        'content': body,
      });
      if (!mounted) return;
      if (res['extensions'] is Map) {
        _applyExtensions(Map<String, dynamic>.from(res['extensions'] as Map));
      }
      setState(() => _statusBanner = 'Đã lưu HQ Skill "$name".');
    } catch (e) {
      if (mounted) setState(() => _error = 'Lỗi tạo Skill: $e');
    }
  }

  Future<void> _openCreateMemoryDialog() async {
    final kCtrl = TextEditingController();
    final vCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm Ký ức dài hạn (Memory)'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: kCtrl,
                decoration: const InputDecoration(
                  labelText: 'Khóa (Key, VD: deploy.server_ip)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: vCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Nội dung cần HQ Agent ghi nhớ',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    final k = kCtrl.text.trim();
    final v = vCtrl.text.trim();
    kCtrl.dispose();
    vCtrl.dispose();
    if (ok != true || k.isEmpty || !mounted) return;
    try {
      final res = await widget.state.upsertHqAgentMemory(k, v);
      if (mounted && res['extensions'] is Map) {
        _applyExtensions(Map<String, dynamic>.from(res['extensions'] as Map));
        setState(() => _statusBanner = 'Đã ghi nhớ "$k".');
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Lỗi lưu Memory: $e');
    }
  }

  Future<void> _openCreatePluginDialog() async {
    final idCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final toolNameCtrl = TextEditingController(text: 'run');
    final cmdOrUrlCtrl = TextEditingController();
    String kind = 'command';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Tạo HQ Plugin mới'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: idCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Plugin ID (VD: system-check)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tên hiển thị',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Mô tả chức năng plugin',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: kind,
                    decoration: const InputDecoration(
                      labelText: 'Loại công cụ (Tool Kind)',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'command', child: Text('Lệnh / Script cục bộ (Shell/Python/Binary)')),
                      DropdownMenuItem(value: 'http', child: Text('Webhook / HTTP API (GET/POST)')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDlgState(() => kind = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: toolNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tên Tool trong Plugin (VD: check_disk)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: cmdOrUrlCtrl,
                    decoration: InputDecoration(
                      labelText: kind == 'command' ? 'Lệnh chạy (command)' : 'Endpoint URL',
                      hintText: kind == 'command' ? 'VD: python3' : 'https://api.example.com/hook',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Tạo Plugin'),
            ),
          ],
        ),
      ),
    );
    final pid = idCtrl.text.trim();
    final pname = nameCtrl.text.trim();
    final pdesc = descCtrl.text.trim();
    final tname = toolNameCtrl.text.trim();
    final target = cmdOrUrlCtrl.text.trim();
    idCtrl.dispose();
    nameCtrl.dispose();
    descCtrl.dispose();
    toolNameCtrl.dispose();
    cmdOrUrlCtrl.dispose();
    if (ok != true || pid.isEmpty || target.isEmpty || !mounted) return;
    try {
      final toolSpec = kind == 'command'
          ? {
              'name': tname.isEmpty ? 'run' : tname,
              'description': pdesc,
              'kind': 'command',
              'command': target,
              'args': [],
              'parameters': {'type': 'object', 'properties': {}},
            }
          : {
              'name': tname.isEmpty ? 'call' : tname,
              'description': pdesc,
              'kind': 'http',
              'url': target,
              'method': 'POST',
              'parameters': {'type': 'object', 'properties': {}},
            };
      final res = await widget.state.saveHqAgentPlugin({
        'id': pid,
        'name': pname.isEmpty ? pid : pname,
        'description': pdesc,
        'enabled': true,
        'tools': [toolSpec],
      });
      if (mounted && res['extensions'] is Map) {
        _applyExtensions(Map<String, dynamic>.from(res['extensions'] as Map));
        setState(() => _statusBanner = 'Đã tạo & kích hoạt HQ Plugin "$pid".');
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Lỗi tạo Plugin: $e');
    }
  }

  Future<void> _openCreateScheduleDialog() async {
    final nameCtrl = TextEditingController();
    final promptCtrl = TextEditingController();
    final intervalCtrl = TextEditingController(text: '3600');
    bool oneShot = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Tạo Lịch chạy tự động (Cron / Timer)'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên tác vụ định kỳ',
                    hintText: 'VD: Kiểm tra sức khỏe server mỗi giờ',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: promptCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Lệnh giao cho HQ Agent tự thực thi',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: intervalCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Chu kỳ lặp (giây, tối thiểu 60 — VD: 3600 = 1 giờ)',
                    border: OutlineInputBorder(),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Chỉ chạy 1 lần rồi tự tắt'),
                  value: oneShot,
                  onChanged: (v) => setDlgState(() => oneShot = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Lưu Lịch'),
            ),
          ],
        ),
      ),
    );
    final name = nameCtrl.text.trim();
    final prompt = promptCtrl.text.trim();
    final interval = int.tryParse(intervalCtrl.text.trim()) ?? 3600;
    nameCtrl.dispose();
    promptCtrl.dispose();
    intervalCtrl.dispose();
    if (ok != true || prompt.isEmpty || !mounted) return;
    try {
      final res = await widget.state.saveHqAgentSchedule({
        'name': name.isEmpty ? 'HQ Task' : name,
        'prompt': prompt,
        'interval_secs': interval,
        'one_shot': oneShot,
        'enabled': true,
      });
      if (mounted && res['extensions'] is Map) {
        _applyExtensions(Map<String, dynamic>.from(res['extensions'] as Map));
        setState(() => _statusBanner = 'Đã thêm lịch chạy tự động.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Lỗi tạo lịch chạy: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = T3Colors.surface(context);
    final border = T3Colors.border(context);

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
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
                            'HQ Agent v3.0 Studio (Rust + Python)',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: T3Colors.ink(context),
                            ),
                          ),
                          Text(
                            _binaryInstalled
                                ? 'Sẵn sàng · $_skillsTotal skills · ${_plugins.length} plugins · ${_schedules.length} lịch chạy'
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
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(child: Text('Custom API', overflow: TextOverflow.ellipsis)),
                        selected: _tab == 0,
                        onSelected: (_) => setState(() => _tab = 0),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(child: Text('Skills & Tự học', overflow: TextOverflow.ellipsis)),
                        selected: _tab == 1,
                        onSelected: (_) => setState(() => _tab = 1),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(child: Text('Plugins & Cron', overflow: TextOverflow.ellipsis)),
                        selected: _tab == 2,
                        onSelected: (_) => setState(() => _tab = 2),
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
                        : (_tab == 1
                            ? _buildSkillsAndLearningTab(scrollCtrl)
                            : _buildPluginsAndCronTab(scrollCtrl)),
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

  Widget _buildSkillsAndLearningTab(ScrollController scrollCtrl) {
    final q = _skillSearch.trim().toLowerCase();
    final visibleSkills = q.isEmpty
        ? _skills.take(40).toList()
        : _skills
            .where((s) =>
                (s['name'] ?? '').toString().toLowerCase().contains(q) ||
                (s['description'] ?? '').toString().toLowerCase().contains(q))
            .take(40)
            .toList();

    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
      children: [
        // SOUL.md Self-Learning Identity
        Row(
          children: [
            Expanded(
              child: Text(
                'SOUL.md (Bản sắc & Quy tắc tự học)',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
            FilledButton.tonal(
              onPressed: () async {
                try {
                  final res = await widget.state.saveHqAgentSoul(_soulCtrl.text);
                  if (mounted && res['extensions'] is Map) {
                    _applyExtensions(Map<String, dynamic>.from(res['extensions'] as Map));
                    setState(() => _statusBanner = 'Đã lưu SOUL.md (áp dụng ngay cho mọi phiên mới).');
                  }
                } catch (e) {
                  if (mounted) setState(() => _error = 'Lỗi lưu SOUL.md: $e');
                }
              },
              child: const Text('Lưu SOUL.md'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _soulCtrl,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'Nhập phong cách làm việc, quy tắc riêng hoặc bài học HQ Agent cần luôn ghi nhớ…',
            border: OutlineInputBorder(),
          ),
        ),
        const Divider(height: 26),

        // Long-term SQLite Memory
        Row(
          children: [
            Expanded(
              child: Text(
                'Bộ nhớ dài hạn (${_memories.length} mục)',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: _openCreateMemoryDialog,
              icon: const Icon(CupertinoIcons.add, size: 15),
              label: const Text('Thêm Memory'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_memories.isEmpty)
          Text(
            'HQ Agent sẽ tự ghi nhớ kiến thức mới vào đây qua công cụ memory_write.',
            style: TextStyle(fontSize: 12.5, color: T3Colors.inkSecondary(context)),
          ),
        for (final mem in _memories.take(15))
          Card(
            margin: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              dense: true,
              title: Text((mem['key'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text((mem['value'] ?? '').toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                icon: Icon(CupertinoIcons.trash, size: 17, color: T3Colors.redOf(context)),
                onPressed: () async {
                  final res = await widget.state.deleteHqAgentMemory((mem['key'] ?? '').toString());
                  if (mounted && res['extensions'] is Map) {
                    _applyExtensions(Map<String, dynamic>.from(res['extensions'] as Map));
                  }
                },
              ),
            ),
          ),

        const Divider(height: 26),

        // Unified Skills Catalog
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Kho Skill hợp nhất ($_skillsTotal skills)',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: T3Colors.ink(context),
                    ),
                  ),
                  Text(
                    'HQ: ${_skillsCounts['hq'] ?? 0} · Agents: ${_skillsCounts['agents'] ?? 0} · Hermes: ${_skillsCounts['hermes'] ?? 0}',
                    style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context)),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: _openCreateSkillDialog,
              icon: const Icon(CupertinoIcons.add, size: 15),
              label: const Text('Tạo Skill'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: _auditing
                  ? null
                  : () async {
                      setState(() {
                        _auditing = true;
                        _auditSummary = null;
                      });
                      try {
                        final res = await widget.state.auditHqAgentSecurity();
                        if (!mounted) return;
                        final lvl = (res['risk_level'] ?? 'safe').toString();
                        final cnt = ((res['findings'] as List?) ?? const []).length;
                        setState(() {
                          _auditSummary =
                              'Security Guard: $lvl · Đã quét ${res['skills_audited'] ?? 0} skill & ${res['plugins_audited'] ?? 0} plugin ($cnt cảnh báo)';
                        });
                      } catch (e) {
                        if (mounted) {
                          setState(() => _auditSummary = 'Lỗi quét bảo mật: $e');
                        }
                      } finally {
                        if (mounted) setState(() => _auditing = false);
                      }
                    },
              icon: const Icon(CupertinoIcons.shield_lefthalf_fill, size: 14),
              label: const Text('Quét bảo mật'),
            ),
          ],
        ),
        if (_auditSummary != null) ...[
          const SizedBox(height: 6),
          Text(
            _auditSummary!,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: T3Colors.greenOf(context),
            ),
          ),
        ],
        const SizedBox(height: 8),
        CupertinoSearchTextField(
          placeholder: 'Tìm nhanh trong $_skillsTotal skills…',
          onChanged: (v) => setState(() => _skillSearch = v),
        ),
        const SizedBox(height: 8),
        for (final sk in visibleSkills)
          Card(
            margin: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              dense: true,
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      (sk['name'] ?? sk['slug'] ?? '').toString(),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: widget.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      (sk['source'] ?? '').toString(),
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: widget.accent),
                    ),
                  ),
                ],
              ),
              subtitle: Text(
                (sk['description'] ?? '').toString(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: sk['editable'] == true
                  ? IconButton(
                      icon: Icon(CupertinoIcons.trash, size: 17, color: T3Colors.redOf(context)),
                      onPressed: () async {
                        final res = await widget.state.deleteHqAgentSkill((sk['slug'] ?? '').toString());
                        if (mounted && res['extensions'] is Map) {
                          _applyExtensions(Map<String, dynamic>.from(res['extensions'] as Map));
                        }
                      },
                    )
                  : null,
            ),
          ),
      ],
    );
  }

  Widget _buildPluginsAndCronTab(ScrollController scrollCtrl) {
    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
      children: [
        // Dynamic Plugins
        Row(
          children: [
            Expanded(
              child: Text(
                'HQ Plugins động (${_plugins.length})',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: _openCreatePluginDialog,
              icon: const Icon(CupertinoIcons.add, size: 15),
              label: const Text('Tạo Plugin'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_plugins.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: T3Colors.sidebar(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T3Colors.border(context)),
            ),
            child: Text(
              'Bạn có thể tạo plugin thủ công tại đây hoặc yêu cầu trực tiếp trong chat: "Tạo plugin kiểm tra..." để HQ Agent tự viết và nạp nóng dùng ngay.',
              style: TextStyle(fontSize: 12.5, color: T3Colors.inkSecondary(context)),
            ),
          ),
        for (final plug in _plugins)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text((plug['name'] ?? plug['id'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                '${plug['description'] ?? ''} · ${((plug['tools'] as List?) ?? const []).length} tools',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: plug['enabled'] != false,
                    onChanged: (v) async {
                      final updated = Map<String, dynamic>.from(plug)..['enabled'] = v;
                      final res = await widget.state.saveHqAgentPlugin(updated);
                      if (mounted && res['extensions'] is Map) {
                        _applyExtensions(Map<String, dynamic>.from(res['extensions'] as Map));
                      }
                    },
                  ),
                  IconButton(
                    icon: Icon(CupertinoIcons.trash, size: 18, color: T3Colors.redOf(context)),
                    onPressed: () async {
                      final res = await widget.state.deleteHqAgentPlugin((plug['id'] ?? '').toString());
                      if (mounted && res['extensions'] is Map) {
                        _applyExtensions(Map<String, dynamic>.from(res['extensions'] as Map));
                      }
                    },
                  ),
                ],
              ),
            ),
          ),

        const Divider(height: 26),

        // MCP Servers (stdio & HTTP/SSE)
        Row(
          children: [
            Expanded(
              child: Text(
                'MCP Servers (stdio & HTTP/SSE)',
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
        for (int i = 0; i < _mcpServers.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(
                '${_mcpServers[i]['name'] ?? _mcpServers[i]['id'] ?? ''} (${_mcpServers[i]['transport'] ?? 'stdio'})',
              ),
              subtitle: Text(
                (_mcpServers[i]['transport'] == 'http')
                    ? (_mcpServers[i]['url'] ?? '').toString()
                    : '${_mcpServers[i]['command'] ?? ''} ${((_mcpServers[i]['args'] as List?) ?? const []).join(' ')}',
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
                    icon: Icon(CupertinoIcons.trash, size: 18, color: T3Colors.redOf(context)),
                    onPressed: () {
                      setState(() => _mcpServers.removeAt(i));
                      _save();
                    },
                  ),
                ],
              ),
            ),
          ),

        const Divider(height: 26),

        // Background Cron Schedules
        Row(
          children: [
            Expanded(
              child: Text(
                'Lịch chạy tự động 24/7 (${_schedules.length})',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: T3Colors.ink(context),
                ),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: _openCreateScheduleDialog,
              icon: const Icon(CupertinoIcons.clock, size: 15),
              label: const Text('Thêm Lịch'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final job in _schedules)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text((job['name'] ?? job['id'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                'Mỗi ${job['interval_secs']}s · ${job['prompt'] ?? ''}\nTrạng thái: ${job['last_status'] ?? 'pending'}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: job['enabled'] == true,
                    onChanged: (v) async {
                      final res = await widget.state.saveHqAgentSchedule({'id': job['id'], 'enabled': v});
                      if (mounted && res['extensions'] is Map) {
                        _applyExtensions(Map<String, dynamic>.from(res['extensions'] as Map));
                      }
                    },
                  ),
                  IconButton(
                    icon: Icon(CupertinoIcons.trash, size: 18, color: T3Colors.redOf(context)),
                    onPressed: () async {
                      final res = await widget.state.deleteHqAgentSchedule((job['id'] ?? '').toString());
                      if (mounted && res['extensions'] is Map) {
                        _applyExtensions(Map<String, dynamic>.from(res['extensions'] as Map));
                      }
                    },
                  ),
                ],
              ),
            ),
          ),

        const Divider(height: 26),

        // Chat Bridges (Telegram, Discord, Webhook)
        Text(
          'Cầu nối Chat 24/7 (Telegram · Discord · Webhook)',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: T3Colors.ink(context),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Bật Telegram Bot chạy ngầm (cô lập lỗi, không làm chết Agent)'),
          value: _tgEnabled,
          onChanged: (v) => setState(() => _tgEnabled = v),
        ),
        TextField(
          controller: _tgTokenCtrl,
          obscureText: true,
          decoration: InputDecoration(
            labelText: _hasTgToken
                ? 'Telegram Bot Token (đang lưu: $_tgTokenMasked — để trống để giữ nguyên)'
                : 'Telegram Bot Token (@BotFather)',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _tgAllowedCtrl,
          decoration: const InputDecoration(
            labelText: 'Telegram Allowed User IDs / Usernames (cách nhau dấu phẩy)',
            hintText: 'VD: 123456789, hoangquoc',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _discordWebhookCtrl,
          decoration: const InputDecoration(
            labelText: 'Discord Webhook URL (tùy chọn)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _customWebhookCtrl,
          decoration: const InputDecoration(
            labelText: 'Custom Webhook URL (tùy chọn)',
            border: OutlineInputBorder(),
          ),
        ),

        const Divider(height: 26),

        // Media, Image Gen & Browser CDP
        Text(
          'Media (Sinh Ảnh AI · TTS) & Trình duyệt Chrome CDP',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: T3Colors.ink(context),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _imageProvider,
                decoration: const InputDecoration(
                  labelText: 'Nhà cung cấp Ảnh AI',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'openai_compat', child: Text('OpenAI-Compat / Custom API')),
                  DropdownMenuItem(value: 'fal', child: Text('fal.ai (Flux / Imagen)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _imageProvider = v);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _imageModelCtrl,
                decoration: const InputDecoration(
                  labelText: 'Model tạo ảnh',
                  hintText: 'gpt-image-1 / fal-ai/flux/schnell',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _falKeyCtrl,
          obscureText: true,
          decoration: InputDecoration(
            labelText: _hasFalKey
                ? 'fal.ai API Key (đang lưu: $_falKeyMasked — để trống giữ nguyên)'
                : 'fal.ai API Key (tùy chọn)',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _ttsVoiceCtrl,
                decoration: const InputDecoration(
                  labelText: 'Giọng TTS miễn phí (edge_tts)',
                  hintText: 'vi-VN-HoaiMyNeural',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 110,
              child: TextField(
                controller: _cdpPortCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'CDP Port',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _cdpUrlCtrl,
          decoration: const InputDecoration(
            labelText: 'Chrome/BrowserOS CDP URL (để trống = tự chạy Chrome headless)',
            hintText: 'http://127.0.0.1:9222',
            border: OutlineInputBorder(),
          ),
        ),

        const Divider(height: 26),

        // Agent Behavior
        Text(
          'Hành vi lõi HQ Agent',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: T3Colors.ink(context),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _systemPromptCtrl,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'System Prompt',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _maxTurnsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Max Turns',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _temperatureCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Temp',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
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
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Tự động nạp AGENTS.md & 480+ Skills cục bộ'),
          value: _loadSkills,
          onChanged: (v) => setState(() => _loadSkills = v),
        ),
        const SizedBox(height: 12),
        Text(
          'Chế độ Tự chủ theo Logic (v6.0)',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: T3Colors.ink(context),
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _autonomyMode,
          decoration: const InputDecoration(
            labelText: 'Autonomy Mode',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(
              value: 'autonomous',
              child: Text('Autonomous — Tự chạy Tier 0–2, không hỏi vặt'),
            ),
            DropdownMenuItem(
              value: 'guarded',
              child: Text('Guarded — Tự chạy trong workspace, hỏi tác động ngoài'),
            ),
            DropdownMenuItem(
              value: 'manual',
              child: Text('Manual — Hỏi xác nhận trước khi sửa/chạy lệnh'),
            ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _autonomyMode = v);
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Tự quyết logic khi yêu cầu mơ hồ (không dừng hỏi)'),
          subtitle: const Text(
            'Theo convention repo, chọn phương án an toàn & đảo ngược được.',
          ),
          value: _autoResolveAmbiguity,
          onChanged: (v) => setState(() => _autoResolveAmbiguity = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Cho phép tự chạy tác vụ Tier 2 (có ghi nhật ký)'),
          subtitle: const Text(
            'Cài package, git commit, chỉnh ngoài workspace khi ở chế độ Autonomous.',
          ),
          value: _allowTier2WithoutAsk,
          onChanged: (v) => setState(() => _allowTier2WithoutAsk = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Chặn cứng lệnh phá hủy Tier 3 (bắt buộc an toàn)'),
          subtitle: const Text(
            'Khóa rm -rf /, mkfs, curl | sh, force-push main, DROP TABLE, đọc secret.',
          ),
          value: _hardBlockDestructive,
          onChanged: (v) => setState(() => _hardBlockDestructive = v),
        ),
        if (_binaryPath.isNotEmpty)
          Text(
            'Binary: $_binaryPath',
            style: TextStyle(fontSize: 11.5, color: T3Colors.inkMuted(context)),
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
