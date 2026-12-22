import '../models/agent_models.dart';

/// Spoken decision parsed from user's voice response during an approval prompt.
enum VoiceApprovalIntent { approve, reject }

/// Cleans Markdown / code output for natural speech playback and parses voice intents.
class AgentSpeechFormatter {
  static final RegExp _fencedCodeRe = RegExp(r'```[\s\S]*?```');
  static final RegExp _mdLinkRe = RegExp(r'\[([^\]]+)\]\(([^)]+)\)');
  static final RegExp _rawUrlRe = RegExp(r'(?:https?|file)://\S+');
  static final RegExp _inlineCodeRe = RegExp(r'`([^`]+)`');
  static final RegExp _headingRe = RegExp(r'^\s{0,3}#{1,6}\s+', multiLine: true);
  static final RegExp _blockquoteRe = RegExp(r'^\s*>\s?', multiLine: true);
  static final RegExp _listBulletRe =
      RegExp(r'^\s*(?:[-*+]|\d+\.)\s+', multiLine: true);
  static final RegExp _tableDividerRe =
      RegExp(r'^\s*\|?(?:\s*:?-{2,}:?\s*\|)+\s*$', multiLine: true);
  static final RegExp _emphasisRe = RegExp(r'(\*\*|__|~~|\*)');
  static final RegExp _emojiRe = RegExp(
    r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}]',
    unicode: true,
  );
  static final RegExp _multiNewlineRe = RegExp(r'\n{2,}');
  static final RegExp _whitespaceRe = RegExp(r'[ \t]+');

  /// Converts an AI Agent Markdown response into concise, natural spoken text.
  static String toSpokenText(
    String raw, {
    String localeId = 'vi-VN',
    int maxChars = 650,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    final isEnglish = localeId.toLowerCase().startsWith('en');
    final hadCodeBlock = _fencedCodeRe.hasMatch(trimmed);

    var text = trimmed.replaceAll(_fencedCodeRe, '\n');
    text = text.replaceAll(_tableDividerRe, '\n');
    text = text.replaceAllMapped(_mdLinkRe, (m) => m.group(1) ?? '');
    text = text.replaceAll(_rawUrlRe, '');
    text = text.replaceAllMapped(_inlineCodeRe, (m) => m.group(1) ?? '');
    text = text.replaceAll(_headingRe, '');
    text = text.replaceAll(_blockquoteRe, '');
    text = text.replaceAll(_listBulletRe, '');
    text = text.replaceAll(_emphasisRe, '');
    text = text.replaceAll(_emojiRe, '');
    text = text.replaceAll('|', ', ');
    text = text.replaceAll(_multiNewlineRe, '. ');
    text = text.replaceAll('\n', '. ');
    text = text.replaceAll(_whitespaceRe, ' ');
    text = text.replaceAll(RegExp(r'\s*\.\s*\.+'), '. ');
    text = text.replaceAll(RegExp(r'([!?])\s*\.'), r'$1');
    text = text.trim();

    if (text.isEmpty && hadCodeBlock) {
      return isEnglish
          ? 'I have prepared the code details on screen for you.'
          : 'Tôi đã chuẩn bị phần mã nguồn chi tiết trên màn hình.';
    }

    if (hadCodeBlock && text.length < maxChars - 80) {
      final suffix = isEnglish
          ? ' Code details are shown on screen.'
          : ' Phần mã nguồn chi tiết đang hiển thị trên màn hình.';
      if (!text.endsWith('.') && !text.endsWith('!') && !text.endsWith('?')) {
        text = '$text.';
      }
      text = '$text$suffix';
    }

    if (text.length <= maxChars) return text;

    // Truncate cleanly near a sentence or word boundary.
    final slice = text.substring(0, maxChars);
    final lastSentenceEnd = slice.lastIndexOf(RegExp(r'[.!?]\s'));
    final cut = lastSentenceEnd > maxChars * 0.55
        ? slice.substring(0, lastSentenceEnd + 1)
        : (slice.lastIndexOf(' ') > maxChars * 0.5
            ? slice.substring(0, slice.lastIndexOf(' '))
            : slice);

    final moreNote = isEnglish
        ? ' See full details on screen.'
        : ' Xem thêm chi tiết trên màn hình.';
    final cleanCut = cut.trimRight();
    final punct = cleanCut.endsWith('.') ||
            cleanCut.endsWith('!') ||
            cleanCut.endsWith('?')
        ? ''
        : '.';
    return '$cleanCut$punct$moreNote';
  }

  /// Builds a concise spoken question when the AI Agent requires user approval.
  static String formatApprovalPrompt(
    AgentPendingApproval approval, {
    String localeId = 'vi-VN',
  }) {
    final isEnglish = localeId.toLowerCase().startsWith('en');
    final title = approval.title.trim().isNotEmpty
        ? approval.title.trim()
        : (approval.command.trim().isNotEmpty
            ? approval.command.trim()
            : (isEnglish ? 'this action' : 'thao tác này'));
    if (isEnglish) {
      return 'I need your approval for $title. Say approve to continue, or reject to cancel.';
    }
    return 'Tôi cần bạn xác nhận thao tác $title. Hãy nói đồng ý để tiếp tục, hoặc từ chối để hủy.';
  }

  /// Parses clear Vietnamese or English spoken approval decisions.
  /// Checks rejection phrases first so "không đồng ý" maps to [VoiceApprovalIntent.reject].
  static VoiceApprovalIntent? parseVoiceApprovalIntent(String transcript) {
    final normalized = transcript
        .toLowerCase()
        .replaceAll(RegExp(r'[.,!?;:()"\x27]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normalized.isEmpty) return null;

    const rejectPhrases = <String>[
      'không đồng ý',
      'khong dong y',
      'không duyệt',
      'khong duyet',
      'không cho',
      'khong cho',
      'từ chối',
      'tu choi',
      'hủy bỏ',
      'huy bo',
      'hủy đi',
      'huy di',
      'hủy',
      'huy',
      'dừng lại',
      'dung lai',
      'thôi bỏ',
      'thoi bo',
      'reject',
      'deny',
      'decline',
      'cancel',
      'do not',
      "don't",
    ];
    for (final phrase in rejectPhrases) {
      if (_containsPhrase(normalized, phrase)) {
        return VoiceApprovalIntent.reject;
      }
    }
    if (normalized == 'không' ||
        normalized == 'khong' ||
        normalized == 'thôi' ||
        normalized == 'no' ||
        normalized == 'stop') {
      return VoiceApprovalIntent.reject;
    }

    const approvePhrases = <String>[
      'đồng ý',
      'dong y',
      'duyệt đi',
      'duyet di',
      'duyệt',
      'duyet',
      'chấp nhận',
      'chap nhan',
      'cho phép',
      'cho phep',
      'tiếp tục',
      'tiep tuc',
      'làm đi',
      'lam di',
      'triển khai',
      'trien khai',
      'được rồi',
      'duoc roi',
      'approve',
      'allow',
      'confirm',
      'accept',
      'go ahead',
      'proceed',
      'okay',
      'ok',
      'yes',
    ];
    for (final phrase in approvePhrases) {
      if (_containsPhrase(normalized, phrase)) {
        return VoiceApprovalIntent.approve;
      }
    }
    return null;
  }

  static bool _containsPhrase(String haystack, String phrase) {
    if (haystack == phrase) return true;
    return haystack.startsWith('$phrase ') ||
        haystack.endsWith(' $phrase') ||
        haystack.contains(' $phrase ');
  }
}
