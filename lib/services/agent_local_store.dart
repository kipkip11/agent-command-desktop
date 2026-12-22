import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/agent_models.dart';

/// Local persistence for per-host sessions and per-session message timelines.
/// Ensures switching between Project A and Project B never loses chat history.
class AgentLocalStore {
  static const String _sessionsPrefix = 'agent_cmd_sessions_v2_';
  static const String _timelinePrefix = 'agent_cmd_timeline_v2_';
  static const String _lastSeqPrefix = 'agent_cmd_lastseq_v2_';

  Future<List<AgentSessionSummary>> loadSessions(String hostId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_sessionsPrefix$hostId');
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(AgentSessionSummary.fromJson)
          .where((s) => s.sessionId.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveSessions(
    String hostId,
    List<AgentSessionSummary> sessions,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final bounded = sessions.take(100).map((s) => s.toJson()).toList();
      await prefs.setString('$_sessionsPrefix$hostId', jsonEncode(bounded));
    } catch (_) {}
  }

  Future<List<AgentTimelineItem>> loadTimeline(
    String hostId,
    String sessionId,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_timelinePrefix${hostId}_$sessionId');
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(AgentTimelineItem.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveTimeline(
    String hostId,
    String sessionId,
    List<AgentTimelineItem> items,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final bounded = items.length > 350
          ? items.sublist(items.length - 350)
          : items;
      await prefs.setString(
        '$_timelinePrefix${hostId}_$sessionId',
        jsonEncode(bounded.map((i) => i.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<int> loadLastSeq(String hostId, String sessionId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt('$_lastSeqPrefix${hostId}_$sessionId') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> saveLastSeq(String hostId, String sessionId, int seq) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('$_lastSeqPrefix${hostId}_$sessionId', seq);
    } catch (_) {}
  }

  Future<void> deleteTimeline(String hostId, String sessionId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_timelinePrefix${hostId}_$sessionId');
      await prefs.remove('$_lastSeqPrefix${hostId}_$sessionId');
    } catch (_) {}
  }
}
