import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'machine_picker_sheet.dart';
import 't3_theme.dart';

/// Focused modal sheet for renaming a saved host or online Relay machine.
/// Follows Apple HIG (`sheets.md`, `text-fields.md`, `accessibility.md`).
Future<void> showRenameHostSheet(
  BuildContext context, {
  required String currentName,
  String originalName = '',
  String osLabel = '',
  String identifier = '',
  bool canReset = false,
  required Future<void> Function(String newName) onSave,
  Future<void> Function()? onReset,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: T3Colors.surface(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) => _RenameHostSheetBody(
      currentName: currentName,
      originalName: originalName,
      osLabel: osLabel,
      identifier: identifier,
      canReset: canReset,
      onSave: onSave,
      onReset: onReset,
    ),
  );
}

class _RenameHostSheetBody extends StatefulWidget {
  const _RenameHostSheetBody({
    required this.currentName,
    required this.originalName,
    required this.osLabel,
    required this.identifier,
    required this.canReset,
    required this.onSave,
    required this.onReset,
  });

  final String currentName;
  final String originalName;
  final String osLabel;
  final String identifier;
  final bool canReset;
  final Future<void> Function(String newName) onSave;
  final Future<void> Function()? onReset;

  @override
  State<_RenameHostSheetBody> createState() => _RenameHostSheetBodyState();
}

class _RenameHostSheetBodyState extends State<_RenameHostSheetBody> {
  static const int _maxLength = 50;

  late final TextEditingController _nameCtrl;
  bool _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.currentName);
    _nameCtrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _nameCtrl.text.length,
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final trimmed = _nameCtrl.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = 'Nhập tên hiển thị cho máy này.');
      return;
    }
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      HapticFeedback.selectionClick();
      await widget.onSave(trimmed);
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reset() async {
    final cb = widget.onReset;
    if (cb == null) return;
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      HapticFeedback.selectionClick();
      await cb();
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final accent = T3Colors.accent(context);
    final onAccent = T3Colors.onAccent(context);
    final hasText = _nameCtrl.text.trim().isNotEmpty;
    final showReset = widget.canReset &&
        widget.onReset != null &&
        widget.originalName.trim().isNotEmpty;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, bottomInset + 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    child: Text(
                      'Hủy',
                      style: TextStyle(
                        fontSize: 15.5,
                        color: T3Colors.inkSecondary(context),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Đổi tên máy',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: T3Colors.ink(context),
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: (_saving || !hasText) ? null : _submit,
                    child: Text(
                      _saving ? 'Đang lưu…' : 'Lưu',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: hasText ? accent : T3Colors.inkMuted(context),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                autofocus: true,
                maxLength: _maxLength,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                onChanged: (_) {
                  setState(() {
                    if (_errorText != null) _errorText = null;
                  });
                },
                onSubmitted: (_) => _submit(),
                style: TextStyle(
                  fontSize: 16,
                  color: T3Colors.ink(context),
                ),
                decoration: InputDecoration(
                  labelText: 'Tên hiển thị trên app',
                  hintText: 'Ví dụ: PC Văn phòng, Mac mini Nhà, Ubuntu Lab…',
                  errorText: _errorText,
                  counterStyle: TextStyle(
                    fontSize: 12,
                    color: T3Colors.inkMuted(context),
                    fontFeatures: T3Colors.tabularDigits,
                  ),
                  filled: true,
                  fillColor: T3Colors.elevated(context),
                  prefixIcon: Icon(
                    iconForAgentOs(widget.osLabel),
                    size: 18,
                    color: T3Colors.inkMuted(context),
                  ),
                  suffixIcon: _nameCtrl.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Xóa tên hiện tại',
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          icon: Icon(
                            CupertinoIcons.clear_circled_solid,
                            size: 18,
                            color: T3Colors.inkMuted(context),
                          ),
                          onPressed: () {
                            _nameCtrl.clear();
                            setState(() => _errorText = null);
                          },
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: accent.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ),
              if (widget.originalName.isNotEmpty ||
                  widget.identifier.isNotEmpty ||
                  widget.osLabel.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: T3Colors.elevated(context),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.originalName.isNotEmpty)
                        Text(
                          'Tên gốc hệ thống: ${widget.originalName}'
                          '${widget.osLabel.isNotEmpty ? ' · ${widget.osLabel}' : ''}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: T3Colors.inkSecondary(context),
                          ),
                        ),
                      if (widget.identifier.isNotEmpty) ...[
                        if (widget.originalName.isNotEmpty)
                          const SizedBox(height: 3),
                        Text(
                          widget.identifier,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: T3Colors.inkMuted(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: onAccent,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: (_saving || !hasText) ? null : _submit,
                child: Text(
                  _saving ? 'Đang lưu…' : 'Lưu tên máy',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (showReset) ...[
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    foregroundColor: T3Colors.inkSecondary(context),
                  ),
                  onPressed: _saving ? null : _reset,
                  child: Text('Khôi phục tên gốc (${widget.originalName})'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
