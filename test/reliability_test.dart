import 'dart:io';

import 'package:agent_command_desktop/core/desktop_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DesktopTokenStorage handles concurrent writes atomically', () async {
    final tmpDir = await Directory.systemTemp.createTemp('hq_tok_test_');
    addTearDown(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });
    final file = File('${tmpDir.path}/desktop_tokens.json');
    final storage = DesktopTokenStorage(overrideFile: file);

    await Future.wait([
      for (var i = 0; i < 15; i++)
        storage.write(key: 'host_$i', value: 'tok_$i'),
    ]);

    // Reload from disk with a fresh instance to verify JSON integrity.
    final fresh = DesktopTokenStorage(overrideFile: file);
    for (var i = 0; i < 15; i++) {
      expect(await fresh.read(key: 'host_$i'), 'tok_$i');
    }
  });

  test('DesktopTokenStorage recovers from .bak when main file is corrupted', () async {
    final tmpDir = await Directory.systemTemp.createTemp('hq_tok_bak_');
    addTearDown(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });
    final file = File('${tmpDir.path}/desktop_tokens.json');
    final storage = DesktopTokenStorage(overrideFile: file);

    await storage.write(key: 'account', value: 'usr_secret_1');
    await storage.write(key: 'host_hub', value: 'tok_hub_2');
    await storage.write(key: 'host_extra', value: 'tok_extra_3');
    // Corrupt main file to simulate interrupted write.
    await file.writeAsString('{broken_json');

    final recovered = DesktopTokenStorage(overrideFile: file);
    expect(await recovered.read(key: 'account'), 'usr_secret_1');
    expect(await recovered.read(key: 'host_hub'), 'tok_hub_2');
    // Allow background .bak -> main restore flush to finish before temp dir cleanup.
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
}
