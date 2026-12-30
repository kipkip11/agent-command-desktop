import 'dart:io';

import 'package:agent_command_desktop/core/desktop_preferences.dart';
import 'package:agent_command_desktop/core/desktop_storage.dart';
import 'package:agent_command_desktop/core/local_gateway_discovery.dart';
import 'package:agent_command_desktop/main.dart';
import 'package:agent_command_desktop/models/agent_models.dart';
import 'package:agent_command_desktop/services/agent_state.dart';
import 'package:agent_command_desktop/services/desktop_update_service.dart';
import 'package:agent_command_desktop/widgets/chat_timeline.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Desktop core utilities', () {
    test('DesktopTokenStorage reads, writes, and deletes tokens', () async {
      final tempDir = await Directory.systemTemp.createTemp('agent_cmd_test_');
      try {
        final file = File('${tempDir.path}/tokens.json');
        final storage = DesktopTokenStorage(overrideFile: file);

        expect(await storage.read(key: 'host_1'), isNull);
        await storage.write(key: 'host_1', value: 'secret-token-123');
        expect(await storage.read(key: 'host_1'), 'secret-token-123');

        // Re-read from a fresh instance to confirm disk persistence
        final storage2 = DesktopTokenStorage(overrideFile: file);
        expect(await storage2.read(key: 'host_1'), 'secret-token-123');

        await storage2.delete(key: 'host_1');
        expect(await storage2.read(key: 'host_1'), isNull);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('LocalGatewayDiscovery parses gateway.env lines cleanly', () {
      const sample = '''
# Comment line
export GATEWAY_PORT="8765"
GATEWAY_API_TOKEN='tok_abc_123'
PUBLIC_TUNNEL_URL=https://agent.hoangquoc.click/
HOST_DISPLAY_NAME="Mac mini Pro"
''';
      final parsed = LocalGatewayDiscovery.parseEnvContent(sample);
      expect(parsed['GATEWAY_PORT'], '8765');
      expect(parsed['GATEWAY_API_TOKEN'], 'tok_abc_123');
      expect(parsed['PUBLIC_TUNNEL_URL'], 'https://agent.hoangquoc.click/');
      expect(parsed['HOST_DISPLAY_NAME'], 'Mac mini Pro');
    });

    test('AgentPairingPayload parses agentcmd:// URI and JSON', () {
      final fromUri = AgentPairingPayload.parse(
        'agentcmd://pair?url=https://agent.hoangquoc.click/&token=my_tok',
      );
      expect(fromUri, isNotNull);
      expect(fromUri!.url, 'https://agent.hoangquoc.click');
      expect(fromUri.token, 'my_tok');

      final fromJson = AgentPairingPayload.parse(
        '{"url":"http://127.0.0.1:8765/","token":"local_tok"}',
      );
      expect(fromJson, isNotNull);
      expect(fromJson!.url, 'http://127.0.0.1:8765');
      expect(fromJson.token, 'local_tok');
    });

    test('DesktopUpdateService compares semver accurately', () {
      expect(DesktopUpdateService.isNewerVersion('1.8.0', '1.7.0'), isTrue);
      expect(DesktopUpdateService.isNewerVersion('v2.0.0+12', '1.9.9'), isTrue);
      expect(DesktopUpdateService.isNewerVersion('1.7.0', '1.7.0'), isFalse);
      expect(DesktopUpdateService.isNewerVersion('1.6.1', '1.7.0'), isFalse);
    });
  });

  group('Desktop UI smoke tests (Unified Group Studio v1.6)', () {
    testWidgets(
      '3-Pane Studio switches cleanly between Phiên, Nhóm AI (full-canvas), and Máy chủ',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final state = AgentState();
        final prefs = DesktopPreferences();
        addTearDown(state.dispose);
        addTearDown(prefs.dispose);

        tester.view.physicalSize = const Size(1360, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          AgentCommandDesktopApp(initialState: state, initialPrefs: prefs),
        );
        await tester.pump();

        // 3-Pane HQ AI Studio Shell (Navigation Rail + Session List + Main Canvas)
        expect(find.text('HQ AI Studio'), findsOneWidget);
        expect(find.bySemanticsLabel('Trò chuyện'), findsOneWidget);
        expect(find.bySemanticsLabel('Nhóm AI'), findsOneWidget);
        expect(find.bySemanticsLabel('AI-OS PRO'), findsOneWidget);
        expect(find.bySemanticsLabel('Kho Studio'), findsOneWidget);
        expect(find.bySemanticsLabel('Tự động hóa'), findsOneWidget);
        expect(find.bySemanticsLabel('Cài đặt'), findsWidgets);
        expect(find.text('Tất cả (0)'), findsOneWidget);
        expect(find.text('HQ'), findsWidgets);
        expect(find.text('AGV'), findsOneWidget);
        expect(find.text('Hermes'), findsOneWidget);
        expect(find.text('DSH'), findsOneWidget);
        expect(find.text('AI-OS Tự động'), findsOneWidget);
        expect(find.byKey(const ValueKey('freefall_header_button')), findsOneWidget);
        expect(find.text('Ngữ cảnh'), findsNothing);
        expect(tester.takeException(), isNull);

        // Tap Freefall button and confirm Control + Config tabs & Background button work cleanly
        await tester.tap(find.byKey(const ValueKey('freefall_header_button')));
        await tester.pumpAndSettle();
        expect(find.text('Freefall · Điều khiển màn hình'), findsWidgets);
        expect(find.text('Chạy Freefall'), findsOneWidget);
        expect(find.text('Dừng khẩn cấp'), findsOneWidget);
        expect(find.byKey(const ValueKey('freefall_background_btn')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('freefall_tab_1')));
        await tester.pumpAndSettle();
        expect(find.text('NGUỒN VISION LLM'), findsOneWidget);
        expect(find.text('Test Vision LLM'), findsOneWidget);
        expect(find.text('Lưu cấu hình'), findsOneWidget);
        await tester.tap(find.byTooltip('Đóng'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Open "+ Mới" Studio popover menu and verify crisp structured tiles
        await tester.tap(find.byIcon(CupertinoIcons.plus).first);
        await tester.pumpAndSettle();
        expect(find.text('TẠO MỚI'), findsOneWidget);
        expect(find.text('Phiên 1-1 mới'), findsOneWidget);
        expect(find.text('Chat trực tiếp với 1 AI Agent'), findsOneWidget);
        expect(find.text('Nhóm AI đa máy'), findsWidgets);
        expect(find.text('Phối hợp nhiều Agent & AI-OS PRO'), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Dismiss popover before continuing
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // Cycle Smart Intent Gate pill in Composer (Auto -> Fast -> AI-OS PRO -> Auto)
        await tester.tap(find.text('AI-OS Tự động'));
        await tester.pump();
        expect(find.text('Nhanh'), findsOneWidget);
        await tester.tap(find.text('Nhanh'));
        await tester.pump();
        expect(find.text('AI-OS PRO'), findsWidgets);

        // Toggle Inspector overlay open cleanly on demand
        await tester.tap(find.byIcon(CupertinoIcons.sidebar_right).first);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Ngữ cảnh'), findsOneWidget);
        expect(find.text('Trình duyệt'), findsOneWidget);
        expect(find.text('Bộ nhớ'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Close inspector again before switching sections
        await prefs.setInspectorVisible(false);
        await tester.pump(const Duration(milliseconds: 200));

        // Switch to Kho Studio (unified 5-tab Studio Hub)
        await tester.tap(find.bySemanticsLabel('Kho Studio'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Kho Studio · Skills, Plugins & Kho Repo'), findsOneWidget);
        expect(find.text('Skills'), findsOneWidget);
        expect(find.text('Plugins'), findsOneWidget);
        expect(find.text('Kho Repo'), findsOneWidget);
        expect(find.text('Kết nối'), findsOneWidget);
        expect(find.text('Agent Hub'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch to Tự động hóa (Sơ đồ luồng + Lịch trình)
        await tester.tap(find.bySemanticsLabel('Tự động hóa'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Sơ đồ luồng'), findsOneWidget);
        expect(find.text('Lịch trình'), findsWidgets);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Lịch trình').first);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Lịch trình · Tự động hóa (Routines)'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch to Nhóm AI workspace via Rail
        await tester.tap(find.bySemanticsLabel('Nhóm AI'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);

        // Resize down to compact desktop window dimensions (Rail collapses cleanly) & Dark Mode
        await prefs.setThemeMode(ThemeMode.dark);
        tester.view.physicalSize = const Size(900, 620);
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);

        // Switch to Cài đặt and confirm zero overflow
        await tester.tap(find.bySemanticsLabel('Cài đặt').first);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Máy chủ & Cài đặt Desktop'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Command Palette opens and filters actions cleanly',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final state = AgentState();
      final prefs = DesktopPreferences();
      addTearDown(state.dispose);
      addTearDown(prefs.dispose);

      tester.view.physicalSize = const Size(1360, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        AgentCommandDesktopApp(initialState: state, initialPrefs: prefs),
      );
      await tester.pump();

      final mod = Platform.isMacOS ? '⌘' : 'Ctrl+';
      await tester.tap(find.text('${mod}K'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('LỆNH NHANH'), findsOneWidget);
      expect(find.text('Mở Nhóm AI đa máy'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('groupTimelineEntries collapses consecutive tool steps into Activity Strip', () {
      final items = [
        AgentTimelineItem(id: 'u1', role: AgentTimelineRole.user, content: 'Fix UI'),
        AgentTimelineItem(id: 't1', role: AgentTimelineRole.tool, title: 'read_file', content: 'ok', status: 'completed'),
        AgentTimelineItem(id: 't2', role: AgentTimelineRole.tool, title: 'edit_file', content: 'ok', status: 'completed'),
        AgentTimelineItem(id: 't3', role: AgentTimelineRole.tool, title: 'flutter test', content: '', status: 'running'),
        AgentTimelineItem(id: 'a1', role: AgentTimelineRole.assistant, content: 'Done!'),
        AgentTimelineItem(id: 't4', role: AgentTimelineRole.tool, title: 'git status', content: 'clean', status: 'completed'),
      ];
      final grouped = groupTimelineEntries(items);
      expect(grouped.length, 4);
      expect(grouped[0], isA<SingleTimelineEntry>());
      expect(grouped[1], isA<ToolGroupTimelineEntry>());
      expect((grouped[1] as ToolGroupTimelineEntry).items.length, 3);
      expect(grouped[2], isA<SingleTimelineEntry>());
      expect(grouped[3], isA<SingleTimelineEntry>());
    });

    test('kDesktopAppVersion matches pubspec.yaml version (prevents update loops)', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)', multiLine: true)
          .firstMatch(pubspec);
      expect(match, isNotNull);
      final pubVer = match!.group(1)!;
      expect(kDesktopAppVersion, equals(pubVer));
      expect(DesktopUpdateService.isNewerVersion(pubVer, kDesktopAppVersion), isFalse);
      expect(DesktopUpdateService.isNewerVersion('9.9.9', kDesktopAppVersion), isTrue);
    });
  });
}
