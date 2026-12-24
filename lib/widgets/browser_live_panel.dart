import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/agent_state.dart';
import 't3_theme.dart';

/// Embedded Live Browser & Agent Action View for the Right Studio Drawer (#6).
/// Streams real-time CDP `Page.startScreencast` frames from Chrome/BrowserOS driven by
/// HQ/Hermes/Harness, pauses automatically when closed (0% idle CPU), and supports
/// interactive Take-Over (click, scroll, type, navigate).
class BrowserLivePanel extends StatefulWidget {
  const BrowserLivePanel({
    super.key,
    required this.state,
  });

  final AgentState state;

  @override
  State<BrowserLivePanel> createState() => _BrowserLivePanelState();
}

class _BrowserLivePanelState extends State<BrowserLivePanel> {
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _typeCtrl = TextEditingController();

  WebSocket? _ws;
  StreamSubscription<dynamic>? _wsSub;
  Uint8List? _frameBytes;
  double _viewportW = 1280;
  double _viewportH = 820;

  bool _connected = false;
  bool _loading = false;
  bool _takeOverEnabled = true;
  String? _error;
  String? _activeTabId;
  List<Map<String, dynamic>> _tabs = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_refreshAndConnect());
  }

  @override
  void dispose() {
    _disconnectWs();
    _urlCtrl.dispose();
    _typeCtrl.dispose();
    super.dispose();
  }

  void _disconnectWs() {
    unawaited(_wsSub?.cancel());
    _wsSub = null;
    try {
      unawaited(_ws?.close());
    } catch (_) {}
    _ws = null;
  }

  Future<void> _refreshAndConnect({String? tabId}) async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final status = await widget.state.client.fetchBrowserStatus();
    if (!mounted) return;
    if (status == null) {
      setState(() {
        _loading = false;
        _connected = false;
        _error = 'Chưa kết nối được Gateway.';
      });
      return;
    }
    final isConn = status['connected'] == true;
    final rawTabs = ((status['tabs'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final activeId = tabId ?? status['active_tab_id']?.toString();
    final activeTab =
        rawTabs.where((t) => t['id']?.toString() == activeId).firstOrNull ??
            rawTabs.firstOrNull;
    if (activeTab != null && activeTab['url'] != null) {
      _urlCtrl.text = activeTab['url'].toString();
    }
    setState(() {
      _connected = isConn;
      _tabs = rawTabs;
      _activeTabId = activeTab?['id']?.toString();
      _loading = false;
    });
    if (isConn) {
      await _connectScreencast(tabId: _activeTabId);
    } else {
      _disconnectWs();
    }
  }

  Future<void> _connectScreencast({String? tabId}) async {
    _disconnectWs();
    final uri = widget.state.client.browserScreencastWsUri(tabId: tabId);
    if (uri == null) return;
    try {
      final ws = await WebSocket.connect(uri.toString())
          .timeout(const Duration(seconds: 6));
      if (!mounted) {
        unawaited(ws.close());
        return;
      }
      _ws = ws;
      _wsSub = ws.listen(
        (raw) {
          if (raw is! String || !mounted) return;
          try {
            final msg = jsonDecode(raw);
            if (msg is! Map<String, dynamic>) return;
            final type = msg['type']?.toString();
            if (type == 'frame') {
              final b64 = msg['data']?.toString();
              if (b64 != null && b64.isNotEmpty) {
                setState(() {
                  _frameBytes = base64Decode(b64);
                  _viewportW =
                      (msg['width'] as num?)?.toDouble() ?? _viewportW;
                  _viewportH =
                      (msg['height'] as num?)?.toDouble() ?? _viewportH;
                  _connected = true;
                  _error = null;
                });
              }
            } else if (type == 'navigated') {
              final u = msg['url']?.toString() ?? '';
              if (u.isNotEmpty && _urlCtrl.text != u) {
                _urlCtrl.text = u;
              }
            } else if (type == 'status') {
              final ok = msg['connected'] == true;
              setState(() {
                _connected = ok;
                if (!ok && msg['error'] != null) {
                  _error = msg['error'].toString();
                }
              });
            }
          } catch (_) {}
        },
        onDone: () {
          if (mounted) setState(() => _connected = false);
        },
        onError: (_) {
          if (mounted) setState(() => _connected = false);
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _connected = false;
          _error = 'Không mở được luồng CDP: $e';
        });
      }
    }
  }

  Future<void> _runNav(String action, {String? url, String? tabId}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await widget.state.client.navigateBrowser(
      action: action,
      url: url ?? _urlCtrl.text.trim(),
      tabId: tabId ?? _activeTabId,
    );
    if (!mounted) return;
    if (res == null) {
      setState(() {
        _loading = false;
        _error = 'Thao tác trình duyệt thất bại.';
      });
      return;
    }
    await _refreshAndConnect(tabId: res['active_tab_id']?.toString());
  }

  Future<void> _dispatchClick(Offset localPos, Size boxSize) async {
    if (!_takeOverEnabled || !_connected) return;
    final scale = _computeContainScale(boxSize);
    final imgW = _viewportW * scale;
    final imgH = _viewportH * scale;
    final offX = (boxSize.width - imgW) / 2.0;
    final offY = (boxSize.height - imgH) / 2.0;
    final rx = ((localPos.dx - offX) / scale).clamp(0.0, _viewportW);
    final ry = ((localPos.dy - offY) / scale).clamp(0.0, _viewportH);
    await widget.state.client.sendBrowserInput({
      'kind': 'click',
      'x': rx,
      'y': ry,
      if (_activeTabId != null) 'tab_id': _activeTabId,
    });
  }

  Future<void> _dispatchScroll(Offset localPos, Offset delta, Size boxSize) async {
    if (!_takeOverEnabled || !_connected) return;
    final scale = _computeContainScale(boxSize);
    final imgW = _viewportW * scale;
    final imgH = _viewportH * scale;
    final offX = (boxSize.width - imgW) / 2.0;
    final offY = (boxSize.height - imgH) / 2.0;
    final rx = ((localPos.dx - offX) / scale).clamp(0.0, _viewportW);
    final ry = ((localPos.dy - offY) / scale).clamp(0.0, _viewportH);
    await widget.state.client.sendBrowserInput({
      'kind': 'scroll',
      'x': rx,
      'y': ry,
      'delta_x': delta.dx,
      'delta_y': delta.dy,
      if (_activeTabId != null) 'tab_id': _activeTabId,
    });
  }

  double _computeContainScale(Size box) {
    if (_viewportW <= 0 || _viewportH <= 0) return 1.0;
    final sx = box.width / _viewportW;
    final sy = box.height / _viewportH;
    return sx < sy ? sx : sy;
  }

  Future<void> _sendTypedText() async {
    final txt = _typeCtrl.text;
    if (txt.isEmpty) return;
    _typeCtrl.clear();
    await widget.state.client.sendBrowserInput({
      'kind': 'type',
      'text': txt,
      if (_activeTabId != null) 'tab_id': _activeTabId,
    });
  }

  Future<void> _sendKey(String key) async {
    await widget.state.client.sendBrowserInput({
      'kind': 'key',
      'key': key,
      if (_activeTabId != null) 'tab_id': _activeTabId,
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = T3Colors.accent(context);
    final muted = T3Colors.inkMuted(context);

    return Column(
      children: [
        // Browser URL & Navigation Toolbar
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          child: Row(
            children: [
              _miniIconBtn(
                context,
                icon: CupertinoIcons.chevron_left,
                tooltip: 'Quay lại',
                onTap: _connected ? () => unawaited(_runNav('back')) : null,
              ),
              _miniIconBtn(
                context,
                icon: CupertinoIcons.chevron_right,
                tooltip: 'Tiến tới',
                onTap: _connected ? () => unawaited(_runNav('forward')) : null,
              ),
              _miniIconBtn(
                context,
                icon: CupertinoIcons.refresh,
                tooltip: 'Tải lại / Kết nối CDP',
                onTap: () => _connected
                    ? unawaited(_runNav('reload'))
                    : unawaited(_refreshAndConnect()),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: 30,
                  child: TextField(
                    controller: _urlCtrl,
                    onSubmitted: (v) => unawaited(_runNav('goto', url: v)),
                    style: TextStyle(fontSize: 12, color: T3Colors.ink(context)),
                    decoration: InputDecoration(
                      hintText: 'Nhập URL hoặc tìm kiếm…',
                      hintStyle: TextStyle(fontSize: 11.5, color: muted),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 0,
                      ),
                      filled: true,
                      fillColor: T3Colors.elevated(context),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _miniIconBtn(
                context,
                icon: CupertinoIcons.arrow_up_right_square,
                tooltip: 'Mở bằng trình duyệt hệ thống',
                onTap: _urlCtrl.text.trim().isNotEmpty
                    ? () {
                        final raw = _urlCtrl.text.trim();
                        final uri = Uri.tryParse(
                          raw.contains('://') ? raw : 'https://$raw',
                        );
                        if (uri != null) unawaited(launchUrl(uri));
                      }
                    : null,
              ),
            ],
          ),
        ),

        // Tab Strip + Take-Over Controls
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _connected
                      ? T3Colors.greenOf(context)
                      : T3Colors.inkMuted(context),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _tabs.length > 1
                    ? DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isDense: true,
                          isExpanded: true,
                          value: _tabs.any(
                                  (t) => t['id']?.toString() == _activeTabId)
                              ? _activeTabId
                              : _tabs.first['id']?.toString(),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: T3Colors.inkSecondary(context),
                          ),
                          items: _tabs
                              .map(
                                (t) => DropdownMenuItem<String>(
                                  value: t['id']?.toString(),
                                  child: Text(
                                    (t['title'] ?? t['url'] ?? 'Tab')
                                        .toString(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (id) {
                            if (id != null) {
                              unawaited(_runNav('activate_tab', tabId: id));
                            }
                          },
                        ),
                      )
                    : Text(
                        _connected
                            ? 'Agent Live CDP Stream'
                            : 'Chưa kết nối trình duyệt',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: T3Colors.inkSecondary(context),
                        ),
                      ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(7),
                onTap: () =>
                    setState(() => _takeOverEnabled = !_takeOverEnabled),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: _takeOverEnabled
                        ? accent.withValues(alpha: 0.14)
                        : T3Colors.elevated(context),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    _takeOverEnabled ? 'Take-Over: Bật' : 'Chỉ xem',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: _takeOverEnabled ? accent : muted,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _miniIconBtn(
                context,
                icon: CupertinoIcons.plus,
                tooltip: 'Mở tab mới',
                onTap: _connected
                    ? () => unawaited(
                          _runNav('new_tab', url: 'https://www.google.com'),
                        )
                    : null,
              ),
            ],
          ),
        ),

        Divider(height: 1, color: T3Colors.border(context)),

        // Main Browser Viewport
        Expanded(
          child: _connected && _frameBytes != null
              ? LayoutBuilder(
                  builder: (ctx, constraints) {
                    final boxSize = Size(
                      constraints.maxWidth,
                      constraints.maxHeight,
                    );
                    return Listener(
                      onPointerSignal: (event) {
                        if (event is PointerScrollEvent) {
                          unawaited(
                            _dispatchScroll(
                              event.localPosition,
                              event.scrollDelta,
                              boxSize,
                            ),
                          );
                        }
                      },
                      child: GestureDetector(
                        onTapUp: (d) =>
                            unawaited(_dispatchClick(d.localPosition, boxSize)),
                        child: Container(
                          color: Colors.black,
                          alignment: Alignment.center,
                          child: Image.memory(
                            _frameBytes!,
                            gaplessPlayback: true,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    );
                  },
                )
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.globe,
                          size: 36,
                          color: muted,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _loading
                              ? 'Đang kết nối trình duyệt…'
                              : 'Trình duyệt & Theo dõi Agent trực tiếp',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: T3Colors.ink(context),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _error ??
                              'Xem trực tiếp từng thao tác web của HQ / Hermes / Harness qua CDP hoặc tự lướt web & Take-Over ngay tại đây.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.icon(
                              onPressed: _loading
                                  ? null
                                  : () => unawaited(
                                        _runNav(
                                          'launch',
                                          url: _urlCtrl.text.trim().isNotEmpty
                                              ? _urlCtrl.text.trim()
                                              : 'https://www.google.com',
                                        ),
                                      ),
                              icon: const Icon(
                                CupertinoIcons.play_fill,
                                size: 13,
                              ),
                              label: const Text(
                                'Khởi chạy Trình duyệt',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: _loading
                                  ? null
                                  : () => unawaited(_refreshAndConnect()),
                              icon: const Icon(
                                CupertinoIcons.refresh,
                                size: 13,
                              ),
                              label: const Text(
                                'Bắt sóng Agent CDP',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
        ),

        // Quick Take-Over Keyboard Bar when connected
        if (_connected && _takeOverEnabled) ...[
          Divider(height: 1, color: T3Colors.border(context)),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 28,
                    child: TextField(
                      controller: _typeCtrl,
                      onSubmitted: (_) async {
                        await _sendTypedText();
                        await _sendKey('Enter');
                      },
                      style:
                          TextStyle(fontSize: 12, color: T3Colors.ink(context)),
                      decoration: InputDecoration(
                        hintText: 'Gõ chữ vào ô đang chọn trên web + Enter…',
                        hintStyle: TextStyle(fontSize: 11, color: muted),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                        filled: true,
                        fillColor: T3Colors.elevated(context),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(7),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                _miniIconBtn(
                  context,
                  icon: CupertinoIcons.return_icon,
                  tooltip: 'Gửi chữ & Enter',
                  onTap: () async {
                    await _sendTypedText();
                    await _sendKey('Enter');
                  },
                ),
                _miniIconBtn(
                  context,
                  icon: CupertinoIcons.delete_left,
                  tooltip: 'Backspace',
                  onTap: () => unawaited(_sendKey('Backspace')),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _miniIconBtn(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(
            icon,
            size: 14,
            color: onTap != null
                ? T3Colors.inkSecondary(context)
                : T3Colors.inkMuted(context).withValues(alpha: 0.45),
          ),
        ),
      ),
    );
  }
}
