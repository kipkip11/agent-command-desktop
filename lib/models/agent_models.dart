import 'dart:convert';

enum AgentEngineId {
  hq('hq', 'HQ Agent', 'Rust Native · Custom API'),
  antigravity('antigravity', 'Antigravity IDE', 'ACP v1 + IDE LS'),
  hermes('hermes', 'Hermes Agent', 'REST + SSE Runs'),
  harness('harness', 'DeepSeek Harness', 'ACP v1 (dsh)'),
  muse('muse', 'Muse AI', 'ACP v1 (muse)');

  const AgentEngineId(this.value, this.displayName, this.defaultSubtitle);

  final String value;
  final String displayName;
  final String defaultSubtitle;

  String get shortLabel => switch (this) {
        AgentEngineId.hq => 'HQ Agent',
        AgentEngineId.antigravity => 'Antigravity',
        AgentEngineId.hermes => 'Hermes',
        AgentEngineId.harness => 'Harness',
        AgentEngineId.muse => 'Muse AI',
      };

  static AgentEngineId fromWire(String? raw) {
    for (final item in AgentEngineId.values) {
      if (item.value == raw) return item;
    }
    return AgentEngineId.antigravity;
  }
}

class AgentModelOption {
  const AgentModelOption({
    required this.id,
    required this.name,
    this.group,
    this.description,
  });

  final String id;
  final String name;
  final String? group;
  final String? description;

  factory AgentModelOption.fromJson(Map<String, dynamic> json) {
    return AgentModelOption(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? json['id'] ?? '').toString(),
      group: json['group']?.toString(),
      description: json['description']?.toString(),
    );
  }
}

class AgentProfileOption {
  const AgentProfileOption({required this.id, required this.name});

  final String id;
  final String name;

  factory AgentProfileOption.fromJson(Map<String, dynamic> json) {
    return AgentProfileOption(
      id: (json['id'] ?? 'default').toString(),
      name: (json['name'] ?? json['id'] ?? 'default').toString(),
    );
  }
}

class AntigravityProfileInfo {
  const AntigravityProfileInfo({
    required this.id,
    required this.name,
    this.email,
    this.tier,
    required this.signedIn,
    required this.isActive,
    required this.isDefault,
  });

  final String id;
  final String name;
  final String? email;
  final String? tier;
  final bool signedIn;
  final bool isActive;
  final bool isDefault;

  factory AntigravityProfileInfo.fromJson(Map<String, dynamic> json) {
    final rawEmail = json['email']?.toString().trim();
    final rawTier = json['tier']?.toString().trim();
    return AntigravityProfileInfo(
      id: (json['id'] ?? 'default').toString(),
      name: (json['name'] ?? json['id'] ?? 'Tài khoản').toString(),
      email: (rawEmail != null && rawEmail.isNotEmpty) ? rawEmail : null,
      tier: (rawTier != null && rawTier.isNotEmpty) ? rawTier : null,
      signedIn: json['signed_in'] == true,
      isActive: json['is_active'] == true,
      isDefault: json['is_default'] == true,
    );
  }
}

class AntigravityLoginFlow {
  const AntigravityLoginFlow({
    required this.flowId,
    required this.profileId,
    required this.authorizationUrl,
    this.message = '',
    this.expiresAt,
  });

  final String flowId;
  final String profileId;
  final String authorizationUrl;
  final String message;
  final String? expiresAt;

