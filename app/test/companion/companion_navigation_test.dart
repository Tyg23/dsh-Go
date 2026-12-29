import 'dart:async';

import 'package:dsh_app/ui/companion/companion_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('simultaneous startup and widget opens share one route, including after a quick reopen', (tester) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: key, home: const Text('home')));
    final navigator = key.currentState!;
    var created = 0;
    Route<void> create() {
      created++;
      return MaterialPageRoute<void>(builder: (_) => const Text('room'));
    }

    unawaited(pushCompanionRoom(navigator, create));
    unawaited(pushCompanionRoom(navigator, create));
    await tester.pumpAndSettle();
    expect(created, 1);
    navigator.pop();
    unawaited(pushCompanionRoom(navigator, create));
    await tester.pumpAndSettle();
    unawaited(pushCompanionRoom(navigator, create));
    expect(created, 2);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('assistant reveals the existing room under another page instead of stacking a copy', (tester) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: key, home: const Text('home')));
    final navigator = key.currentState!;
    Route<void> create() => MaterialPageRoute<void>(builder: (_) => const Text('room'));
    unawaited(pushCompanionRoom(navigator, create));
    await tester.pumpAndSettle();
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Text('settings'))));
    await tester.pumpAndSettle();
    var received = false;
    unawaited(pushCompanionRoom(navigator, create, onReuse: () => received = true));
    await tester.pumpAndSettle();
    expect(received, isTrue);
    expect(find.text('room'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });
}
