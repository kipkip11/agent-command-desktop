import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/agent_state.dart';
import '../widgets/t3_theme.dart';

/// HQ AI Studio — Central Second Brain Control Center.
/// Connects all 4 agents (Antigravity, HQ Agent, Hermes, DeepSeek Harness)
/// and synced fleet devices (macOS Hub, Windows, Ubuntu) in one Obsidian-compatible wiki.
class StudioSecondBrainView extends StatefulWidget {
  const StudioSecondBrainView({super.key, required this.state});

  final AgentState state;

  @override
  State<StudioSecondBrainView> createState() => _StudioSecondBrainViewState();
}

class _StudioSecondBrainViewState extends State<StudioSecondBrainView> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;

  bool _loading = false;
  bool _actionBusy = false;
  String? _statusMsg;
  bool _statusIsError = false;

  String _scope = '';
  bool _showMatrix = false;
  Map<String, dynamic> _status = const {};
  Map<String, dynamic>? _lintResult;
  List<Map<String, dynamic>> _notes = const [];
  String? _selectedPath;
  Map<String, dynamic>? _selectedNote;
  bool _noteLoading = false;

  static const List<({String id, String label})> _scopes = [
    (id: '', label: 'Tất cả'),
    (id: 'projects', label: 'Dự án'),
    (id: 'devices', label: 'Thiết bị'),
    (id: 'agents', label: 'Agents'),
    (id: 'runbooks', label: 'Runbooks'),
    (id: 'concepts', label: 'Concepts'),
    (id: 'raw', label: 'Raw'),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_refreshAll());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _setStatus(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMsg = msg;
      _statusIsError = isError;
    });
  }

  Future<void> _refreshAll() async {
    if (_loading) return;
    setState(() => _loading = true);
    final c = widget.state.client;
    try {
      final q = _searchCtrl.text.trim();
      final results = await Future.wait([
        c.fetchSecondBrainStatus(),
        q.isEmpty
            ? c.fetchSecondBrainNotes(kind: _scope)
            : c.searchSecondBrain(q, scope: _scope),
      ]);
      if (!mounted) return;
      final st = results[0] as Map<String, dynamic>;
      final list = results[1] as List<Map<String, dynamic>>;
      setState(() {
        _status = st;
        _notes = list;
        _statusMsg = null;
        _statusIsError = false;
      });
      if (_selectedPath == null && list.isNotEmpty) {
        final firstPath = (list.first['path'] ?? '').toString();
        if (firstPath.isNotEmpty) {
          unawaited(_openNote(firstPath));
        }
      }
    } catch (e) {
      _setStatus(
        'Chưa đọc được Second Brain (nếu vừa cập nhật Gateway, hãy restart Gateway một lần): $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _runSearch() async {
    final c = widget.state.client;
    final q = _searchCtrl.text.trim();
    setState(() => _loading = true);
    try {
      final list = q.isEmpty
          ? await c.fetchSecondBrainNotes(kind: _scope)
          : await c.searchSecondBrain(q, scope: _scope);
      if (!mounted) return;
      setState(() {
        _notes = list;
        _statusMsg = q.isEmpty
            ? null
            : 'Tìm thấy ${list.length} kết quả cho "$q"';
        _statusIsError = false;
      });
    } catch (e) {
      _setStatus('Lỗi tìm kiếm Second Brain: $e', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 260), () {
      unawaited(_runSearch());
    });
  }

  Future<void> _openNote(String path) async {
    setState(() {
      _selectedPath = path;
      _noteLoading = true;
      _showMatrix = false;
    });
    try {
      final note = await widget.state.client.fetchSecondBrainNote(path);
      if (!mounted || _selectedPath != path) return;
      setState(() => _selectedNote = note);
    } catch (e) {
      if (!mounted) return;
      _setStatus('Không mở được ghi chú $path: $e', isError: true);
    } finally {
      if (mounted) setState(() => _noteLoading = false);
    }
  }

  Future<void> _syncNow() async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final res = await widget.state.client.syncSecondBrainNow();
      final written = res['pages_written'] ?? res['pushed'] ?? 0;
      _setStatus('Đã đồng bộ & biên dịch Second Brain ($written cập nhật).');
      await _refreshAll();
      if (_selectedPath != null) {
        unawaited(_openNote(_selectedPath!));
      }
    } catch (e) {
      _setStatus('Lỗi đồng bộ/biên dịch: $e', isError: true);
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _runLint() async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final res = await widget.state.client.lintSecondBrain();
      if (!mounted) return;
      final orphans = (res['orphans'] as List?)?.length ?? 0;
      final broken = (res['broken_links'] as List?)?.length ?? 0;
      final stubs = (res['stubs'] as List?)?.length ?? 0;
      setState(() => _lintResult = res);
      _setStatus(
        'Lint xong: $orphans trang mồ côi · $broken link hỏng · $stubs trang ngắn.',
        isError: broken > 0,
      );
    } catch (e) {
      _setStatus('Lỗi lint Vault: $e', isError: true);
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _syncMcp() async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      await widget.state.client.syncSecondBrainMcp();
      _setStatus('Đã đồng bộ MCP hq-second-brain cho cả 4 agent.');
    } catch (e) {
      _setStatus('Lỗi đồng bộ MCP: $e', isError: true);
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _showGithubSyncDialog() async {
    final c = widget.state.client;
    Map<String, dynamic> statusPayload = const {};
    try {
      statusPayload = await c.fetchSecondBrainGithubStatus();
    } catch (e) {
      _setStatus('Không đọc được cấu hình GitHub Second Brain: $e', isError: true);
      return;
    }
    if (!mounted) return;

    final cfg = (statusPayload['config'] as Map?)?.cast<String, dynamic>() ?? const {};
    final gitSt = (statusPayload['status'] as Map?)?.cast<String, dynamic>() ?? const {};

    final repoCtrl = TextEditingController(text: (cfg['repo'] ?? '').toString());
    final branchCtrl = TextEditingController(
      text: ((cfg['branch'] ?? 'main').toString().trim().isEmpty
          ? 'main'
          : (cfg['branch'] ?? 'main').toString()),
    );
    final tokenCtrl = TextEditingController();
    var autoSync = cfg['auto_sync'] == true;
    var hasToken = cfg['has_token'] == true;
    var tokenMasked = (cfg['token_masked'] ?? '').toString();
    var busy = false;
    String? dlgMsg;
    var dlgErr = false;

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          Future<void> runAction(String mode) async {
            final repo = repoCtrl.text.trim();
            if (repo.isEmpty) {
              setDlg(() {
                dlgMsg = 'Vui lòng nhập GitHub Repo (ví dụ: owner/hq-second-brain).';
                dlgErr = true;
              });
              return;
            }
            setDlg(() {
              busy = true;
              dlgMsg = mode == 'save'
                  ? 'Đang lưu cấu hình lên tài khoản…'
                  : 'Đang đồng bộ Second Brain với GitHub…';
              dlgErr = false;
            });
            try {
              final saved = await c.saveSecondBrainGithubConfig(
                repo: repo,
                branch: branchCtrl.text.trim().isEmpty ? 'main' : branchCtrl.text.trim(),
                token: tokenCtrl.text.trim().isNotEmpty ? tokenCtrl.text.trim() : null,
                autoSync: autoSync,
              );
              final newCfg = (saved['config'] as Map?)?.cast<String, dynamic>() ?? const {};
              hasToken = newCfg['has_token'] == true;
              tokenMasked = (newCfg['token_masked'] ?? '').toString();
              tokenCtrl.clear();
              if (mode == 'save') {
                setDlg(() {
                  dlgMsg = 'Đã lưu cấu hình GitHub chung cho toàn bộ máy trong tài khoản.';
                  dlgErr = false;
                });
                return;
              }
              final syncRes = await c.syncSecondBrainGithub(
                mode: mode,
                repo: repo,
                branch: branchCtrl.text.trim().isEmpty ? 'main' : branchCtrl.text.trim(),
              );
              final res = (syncRes['result'] as Map?)?.cast<String, dynamic>() ?? const {};
              final pulled = res['pulled'] == true ? 'kéo về OK' : 'không có thay đổi mới';
              final pushed = res['pushed'] == true ? 'đã đẩy lên GitHub' : 'không có thay đổi cần đẩy';
              setDlg(() {
                dlgMsg = 'Hoàn tất ($mode): $pulled · $pushed.';
                dlgErr = false;
              });
              unawaited(_refreshAll());
            } catch (e) {
              setDlg(() {
                dlgMsg = '$e';
                dlgErr = true;
              });
            } finally {
              setDlg(() => busy = false);
            }
          }

          final lastAt = (gitSt['last_sync_at'] ?? '').toString();
          final lastSt = (gitSt['last_sync_status'] ?? '').toString();
          final lastErr = (gitSt['last_sync_error'] ?? '').toString();

          return AlertDialog(
            backgroundColor: T3Colors.surface(ctx),
            title: Text(
              'Đồng bộ Second Brain lên GitHub (Theo tài khoản)',
              style: TextStyle(color: T3Colors.ink(ctx), fontSize: 16, fontWeight: FontWeight.w700),
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Mọi máy đăng nhập chung tài khoản HQ AI Studio sẽ dùng chung GitHub Repo này để chia sẻ tri thức Markdown (tự động loại trừ file .db & lọc API key/secret).',
                      style: TextStyle(fontSize: 12.5, color: T3Colors.inkSecondary(ctx)),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: repoCtrl,
                      decoration: const InputDecoration(
                        labelText: 'GitHub Repository (owner/repo hoặc URL)',
                        hintText: 'Ví dụ: kipkip11/hq-second-brain',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: branchCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Branch',
                              hintText: 'main',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: tokenCtrl,
                            obscureText: true,
                            decoration: InputDecoration(
                              labelText: hasToken
                                  ? 'GitHub PAT mới (đang lưu: $tokenMasked)'
                                  : 'GitHub PAT (repo private)',
                              hintText: hasToken ? 'Để trống nếu giữ token cũ' : 'ghp_...',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Tự động đồng bộ nền (mỗi 5 phút)', style: TextStyle(fontSize: 13.5)),
                      value: autoSync,
                      onChanged: busy ? null : (v) => setDlg(() => autoSync = v),
                    ),
                    if (lastAt.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Lần sync gần nhất: $lastAt ($lastSt)${lastErr.isNotEmpty ? ' — $lastErr' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          color: lastSt == 'error' ? T3Colors.redOf(ctx) : T3Colors.inkMuted(ctx),
                        ),
                      ),
                    ],
                    if (dlgMsg != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (dlgErr ? T3Colors.redOf(ctx) : T3Colors.greenOf(ctx))
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          dlgMsg!,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: dlgErr ? T3Colors.redOf(ctx) : T3Colors.greenOf(ctx),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(dlgCtx).pop(),
                child: const Text('Đóng'),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => runAction('save'),
                child: const Text('Lưu cấu hình'),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => runAction('pull'),
                child: const Text('Kéo về'),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => runAction('push'),
                child: const Text('Đẩy lên'),
              ),
              FilledButton(
                onPressed: busy ? null : () => runAction('sync'),
                child: busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Đồng bộ 2 chiều'),
              ),
            ],
          );
        },
      ),
    );
    repoCtrl.dispose();
    branchCtrl.dispose();
    tokenCtrl.dispose();
  }

  Future<void> _showCaptureDialog() async {
    final titleCtrl = TextEditingController();
    final projectCtrl = TextEditingController();
    final contentCtrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: T3Colors.surface(ctx),
        title: Text(
          'Capture vào Second Brain',
          style: TextStyle(color: T3Colors.ink(ctx), fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tiêu đề',
                  hintText: 'Ví dụ: Quy ước deploy serverdata',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: projectCtrl,
                decoration: const InputDecoration(
                  labelText: 'Dự án (tuỳ chọn)',
                  hintText: 'Ví dụ: hq_ai_studio',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: contentCtrl,
                minLines: 4,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Nội dung (tự động lọc API key / secret)',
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
            child: const Text('Lưu Raw'),
          ),
        ],
      ),
    );
    if (saved != true) return;
    final title = titleCtrl.text.trim();
    final content = contentCtrl.text.trim();
    if (title.isEmpty || content.isEmpty) {
      _setStatus('Cần nhập đủ tiêu đề và nội dung.', isError: true);
      return;
    }
    setState(() => _actionBusy = true);
    try {
      final res = await widget.state.client.captureSecondBrainRaw(
        title: title,
        content: content,
        project: projectCtrl.text.trim(),
      );
      final p = (res['path'] ?? '').toString();
      _setStatus('Đã lưu $p (redacted: ${res['redacted_count'] ?? 0}).');
      await _refreshAll();
      if (p.isNotEmpty) unawaited(_openNote(p));
    } catch (e) {
      _setStatus('Lỗi capture: $e', isError: true);
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final devices = (_status['devices'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const [];
    final agents = (_status['agents'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const [];
    final totalNotes = _status['total_notes'] ?? 0;
    final totalLinks = _status['total_links'] ?? 0;
    final totalSync = _status['total_sync_items'] ?? 0;
    final brokenLinks = _status['broken_links'] ?? 0;

    return ColoredBox(
      color: T3Colors.canvas(context),
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
            decoration: BoxDecoration(
              color: T3Colors.surface(context),
              border: Border(bottom: BorderSide(color: T3Colors.border(context))),
            ),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.book_fill,
                  size: 20,
                  color: T3Colors.accent(context),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Second Brain',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: T3Colors.ink(context),
                        ),
                      ),
                      Text(
                        '$totalNotes ghi chú · $totalLinks liên kết · $totalSync mục từ ${devices.length} thiết bị & ${agents.length} agent',
                        style: TextStyle(
                          fontSize: 12,
                          color: T3Colors.inkSecondary(context),
                          fontFeatures: T3Colors.tabularDigits,
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _showMatrix = !_showMatrix),
                  icon: Icon(
                    _showMatrix
                        ? CupertinoIcons.doc_text
                        : CupertinoIcons.device_laptop,
                    size: 15,
                  ),
                  label: Text(_showMatrix ? 'Xem ghi chú' : 'Thiết bị & Agent'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _actionBusy ? null : _showCaptureDialog,
                  icon: const Icon(CupertinoIcons.plus, size: 15),
                  label: const Text('Capture'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _actionBusy ? null : _runLint,
                  icon: const Icon(CupertinoIcons.checkmark_shield, size: 15),
                  label: Text(brokenLinks == 0 ? 'Lint' : 'Lint ($brokenLinks)'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _actionBusy ? null : _syncMcp,
                  icon: const Icon(CupertinoIcons.link, size: 15),
                  label: const Text('MCP 4 Agent'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _actionBusy ? null : _showGithubSyncDialog,
                  icon: const Icon(CupertinoIcons.cloud_upload, size: 15),
                  label: const Text('GitHub Sync'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _actionBusy ? null : _syncNow,
                  icon: _actionBusy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(CupertinoIcons.arrow_2_circlepath, size: 15),
                  label: const Text('Đồng bộ & Biên dịch'),
                ),
              ],
            ),
          ),

          if (_statusMsg != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              color: _statusIsError
                  ? Colors.red.withValues(alpha: 0.12)
                  : T3Colors.greenOf(context).withValues(alpha: 0.12),
              child: Text(
                _statusMsg!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: _statusIsError ? Colors.red.shade400 : T3Colors.greenOf(context),
                ),
              ),
            ),

          // Main split view
          Expanded(
            child: Row(
              children: [
                // Left pane: Search + Scope chips + Notes list
                SizedBox(
                  width: 340,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: T3Colors.sidebar(context),
                      border: Border(right: BorderSide(color: T3Colors.border(context))),
                    ),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: _onSearchChanged,
                            onSubmitted: (_) => unawaited(_runSearch()),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'Tìm tri thức (FTS5 + Vector)...',
                              prefixIcon: const Icon(CupertinoIcons.search, size: 16),
                              suffixIcon: _searchCtrl.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Xoá tìm kiếm',
                                      icon: const Icon(CupertinoIcons.xmark_circle_fill, size: 15),
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        unawaited(_runSearch());
                                      },
                                    ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 36,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            itemCount: _scopes.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 6),
                            itemBuilder: (ctx, i) {
                              final sc = _scopes[i];
                              final active = _scope == sc.id;
                              return ChoiceChip(
                                label: Text(sc.label, style: const TextStyle(fontSize: 11.5)),
                                selected: active,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) {
                                  setState(() => _scope = sc.id);
                                  unawaited(_runSearch());
                                },
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: _loading && _notes.isEmpty
                              ? const Center(child: CircularProgressIndicator())
                              : _notes.isEmpty
                                  ? Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(20),
                                        child: Text(
                                          'Chưa có ghi chú phù hợp.\nBấm "Đồng bộ & Biên dịch" hoặc "Capture".',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(color: T3Colors.inkMuted(context), fontSize: 12.5),
                                        ),
                                      ),
                                    )
                                  : ListView.separated(
                                      padding: const EdgeInsets.fromLTRB(10, 2, 10, 14),
                                      itemCount: _notes.length,
                                      separatorBuilder: (_, __) => const SizedBox(height: 4),
                                      itemBuilder: (ctx, i) {
                                        final n = _notes[i];
                                        final p = (n['path'] ?? '').toString();
                                        final title = (n['title'] ?? p).toString();
                                        final kind = (n['kind'] ?? '').toString();
                                        final snippet = (n['snippet'] ?? '').toString();
                                        final score = n['score'];
                                        final selected = !_showMatrix && _selectedPath == p;
                                        return Material(
                                          color: selected
                                              ? T3Colors.activePillBg(ctx)
                                              : Colors.transparent,
                                          borderRadius: BorderRadius.circular(10),
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(10),
                                            onTap: () => unawaited(_openNote(p)),
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          title,
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 13,
                                                            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                                                            color: selected
                                                                ? T3Colors.activePillFg(ctx)
                                                                : T3Colors.ink(ctx),
                                                          ),
                                                        ),
                                                      ),
                                                      if (score != null)
                                                        Text(
                                                          '$score',
                                                          style: TextStyle(
                                                            fontSize: 10.5,
                                                            color: T3Colors.inkMuted(ctx),
                                                            fontFeatures: T3Colors.tabularDigits,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    '$kind · $p',
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: T3Colors.inkMuted(ctx),
                                                    ),
                                                  ),
                                                  if (snippet.isNotEmpty) ...[
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      snippet,
                                                      maxLines: 2,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        color: T3Colors.inkSecondary(ctx),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Right pane: Matrix OR Note reader
                Expanded(
                  child: _showMatrix
                      ? _buildMatrixPane(context, devices, agents)
                      : _buildNotePane(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMatrixPane(
    BuildContext context,
    List<Map<String, dynamic>> devices,
    List<Map<String, dynamic>> agents,
  ) {
    final orphans = (_lintResult?['orphans'] as List?) ?? const [];
    final broken = (_lintResult?['broken_links'] as List?) ?? const [];
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Ma trận Thiết bị đã đồng bộ',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: T3Colors.ink(context)),
        ),
        const SizedBox(height: 10),
        if (devices.isEmpty)
          Text(
            'Chưa có thiết bị nào đồng bộ về Second Brain.',
            style: TextStyle(color: T3Colors.inkMuted(context)),
          )
        else
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: devices.map((d) {
              final mid = (d['machine_id'] ?? '').toString();
              final cnt = d['items_count'] ?? 0;
              final engs = (d['engines'] as List?)?.join(', ') ?? '';
              final last = (d['last_updated_at'] ?? '').toString();
              return Container(
                width: 280,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: T3Colors.surface(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: T3Colors.border(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(CupertinoIcons.device_laptop, size: 16, color: T3Colors.accent(context)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            mid,
                            style: TextStyle(fontWeight: FontWeight.w700, color: T3Colors.ink(context)),
                          ),
                        ),
                        Text(
                          '$cnt mục',
                          style: TextStyle(
                            fontSize: 12,
                            color: T3Colors.greenOf(context),
                            fontFeatures: T3Colors.tabularDigits,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text('Agent: ${engs.isEmpty ? "—" : engs}', style: TextStyle(fontSize: 12, color: T3Colors.inkSecondary(context))),
                    const SizedBox(height: 2),
                    Text(
                      'Cập nhật: ${last.length >= 19 ? last.substring(0, 19).replaceAll('T', ' ') : last}',
                      style: TextStyle(fontSize: 11.5, color: T3Colors.inkMuted(context)),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        const SizedBox(height: 24),
        Text(
          'Tri thức theo Agent',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: T3Colors.ink(context)),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: agents.map((a) {
            final label = (a['label'] ?? a['engine'] ?? '').toString();
            final cnt = a['items_count'] ?? 0;
            final devs = a['devices_count'] ?? 0;
            return Container(
              width: 240,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: T3Colors.surface(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: T3Colors.border(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: T3Colors.ink(context))),
                  const SizedBox(height: 6),
                  Text(
                    '$cnt mục · $devs thiết bị',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: T3Colors.inkSecondary(context),
                      fontFeatures: T3Colors.tabularDigits,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
        if (_lintResult != null) ...[
          const SizedBox(height: 24),
          Text(
            'Kết quả kiểm tra Vault (Lint)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: T3Colors.ink(context)),
          ),
          const SizedBox(height: 8),
          Text(
            'Trang mồ côi: ${orphans.length} · Link hỏng: ${broken.length}',
            style: TextStyle(color: T3Colors.inkSecondary(context), fontSize: 12.5),
          ),
        ],
      ],
    );
  }

  Widget _buildNotePane(BuildContext context) {
    if (_noteLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final note = _selectedNote;
    if (note == null) {
      return Center(
        child: Text(
          'Chọn một ghi chú bên trái để đọc nội dung và xem backlinks.',
          style: TextStyle(color: T3Colors.inkMuted(context)),
        ),
      );
    }
    final path = (note['path'] ?? '').toString();
    final title = (note['title'] ?? path).toString();
    final body = (note['body'] ?? note['content'] ?? '').toString();
    final outlinks = (note['outlinks'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const [];
    final backlinks = (note['backlinks'] as List?)?.map((e) => e.toString()).toList() ?? const [];

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
          decoration: BoxDecoration(
            color: T3Colors.surface(context),
            border: Border(bottom: BorderSide(color: T3Colors.border(context))),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: T3Colors.ink(context)),
                    ),
                    Text(
                      path,
                      style: TextStyle(fontSize: 11.5, color: T3Colors.inkMuted(context)),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Copy đường dẫn ghi chú',
                icon: const Icon(CupertinoIcons.doc_on_doc, size: 17),
                onPressed: () {
                  unawaited(Clipboard.setData(ClipboardData(text: path)));
                  _setStatus('Đã copy đường dẫn $path');
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  body,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.55,
                    color: T3Colors.ink(context),
                  ),
                ),
                if (outlinks.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Divider(color: T3Colors.border(context)),
                  const SizedBox(height: 10),
                  Text(
                    'Liên kết đi (Outlinks: ${outlinks.length})',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: T3Colors.inkSecondary(context)),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: outlinks.map((lk) {
                      final raw = (lk['raw'] ?? '').toString();
                      final resolved = (lk['resolved'] ?? '').toString();
                      return ActionChip(
                        avatar: Icon(
                          resolved.isNotEmpty ? CupertinoIcons.link : CupertinoIcons.exclamationmark_triangle,
                          size: 13,
                        ),
                        label: Text(raw, style: const TextStyle(fontSize: 11.5)),
                        onPressed: resolved.isEmpty ? null : () => unawaited(_openNote(resolved)),
                      );
                    }).toList(),
                  ),
                ],
                if (backlinks.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Được trỏ tới bởi (Backlinks: ${backlinks.length})',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: T3Colors.inkSecondary(context)),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: backlinks.map((src) {
                      return ActionChip(
                        avatar: const Icon(CupertinoIcons.arrow_turn_down_left, size: 13),
                        label: Text(src, style: const TextStyle(fontSize: 11.5)),
                        onPressed: () => unawaited(_openNote(src)),
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