  factory AntigravityLoginFlow.fromJson(Map<String, dynamic> json) {
    return AntigravityLoginFlow(
      flowId: (json['flow_id'] ?? '').toString(),
      profileId: (json['profile_id'] ?? 'default').toString(),
      authorizationUrl: (json['authorization_url'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      expiresAt: json['expires_at']?.toString(),
    );
  }
}

class AgentEngineStatus {
  const AgentEngineStatus({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.available,
    required this.protocol,
    required this.details,
    this.accountEmail,
    this.accountTier,
    required this.profiles,
    required this.models,
  });

  final AgentEngineId id;
  final String name;
  final String subtitle;
  final bool available;
  final String protocol;
  final String details;
  final String? accountEmail;
  final String? accountTier;
  final List<AgentProfileOption> profiles;
  final List<AgentModelOption> models;

  factory AgentEngineStatus.fromJson(Map<String, dynamic> json) {
    final profilesRaw = (json['profiles'] as List?) ?? const [];
    final modelsRaw = (json['models'] as List?) ?? const [];
    return AgentEngineStatus(
      id: AgentEngineId.fromWire(json['id']?.toString()),
      name: (json['name'] ?? '').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      available: json['available'] == true,
      protocol: (json['protocol'] ?? '').toString(),
      details: (json['details'] ?? '').toString(),
      accountEmail: json['account_email']?.toString(),
      accountTier: json['account_tier']?.toString(),
      profiles: profilesRaw
          .whereType<Map<String, dynamic>>()
          .map(AgentProfileOption.fromJson)
          .toList(),
      models: modelsRaw
          .whereType<Map<String, dynamic>>()
          .map(AgentModelOption.fromJson)
          .toList(),
    );
  }

  AgentEngineStatus copyWith({
    List<AgentModelOption>? models,
    String? accountEmail,
    String? accountTier,
  }) {
    return AgentEngineStatus(
      id: id,
      name: name,
      subtitle: subtitle,
      available: available,
      protocol: protocol,
      details: details,
      accountEmail: accountEmail ?? this.accountEmail,
      accountTier: accountTier ?? this.accountTier,
      profiles: profiles,
      models: models ?? this.models,
    );
  }
}

class AgentQuotaBucket {
  const AgentQuotaBucket({
    required this.id,
    required this.name,
    required this.window,
    this.remainingFraction,
    this.resetTime,
    this.description = '',
  });

  final String id;
  final String name;
  final String window;
  final double? remainingFraction;
  final String? resetTime;
  final String description;

  double? get remainingPercent =>
      remainingFraction == null ? null : (remainingFraction!.clamp(0.0, 1.0) * 100.0);

  factory AgentQuotaBucket.fromJson(Map<String, dynamic> json) {
    final fracRaw = json['remaining_fraction'];
    return AgentQuotaBucket(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      window: (json['window'] ?? '').toString(),
      remainingFraction: fracRaw is num ? fracRaw.toDouble() : null,
      resetTime: json['reset_time']?.toString(),
      description: (json['description'] ?? '').toString(),
    );
  }
}

class AgentQuotaGroup {
  const AgentQuotaGroup({
    required this.name,
    this.description = '',
    required this.buckets,
  });

  final String name;
  final String description;
  final List<AgentQuotaBucket> buckets;

  factory AgentQuotaGroup.fromJson(Map<String, dynamic> json) {
    final rawBuckets = (json['buckets'] as List?) ?? const [];
    return AgentQuotaGroup(
      name: (json['name'] ?? 'Quota').toString(),
      description: (json['description'] ?? '').toString(),
      buckets: rawBuckets
          .whereType<Map<String, dynamic>>()
          .map(AgentQuotaBucket.fromJson)
          .toList(),
    );
  }
}

class AgentEngineQuota {
  const AgentEngineQuota({
    required this.engine,
    required this.available,
    this.accountEmail,
    this.accountTier,
    this.groups = const [],
    this.tokenUsage = const {},
    this.updatedAt,
    this.error,
  });

  final AgentEngineId engine;
  final bool available;
  final String? accountEmail;
  final String? accountTier;
  final List<AgentQuotaGroup> groups;
  final Map<String, dynamic> tokenUsage;
  final String? updatedAt;
  final String? error;

  factory AgentEngineQuota.fromJson(Map<String, dynamic> json) {
    final rawGroups = (json['groups'] as List?) ?? const [];
    return AgentEngineQuota(
      engine: AgentEngineId.fromWire(json['engine']?.toString()),
      available: json['available'] == true,
      accountEmail: json['account_email']?.toString(),
      accountTier: json['account_tier']?.toString(),
      groups: rawGroups
          .whereType<Map<String, dynamic>>()
          .map(AgentQuotaGroup.fromJson)
          .toList(),
      tokenUsage: (json['token_usage'] as Map<String, dynamic>?) ?? const {},
      updatedAt: json['updated_at']?.toString(),
      error: json['error']?.toString(),
    );
  }

  /// Lowest remaining percentage across 5h/weekly windows for the selected model pool (defaults to Gemini).
  double? lowestPercentForModel(String? modelId) {
    if (groups.isEmpty) return null;
    final lower = (modelId ?? '').toLowerCase();
    final isClaude = lower.contains('claude') || lower.contains('gpt');
    final filtered = groups.where((g) {
      final gn = g.name.toLowerCase();
      return isClaude ? (gn.contains('claude') || gn.contains('gpt')) : gn.contains('gemini');
    }).toList();
    final Iterable<AgentQuotaGroup> matching = filtered.isNotEmpty ? filtered : groups;
    double? minPct;
    for (final g in matching) {
      for (final b in g.buckets) {
        final pct = b.remainingPercent;
        if (pct == null) continue;
        if (minPct == null || pct < minPct) minPct = pct;
      }
    }
    return minPct;
  }
}

class AgentBootstrapPayload {
  const AgentBootstrapPayload({
    this.host,
    this.approvalMode,
    required this.engines,
    required this.workspaces,
    required this.approvals,
    required this.sessions,
    required this.relayMachines,
    required this.quotas,
    this.antigravityProfiles,
    this.activeAntigravityProfileId,
  });

  final AgentHostInfo? host;
  final String? approvalMode;
  final List<AgentEngineStatus> engines;
  final List<AgentWorkspaceInfo> workspaces;
  final List<AgentPendingApproval> approvals;
  final List<AgentSessionSummary> sessions;
  final List<AgentRelayMachine> relayMachines;
  final List<AgentEngineQuota> quotas;
  final List<AntigravityProfileInfo>? antigravityProfiles;
  final String? activeAntigravityProfileId;

  factory AgentBootstrapPayload.fromJson(Map<String, dynamic> json) {
    final hostObj = json['host'] is Map<String, dynamic>
        ? AgentHostInfo.fromJson(json['host'] as Map<String, dynamic>)
        : null;
    final rawMode = (json['approval_mode'] ?? hostObj?.approvalMode)?.toString();
    final agyProfMap = json['antigravity_profiles'];
    List<AntigravityProfileInfo>? agyProfiles;
    String? agyActiveId;
    if (agyProfMap is Map<String, dynamic>) {
      agyActiveId = agyProfMap['active_profile_id']?.toString();
      agyProfiles = ((agyProfMap['profiles'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AntigravityProfileInfo.fromJson)
          .toList();
    }
    return AgentBootstrapPayload(
      host: hostObj,
      approvalMode: (rawMode != null && rawMode.isNotEmpty) ? rawMode : null,
      engines: ((json['engines'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AgentEngineStatus.fromJson)
          .toList(),
      workspaces: ((json['workspaces'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AgentWorkspaceInfo.fromJson)
          .toList(),
      approvals: ((json['approvals'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AgentPendingApproval.fromJson)
          .toList(),
      sessions: ((json['sessions'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AgentSessionSummary.fromJson)
          .toList(),
      relayMachines: ((json['machines'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AgentRelayMachine.fromJson)
          .toList(),
      quotas: ((json['quotas'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AgentEngineQuota.fromJson)
          .toList(),
      antigravityProfiles: agyProfiles,
      activeAntigravityProfileId: agyActiveId,
    );
  }
}

class AgentWorkspaceInfo {
  const AgentWorkspaceInfo({
    required this.name,
    required this.path,
    required this.hasGit,
    required this.kind,
  });

  final String name;
  final String path;
  final bool hasGit;
  final String kind;

  factory AgentWorkspaceInfo.fromJson(Map<String, dynamic> json) {
    return AgentWorkspaceInfo(
      name: (json['name'] ?? '').toString(),
      path: (json['path'] ?? '').toString(),
      hasGit: json['has_git'] == true,
      kind: (json['kind'] ?? 'folder').toString(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AgentWorkspaceInfo && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

class AgentSessionSummary {
  const AgentSessionSummary({
    required this.sessionId,
    required this.engine,
    required this.title,
    required this.cwd,
    this.profile,
    this.model,
    required this.status,
    this.updatedAt,
    this.activeRunId,
    this.lastMessagePreview,
  });

  final String sessionId;
  final AgentEngineId engine;
  final String title;
  final String cwd;
  final String? profile;
  final String? model;
  final String status;
  final String? updatedAt;
  final String? activeRunId;
  final String? lastMessagePreview;

  String get projectKey => cwd.trim().isEmpty ? '__general__' : cwd.trim();

  String get projectLabel {
    final trimmed = cwd.trim();
    if (trimmed.isEmpty) return 'Phiên chung (Không gắn thư mục)';
    final normalized = trimmed.replaceAll('\\', '/');
    final parts = normalized.split('/').where((p) => p.isNotEmpty).toList();
    return parts.isEmpty ? trimmed : parts.last;
  }

  AgentSessionSummary copyWith({
    String? title,
    String? cwd,
    String? status,
    String? updatedAt,
    String? lastMessagePreview,
    String? model,
  }) {
    return AgentSessionSummary(
      sessionId: sessionId,
      engine: engine,
      title: title ?? this.title,
      cwd: cwd ?? this.cwd,
      profile: profile,
      model: model ?? this.model,
      status: status ?? this.status,
      updatedAt: updatedAt ?? this.updatedAt,
      activeRunId: activeRunId,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
    );
  }

  Map<String, dynamic> toJson() => {
        'session_id': sessionId,
        'engine': engine.value,
        'title': title,
        'cwd': cwd,
        'profile': profile,
        'model': model,
        'status': status,
        'updated_at': updatedAt,
        'active_run_id': activeRunId,
        'last_message_preview': lastMessagePreview,
      };

  factory AgentSessionSummary.fromJson(Map<String, dynamic> json) {
    return AgentSessionSummary(
      sessionId: (json['session_id'] ?? '').toString(),
      engine: AgentEngineId.fromWire(json['engine']?.toString()),
      title: (json['title'] ?? 'Session').toString(),
      cwd: (json['cwd'] ?? '').toString(),
      profile: json['profile']?.toString(),
      model: json['model']?.toString(),
      status: (json['status'] ?? 'idle').toString(),
      updatedAt: json['updated_at']?.toString(),
      activeRunId: json['active_run_id']?.toString(),
      lastMessagePreview: json['last_message_preview']?.toString(),
    );
  }
}

class AgentGitFile {
  const AgentGitFile({required this.status, required this.path});

  final String status;
  final String path;

  factory AgentGitFile.fromJson(Map<String, dynamic> json) {
    return AgentGitFile(
      status: (json['status'] ?? '?').toString(),
      path: (json['path'] ?? '').toString(),
    );
  }
}

class AgentGitStatus {
  const AgentGitStatus({
    required this.isGit,
    required this.branch,
    required this.changedCount,
    required this.files,
  });

  final bool isGit;
  final String branch;
  final int changedCount;
  final List<AgentGitFile> files;

  factory AgentGitStatus.fromJson(Map<String, dynamic> json) {
    final rawFiles = (json['files'] as List?) ?? const [];
    return AgentGitStatus(
      isGit: json['is_git'] == true,
      branch: (json['branch'] ?? '').toString(),
      changedCount: (json['changed_count'] as num?)?.toInt() ?? 0,
      files: rawFiles
          .whereType<Map<String, dynamic>>()
          .map(AgentGitFile.fromJson)
          .toList(),
    );
  }
}

class AgentProjectGroup {
  const AgentProjectGroup({
    required this.projectKey,
    required this.projectName,
    required this.cwd,
    required this.sessions,
  });

  final String projectKey;
  final String projectName;
  final String cwd;
  final List<AgentSessionSummary> sessions;
}

class AgentPendingApproval {
  const AgentPendingApproval({
    required this.requestId,
    required this.sessionId,
    required this.engine,
    required this.title,
    required this.command,
    required this.description,
    required this.choices,
    this.createdAt,
  });

  final String requestId;
  final String sessionId;
  final AgentEngineId engine;
  final String title;
  final String command;
  final String description;
  final List<String> choices;
  final String? createdAt;

  factory AgentPendingApproval.fromJson(Map<String, dynamic> json) {
    final rawChoices = (json['choices'] as List?) ?? const ['once', 'deny'];
    return AgentPendingApproval(
      requestId: (json['request_id'] ?? '').toString(),
      sessionId: (json['session_id'] ?? '').toString(),
      engine: AgentEngineId.fromWire(json['engine']?.toString()),
      title: (json['title'] ?? 'Yêu cầu xác nhận').toString(),
      command: (json['command'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      choices: rawChoices.map((e) => e.toString()).toList(),
      createdAt: json['created_at']?.toString(),
    );
  }
}

class AgentStreamEvent {
  const AgentStreamEvent({
    required this.seq,
    required this.eventId,
    required this.sessionId,
    required this.engine,
    required this.type,
    required this.timestamp,
    required this.data,
  });

  final int seq;
  final String eventId;
  final String sessionId;
  final AgentEngineId engine;
  final String type;
  final String timestamp;
  final Map<String, dynamic> data;

  factory AgentStreamEvent.fromJson(Map<String, dynamic> json) {
    return AgentStreamEvent(
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      eventId: (json['event_id'] ?? '').toString(),
      sessionId: (json['session_id'] ?? '').toString(),
      engine: AgentEngineId.fromWire(json['engine']?.toString()),
      type: (json['type'] ?? '').toString(),
      timestamp: (json['timestamp'] ?? '').toString(),
      data: (json['data'] as Map<String, dynamic>?) ?? const {},
    );
  }
}

enum AgentTimelineRole {
  user,
  assistant,
  tool,
  system;

  static AgentTimelineRole fromWire(String? raw) {
    for (final r in AgentTimelineRole.values) {
      if (r.name == raw) return r;
    }
    return AgentTimelineRole.assistant;
  }
}

class AgentAttachment {
  const AgentAttachment({
    required this.attachmentId,
    required this.filename,
    required this.path,
    this.mimeType = 'application/octet-stream',
    this.sizeBytes = 0,
    this.isImage = false,
    this.localPath,
    this.url = '',
  });

  final String attachmentId;
  final String filename;
  final String path;
  final String mimeType;
  final int sizeBytes;
  final bool isImage;
  final String? localPath;
  final String url;

  Map<String, dynamic> toJson() => {
        'attachment_id': attachmentId,
        'filename': filename,
        'path': path,
        'mime_type': mimeType,
        'size_bytes': sizeBytes,
        'is_image': isImage,
        if (localPath != null) 'local_path': localPath,
        if (url.isNotEmpty) 'url': url,
      };

  factory AgentAttachment.fromJson(Map<String, dynamic> json, {String? localPathOverride}) {
    return AgentAttachment(
      attachmentId: (json['attachment_id'] ?? '').toString(),
      filename: (json['filename'] ?? 'file').toString(),
      path: (json['path'] ?? '').toString(),
      mimeType: (json['mime_type'] ?? 'application/octet-stream').toString(),
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      isImage: json['is_image'] == true,
      localPath: localPathOverride ?? json['local_path']?.toString(),
      url: (json['url'] ?? '').toString(),
    );
  }
}

class AgentPendingAttachment {
  const AgentPendingAttachment({
    required this.id,
    required this.filename,
    required this.localPath,
    required this.sizeBytes,
    required this.isImage,
  });

  final String id;
  final String filename;
  final String localPath;
  final int sizeBytes;
  final bool isImage;
}

class AgentTurnMetrics {
  const AgentTurnMetrics({
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cacheReadTokens = 0,
    this.reasoningTokens = 0,
    this.totalTokens = 0,
    this.contextWindowTokens = 128000,
    this.ttftMs = 0,
    this.durationMs = 0,
    this.tokensPerSec = 0.0,
    this.estimated = false,
    this.live = false,
  });

  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int reasoningTokens;
  final int totalTokens;
  final int contextWindowTokens;
  final int ttftMs;
  final int durationMs;
  final double tokensPerSec;
  final bool estimated;
  final bool live;

  factory AgentTurnMetrics.fromJson(Map<String, dynamic> json) {
    return AgentTurnMetrics(
      inputTokens: (json['input_tokens'] as num?)?.toInt() ?? 0,
      outputTokens: (json['output_tokens'] as num?)?.toInt() ?? 0,
      cacheReadTokens: (json['cache_read_tokens'] as num?)?.toInt() ?? 0,
      reasoningTokens: (json['reasoning_tokens'] as num?)?.toInt() ?? 0,
      totalTokens: (json['total_tokens'] as num?)?.toInt() ?? 0,
      contextWindowTokens: (json['context_window_tokens'] as num?)?.toInt() ?? 128000,
      ttftMs: (json['ttft_ms'] as num?)?.toInt() ?? 0,
      durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
      tokensPerSec: (json['tokens_per_sec'] as num?)?.toDouble() ?? 0.0,
      estimated: json['estimated'] == true,
      live: json['live'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'input_tokens': inputTokens,
        'output_tokens': outputTokens,
        'cache_read_tokens': cacheReadTokens,
        'reasoning_tokens': reasoningTokens,
        'total_tokens': totalTokens,
        'context_window_tokens': contextWindowTokens,
        'ttft_ms': ttftMs,
        'duration_ms': durationMs,
        'tokens_per_sec': tokensPerSec,
        'estimated': estimated,
      };
}

class AgentSessionTelemetry {
  const AgentSessionTelemetry({
    this.sessionId = '',
    this.engine = '',
    this.model = '',
    this.contextWindowTokens = 128000,
    this.contextUsedTokens = 0,
    this.contextRemainingTokens = 128000,
    this.contextUsedFraction = 0.0,
    this.totalInputTokens = 0,
    this.totalOutputTokens = 0,
    this.totalCacheReadTokens = 0,
    this.turnsCount = 0,
    this.sessionAvgTps = 0.0,
    this.systemAvgTps = 0.0,
    this.lastTurn,
  });

  final String sessionId;
  final String engine;
  final String model;
  final int contextWindowTokens;
  final int contextUsedTokens;
  final int contextRemainingTokens;
  final double contextUsedFraction;
  final int totalInputTokens;
  final int totalOutputTokens;
  final int totalCacheReadTokens;
  final int turnsCount;
  final double sessionAvgTps;
  final double systemAvgTps;
  final AgentTurnMetrics? lastTurn;

  factory AgentSessionTelemetry.fromJson(Map<String, dynamic> json) {
    final rawLast = json['last_turn'];
    return AgentSessionTelemetry(
      sessionId: (json['session_id'] ?? '').toString(),
      engine: (json['engine'] ?? '').toString(),
      model: (json['model'] ?? '').toString(),
      contextWindowTokens: (json['context_window_tokens'] as num?)?.toInt() ?? 128000,
      contextUsedTokens: (json['context_used_tokens'] as num?)?.toInt() ?? 0,
      contextRemainingTokens: (json['context_remaining_tokens'] as num?)?.toInt() ?? 128000,
      contextUsedFraction: (json['context_used_fraction'] as num?)?.toDouble() ?? 0.0,
      totalInputTokens: (json['total_input_tokens'] as num?)?.toInt() ?? 0,
      totalOutputTokens: (json['total_output_tokens'] as num?)?.toInt() ?? 0,
      totalCacheReadTokens: (json['total_cache_read_tokens'] as num?)?.toInt() ?? 0,
      turnsCount: (json['turns_count'] as num?)?.toInt() ?? 0,
      sessionAvgTps: (json['session_avg_tps'] as num?)?.toDouble() ?? 0.0,
      systemAvgTps: (json['system_avg_tps'] as num?)?.toDouble() ?? 0.0,
      lastTurn: rawLast is Map<String, dynamic>
          ? AgentTurnMetrics.fromJson(rawLast)
          : null,
    );
  }
}

String formatCompactTokenCount(int tokens) {
  if (tokens >= 1000000) {
    final v = tokens / 1000000.0;
    return v >= 10 ? '${v.toStringAsFixed(0)}M' : '${v.toStringAsFixed(1)}M';
  }
  if (tokens >= 1000) {
    final v = tokens / 1000.0;
    return v >= 100 ? '${v.toStringAsFixed(0)}K' : '${v.toStringAsFixed(1)}K';
  }
  return '$tokens';
}

class AgentTimelineItem {
  AgentTimelineItem({
    required this.id,
    required this.role,
    this.content = '',
    this.thought = '',
    this.title,
    this.status,
    this.isStreaming = false,
    this.attachments = const [],
    this.metrics,
  });

  final String id;
  final AgentTimelineRole role;
  String content;
  String thought;
  String? title;
  String? status;
  bool isStreaming;
  List<AgentAttachment> attachments;
  AgentTurnMetrics? metrics;

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role.name,
        'content': content,
        'thought': thought,
        'title': title,
        'status': status,
        if (attachments.isNotEmpty)
          'attachments': attachments.map((a) => a.toJson()).toList(),
        if (metrics != null) 'metrics': metrics!.toJson(),
      };

  factory AgentTimelineItem.fromJson(Map<String, dynamic> json) {
    final rawAtt = (json['attachments'] as List?) ?? const [];
    final rawMetrics = json['metrics'];
    return AgentTimelineItem(
      id: (json['id'] ?? '').toString(),
      role: AgentTimelineRole.fromWire(json['role']?.toString()),
      content: (json['content'] ?? '').toString(),
      thought: (json['thought'] ?? '').toString(),
      title: json['title']?.toString(),
      status: json['status']?.toString(),
      isStreaming: false,
      attachments: rawAtt
          .whereType<Map<String, dynamic>>()
          .map(AgentAttachment.fromJson)
          .toList(),
      metrics: rawMetrics is Map<String, dynamic>
          ? AgentTurnMetrics.fromJson(rawMetrics)
          : null,
    );
  }
}

class AgentHostInfo {
  const AgentHostInfo({
    required this.hostname,
    this.displayName,
    required this.os,
    required this.arch,
    required this.version,
    this.approvalMode,
  });

  final String hostname;
  final String? displayName;
  final String os;
  final String arch;
  final String version;
  final String? approvalMode;

  factory AgentHostInfo.fromJson(Map<String, dynamic> json) {
    final rawMode = json['approval_mode']?.toString();
    final rawDisplay = json['display_name']?.toString().trim();
    return AgentHostInfo(
      hostname: (json['hostname'] ?? '').toString(),
      displayName: (rawDisplay != null && rawDisplay.isNotEmpty) ? rawDisplay : null,
      os: (json['os'] ?? '').toString(),
      arch: (json['arch'] ?? '').toString(),
      version: (json['version'] ?? '').toString(),
      approvalMode: (rawMode != null && rawMode.isNotEmpty) ? rawMode : null,
    );
  }
}

class AgentHostProfile {
  const AgentHostProfile({
    required this.id,
    required this.name,
    required this.url,
    this.osLabel = '',
    this.hostname = '',
    this.isCustomName = false,
  });

  final String id;
  final String name;
  final String url;
  final String osLabel;
  final String hostname;
  final bool isCustomName;

  AgentHostProfile copyWith({
    String? name,
    String? url,
    String? osLabel,
    String? hostname,
    bool? isCustomName,
  }) {
    return AgentHostProfile(
      id: id,
      name: name ?? this.name,
      url: url ?? this.url,
      osLabel: osLabel ?? this.osLabel,
      hostname: hostname ?? this.hostname,
      isCustomName: isCustomName ?? this.isCustomName,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'os_label': osLabel,
        'hostname': hostname,
        'is_custom_name': isCustomName,
      };

  factory AgentHostProfile.fromJson(Map<String, dynamic> json) {
    return AgentHostProfile(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Máy chủ').toString(),
      url: AgentPairingPayload.normalizeBaseUrl((json['url'] ?? '').toString()),
      osLabel: (json['os_label'] ?? '').toString(),
      hostname: (json['hostname'] ?? '').toString(),
      isCustomName: json['is_custom_name'] == true,
    );
  }
}

class AgentPairingPayload {
  const AgentPairingPayload({
    required this.url,
    required this.token,
    this.name,
  });

  final String url;
  final String token;
  final String? name;

  static AgentPairingPayload? parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          final url = (decoded['url'] ?? '').toString().trim();
          final token = (decoded['token'] ?? '').toString().trim();
          final name = decoded['name']?.toString().trim();
          if (url.isNotEmpty && token.isNotEmpty) {
            return AgentPairingPayload(
              url: normalizeBaseUrl(url),
              token: token,
              name: (name != null && name.isNotEmpty) ? name : null,
            );
          }
        }
      } catch (_) {}
    }

    final uri = Uri.tryParse(trimmed);
    if (uri != null && (uri.scheme == 'agentcmd' || uri.scheme == 'hqhub')) {
      final urlParam = uri.queryParameters['url']?.trim() ?? '';
      final tokenParam = uri.queryParameters['token']?.trim() ?? '';
      final nameParam = uri.queryParameters['name']?.trim();
      if (urlParam.isNotEmpty && tokenParam.isNotEmpty) {
        return AgentPairingPayload(
          url: normalizeBaseUrl(urlParam),
          token: tokenParam,
          name: (nameParam != null && nameParam.isNotEmpty) ? nameParam : null,
        );
      }
    }
    return null;
  }

  static String normalizeBaseUrl(String raw) {
    var value = raw.trim();
    if (value.isNotEmpty && !value.contains('://')) {
      final isLocal = value.startsWith('127.0.0.1') ||
          value.startsWith('localhost') ||
          value.startsWith('192.168.') ||
          value.startsWith('10.');
      value = '${isLocal ? 'http' : 'https'}://$value';
    }
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AgentPairingPayload &&
          other.url == url &&
          other.token == token &&
          other.name == name;

  @override
  int get hashCode => Object.hash(url, token, name);
}

class AgentRelayMachine {
  const AgentRelayMachine({
    required this.machineId,
    required this.name,
    this.originalName = '',
    this.isCustomName = false,
    required this.os,
    required this.hostname,
    required this.relayPath,
    this.connected = true,
    this.ownerUserId = '',
    this.ownerUsername = '',
    this.lastSeenAt,
    this.isHub = false,
    this.collabMode = 'mesh',
    this.allowIncoming = true,
    this.allowOutgoing = true,
    this.clusterIds = const [],
    this.clusterNames = const [],
    this.peerMachineIds = const [],
    this.notes = '',
  });

  final String machineId;
  final String name;
  final String originalName;
  final bool isCustomName;
  final String os;
  final String hostname;
  final String relayPath;
  final bool connected;
  final String ownerUserId;
  final String ownerUsername;
  final String? lastSeenAt;
  final bool isHub;
  final String collabMode; // 'standalone' | 'group' | 'mesh'
  final bool allowIncoming;
  final bool allowOutgoing;
  final List<String> clusterIds;
  final List<String> clusterNames;
  final List<String> peerMachineIds;
  final String notes;

  String get fallbackName {
    if (originalName.isNotEmpty) return originalName;
    if (hostname.isNotEmpty) return hostname;
    return machineId;
  }

  String get collabModeLabel => switch (collabMode) {
        'standalone' => 'Độc lập',
        'group' => clusterNames.isNotEmpty ? 'Nhóm: ${clusterNames.first}' : 'Theo nhóm',
        _ => 'Toàn bộ',
      };

  AgentRelayMachine copyWith({
    String? name,
    String? originalName,
    bool? isCustomName,
    bool? connected,
    String? ownerUserId,
    String? ownerUsername,
    String? lastSeenAt,
    bool? isHub,
    String? collabMode,
    bool? allowIncoming,
    bool? allowOutgoing,
    List<String>? clusterIds,
    List<String>? clusterNames,
    List<String>? peerMachineIds,
    String? notes,
  }) {
    return AgentRelayMachine(
      machineId: machineId,
      name: name ?? this.name,
      originalName: originalName ?? this.originalName,
      isCustomName: isCustomName ?? this.isCustomName,
      os: os,
      hostname: hostname,
      relayPath: relayPath,
      connected: connected ?? this.connected,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      ownerUsername: ownerUsername ?? this.ownerUsername,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      isHub: isHub ?? this.isHub,
      collabMode: collabMode ?? this.collabMode,
      allowIncoming: allowIncoming ?? this.allowIncoming,
      allowOutgoing: allowOutgoing ?? this.allowOutgoing,
      clusterIds: clusterIds ?? this.clusterIds,
      clusterNames: clusterNames ?? this.clusterNames,
      peerMachineIds: peerMachineIds ?? this.peerMachineIds,
      notes: notes ?? this.notes,
    );
  }

  factory AgentRelayMachine.fromJson(Map<String, dynamic> json) {
    final nameStr = (json['name'] ?? json['machine_id'] ?? 'Máy Relay').toString();
    final origStr = (json['original_name'] ?? '').toString();
    return AgentRelayMachine(
      machineId: (json['machine_id'] ?? '').toString(),
      name: nameStr,
      originalName: origStr.isNotEmpty ? origStr : nameStr,
      isCustomName: json['is_custom_name'] == true,
      os: (json['os'] ?? '').toString(),
      hostname: (json['hostname'] ?? '').toString(),
      relayPath: (json['relay_path'] ?? '/relay/m/${json['machine_id']}').toString(),
      connected: json['connected'] != false,
      ownerUserId: (json['owner_user_id'] ?? '').toString(),
      ownerUsername: (json['owner_username'] ?? '').toString(),
      lastSeenAt: json['last_seen_at']?.toString(),
      isHub: json['is_hub'] == true,
      collabMode: (json['collab_mode'] ?? 'mesh').toString(),
      allowIncoming: json['allow_incoming'] != false,
      allowOutgoing: json['allow_outgoing'] != false,
      clusterIds: ((json['cluster_ids'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
      clusterNames: ((json['cluster_names'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
      peerMachineIds: ((json['peer_machine_ids'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
      notes: (json['notes'] ?? '').toString(),
    );
  }
}

class AgentAuthStatus {
  const AgentAuthStatus({
    required this.needsSetup,
    required this.userCount,
    required this.allowSelfRegister,
    this.hostDisplayName = '',
    this.version = '',
  });

  final bool needsSetup;
  final int userCount;
  final bool allowSelfRegister;
  final String hostDisplayName;
  final String version;

  factory AgentAuthStatus.fromJson(Map<String, dynamic> json) {
    return AgentAuthStatus(
      needsSetup: json['needs_setup'] == true,
      userCount: (json['user_count'] is num) ? (json['user_count'] as num).toInt() : 0,
      allowSelfRegister: json['allow_self_register'] != false,
      hostDisplayName: (json['host_display_name'] ?? '').toString(),
      version: (json['version'] ?? '').toString(),
    );
  }
}

/// A user prompt queued while the agent is busy running a previous turn.
class QueuedPrompt {
  const QueuedPrompt({
    required this.id,
    required this.sessionId,
    required this.text,
    this.attachments = const [],
    required this.createdAt,
  });

  final String id;
  final String sessionId;
  final String text;
  final List<AgentPendingAttachment> attachments;
  final DateTime createdAt;

  String get displayLabel {
    final trimmed = text.trim();
    if (trimmed.isNotEmpty) return trimmed;
    if (attachments.isNotEmpty) {
      return 'Đính kèm ${attachments.length} tệp';
    }
    return '(Trống)';
  }
}

class AgentUserAccount {
  const AgentUserAccount({
    required this.userId,
    required this.username,
    required this.displayName,
    required this.role,
    this.kind = 'user',
    this.isActive = true,
    this.deviceCount = 0,
    this.createdAt,
  });

  final String userId;
  final String username;
  final String displayName;
  final String role;
  final String kind; // 'user' | 'master'
  final bool isActive;
  final int deviceCount;
  final String? createdAt;

  bool get isAdmin => role == 'admin';
  bool get isUserSession => kind == 'user';

  Map<String, dynamic> toJson() => {
        'user_id': userId,
        'username': username,
        'display_name': displayName,
        'role': role,
        'kind': kind,
        'is_active': isActive,
        'device_count': deviceCount,
        if (createdAt != null) 'created_at': createdAt,
      };

  factory AgentUserAccount.fromJson(Map<String, dynamic> json) {
    final uname = (json['username'] ?? '').toString();
    final dname = (json['display_name'] ?? '').toString();
    return AgentUserAccount(
      userId: (json['user_id'] ?? '').toString(),
      username: uname,
      displayName: dname.isNotEmpty ? dname : uname,
      role: (json['role'] ?? 'user').toString(),
      kind: (json['kind'] ?? 'user').toString(),
      isActive: json['is_active'] != false,
      deviceCount: (json['device_count'] is num) ? (json['device_count'] as num).toInt() : 0,
      createdAt: json['created_at']?.toString(),
    );
  }
}

class AgentSyncProfile {
  const AgentSyncProfile({
    this.activeMachineId,
    this.activeSessionId,
    this.selectedEngine,
    this.ttsVoiceId,
    this.approvalMode,
    this.themeMode,
    this.sendOnEnter,
    this.hostAliases = const {},
    this.updatedAt,
  });

  final String? activeMachineId;
  final String? activeSessionId;
  final String? selectedEngine;
  final String? ttsVoiceId;
  final String? approvalMode;
  final String? themeMode;
  final bool? sendOnEnter;
  final Map<String, String> hostAliases;
  final String? updatedAt;

  factory AgentSyncProfile.fromJson(Map<String, dynamic> json) {
    final prefs = json['preferences'] is Map<String, dynamic>
        ? (json['preferences'] as Map<String, dynamic>)
        : json;
    final rawAliases = prefs['host_aliases'];
    final aliases = <String, String>{};
    if (rawAliases is Map) {
      for (final e in rawAliases.entries) {
        final k = e.key.toString().trim();
        final v = (e.value ?? '').toString().trim();
        if (k.isNotEmpty && v.isNotEmpty) aliases[k] = v;
      }
    }
    return AgentSyncProfile(
      activeMachineId: prefs['active_machine_id']?.toString(),
      activeSessionId: prefs['active_session_id']?.toString(),
      selectedEngine: prefs['selected_engine']?.toString(),
      ttsVoiceId: prefs['tts_voice_id']?.toString(),
      approvalMode: prefs['approval_mode']?.toString(),
      themeMode: prefs['theme_mode']?.toString(),
      sendOnEnter: prefs['send_on_enter'] is bool ? prefs['send_on_enter'] as bool : null,
      hostAliases: aliases,
      updatedAt: json['updated_at']?.toString(),
    );
  }
}

class AgentAuthSessionResult {
  const AgentAuthSessionResult({
    required this.token,
    required this.user,
    required this.syncProfile,
    required this.machines,
    this.expiresAt,
  });

  final String token;
  final AgentUserAccount user;
  final AgentSyncProfile syncProfile;
  final List<AgentRelayMachine> machines;
  final String? expiresAt;

  factory AgentAuthSessionResult.fromJson(Map<String, dynamic> json) {
    final rawMachines = (json['machines'] as List?) ?? const [];
    return AgentAuthSessionResult(
      token: (json['token'] ?? '').toString(),
      expiresAt: json['expires_at']?.toString(),
      user: AgentUserAccount.fromJson(
        (json['user'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      syncProfile: AgentSyncProfile.fromJson(
        (json['sync_profile'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      machines: rawMachines
          .whereType<Map<String, dynamic>>()
          .map(AgentRelayMachine.fromJson)
          .where((m) => m.machineId.isNotEmpty)
          .toList(),
    );
  }
}

class AgentMachineCluster {
  const AgentMachineCluster({
    required this.clusterId,
    required this.name,
    this.description = '',
    this.ownerUserId = '__master__',
    this.memberMachineIds = const [],
    this.updatedAt = '',
  });

  final String clusterId;
  final String name;
  final String description;
  final String ownerUserId;
  final List<String> memberMachineIds;
  final String updatedAt;

  factory AgentMachineCluster.fromJson(Map<String, dynamic> json) {
    return AgentMachineCluster(
      clusterId: (json['cluster_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      ownerUserId: (json['owner_user_id'] ?? '__master__').toString(),
      memberMachineIds: ((json['member_machine_ids'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
      updatedAt: (json['updated_at'] ?? '').toString(),
    );
  }
}

class AgentDispatchLog {
  const AgentDispatchLog({
    required this.id,
    required this.sourceMachineId,
    required this.targetMachineId,
    required this.action,
    required this.summary,
    required this.status,
    required this.elapsedMs,
    required this.createdAt,
  });

  final int id;
  final String sourceMachineId;
  final String targetMachineId;
  final String action;
  final String summary;
  final String status;
  final int elapsedMs;
  final String createdAt;

  factory AgentDispatchLog.fromJson(Map<String, dynamic> json) {
    return AgentDispatchLog(
      id: (json['id'] as num?)?.toInt() ?? 0,
      sourceMachineId: (json['source_machine_id'] ?? '').toString(),
      targetMachineId: (json['target_machine_id'] ?? '').toString(),
      action: (json['action'] ?? '').toString(),
      summary: (json['summary'] ?? '').toString(),
      status: (json['status'] ?? 'ok').toString(),
      elapsedMs: (json['elapsed_ms'] as num?)?.toInt() ?? 0,
      createdAt: (json['created_at'] ?? '').toString(),
    );
  }
}

class AgentFleetOverview {
  const AgentFleetOverview({
    this.machines = const [],
    this.clusters = const [],
    this.logs = const [],
  });

  final List<AgentRelayMachine> machines;
  final List<AgentMachineCluster> clusters;
  final List<AgentDispatchLog> logs;

  factory AgentFleetOverview.fromJson(Map<String, dynamic> json) {
    final rawMachines = (json['machines'] as List?) ?? const [];
    final rawClusters = (json['clusters'] as List?) ?? const [];
    final rawLogs = (json['logs'] as List?) ?? const [];
    return AgentFleetOverview(
      machines: rawMachines
          .whereType<Map<String, dynamic>>()
          .map(AgentRelayMachine.fromJson)
          .where((m) => m.machineId.isNotEmpty)
          .toList(),
      clusters: rawClusters
          .whereType<Map<String, dynamic>>()
          .map(AgentMachineCluster.fromJson)
          .where((c) => c.clusterId.isNotEmpty)
          .toList(),
      logs: rawLogs
          .whereType<Map<String, dynamic>>()
          .map(AgentDispatchLog.fromJson)
          .toList(),
    );
  }
}

class AgentGroupRoom {
  const AgentGroupRoom({
    required this.roomId,
    required this.name,
    this.clusterId = '',
    this.ownerUserId = '__master__',
    this.memberMachineIds = const [],
    this.leadMachineId = 'hub',
    this.dispatchMode = 'lead_auto',
    this.engine = 'antigravity',
    this.status = 'idle',
    this.updatedAt = '',
  });

  final String roomId;
  final String name;
  final String clusterId;
  final String ownerUserId;
  final List<String> memberMachineIds;
  final String leadMachineId;
  final String dispatchMode; // 'lead_auto' | 'broadcast' | 'mention_only'
  final String engine;
  final String status; // 'idle' | 'running'
  final String updatedAt;

  bool get isRunning => status == 'running';

  String get dispatchModeLabel => switch (dispatchMode) {
        'broadcast' => 'Gọi tất cả',
        'mention_only' => 'Chỉ @tag',
        _ => 'Trưởng nhóm chia việc',
      };

  factory AgentGroupRoom.fromJson(Map<String, dynamic> json) {
    return AgentGroupRoom(
      roomId: (json['room_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      clusterId: (json['cluster_id'] ?? '').toString(),
      ownerUserId: (json['owner_user_id'] ?? '__master__').toString(),
      memberMachineIds: ((json['member_machine_ids'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
      leadMachineId: (json['lead_machine_id'] ?? 'hub').toString(),
      dispatchMode: (json['dispatch_mode'] ?? 'lead_auto').toString(),
      engine: (json['engine'] ?? 'antigravity').toString(),
      status: (json['status'] ?? 'idle').toString(),
      updatedAt: (json['updated_at'] ?? '').toString(),
    );
  }
}

class AgentGroupMessage {
  const AgentGroupMessage({
    required this.id,
    required this.roomId,
    required this.seq,
    required this.senderRole,
    this.senderMachineId = '',
    this.senderName = '',
    this.senderOs = '',
    required this.content,
    this.createdAt = '',
  });

  final int id;
  final String roomId;
  final int seq;
  final String senderRole; // 'user' | 'lead' | 'agent' | 'system'
  final String senderMachineId;
  final String senderName;
  final String senderOs;
  final String content;
  final String createdAt;

  factory AgentGroupMessage.fromJson(Map<String, dynamic> json) {
    return AgentGroupMessage(
      id: (json['id'] as num?)?.toInt() ?? 0,
      roomId: (json['room_id'] ?? '').toString(),
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      senderRole: (json['sender_role'] ?? 'agent').toString(),
      senderMachineId: (json['sender_machine_id'] ?? '').toString(),
      senderName: (json['sender_name'] ?? '').toString(),
      senderOs: (json['sender_os'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
    );
  }
}

class AgentGroupTask {
  const AgentGroupTask({
    required this.taskId,
    required this.roomId,
    required this.runId,
    required this.machineId,
    this.machineName = '',
    this.machineOs = '',
    this.assignedPrompt = '',
    this.status = 'queued',
    this.resultPreview = '',
  });

  final String taskId;
  final String roomId;
  final String runId;
  final String machineId;
  final String machineName;
  final String machineOs;
  final String assignedPrompt;
  final String status; // 'queued' | 'running' | 'done' | 'failed' | 'stopped'
  final String resultPreview;

  factory AgentGroupTask.fromJson(Map<String, dynamic> json) {
    return AgentGroupTask(
      taskId: (json['task_id'] ?? '').toString(),
      roomId: (json['room_id'] ?? '').toString(),
      runId: (json['run_id'] ?? '').toString(),
      machineId: (json['machine_id'] ?? '').toString(),
      machineName: (json['machine_name'] ?? '').toString(),
      machineOs: (json['machine_os'] ?? '').toString(),
      assignedPrompt: (json['assigned_prompt'] ?? '').toString(),
      status: (json['status'] ?? 'queued').toString(),
      resultPreview: (json['result_preview'] ?? '').toString(),
    );
  }
}

class AgentGroupRoomDetail {
  const AgentGroupRoomDetail({
    required this.room,
    this.members = const [],
    this.messages = const [],
    this.tasks = const [],
  });

  final AgentGroupRoom room;
  final List<AgentRelayMachine> members;
  final List<AgentGroupMessage> messages;
  final List<AgentGroupTask> tasks;

  factory AgentGroupRoomDetail.fromJson(Map<String, dynamic> json) {
    return AgentGroupRoomDetail(
      room: AgentGroupRoom.fromJson(
        (json['room'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      members: ((json['members'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AgentRelayMachine.fromJson)
          .toList(),
      messages: ((json['messages'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AgentGroupMessage.fromJson)
          .toList(),
      tasks: ((json['tasks'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AgentGroupTask.fromJson)
          .toList(),
    );
  }
}
