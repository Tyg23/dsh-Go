import 'dart:convert';

import 'package:dsh_app/companion/companion_hive.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('deletion before Companion loads removes only the confirmed room across restarts', () async {
    SharedPreferences.setMockInitialValues({
      'companion_hive_rooms': jsonEncode([
        for (final id in ['deleted', 'offline'])
          CompanionHiveRoom(id: id, host: HostRef.local, device: 'local', title: id, agents: const [], last: 0).toJson(),
      ]),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(companionHiveProvider.notifier).forgetDeletedRoom('deleted');
    expect(container.read(companionHiveProvider).rooms.map((room) => room.id), ['offline']);

    final restarted = ProviderContainer();
    addTearDown(restarted.dispose);
    await restarted.read(companionHiveProvider.notifier).check();
    expect(restarted.read(companionHiveProvider).rooms.map((room) => room.id), ['offline']);
  });
}
