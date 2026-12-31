import 'package:flutter/material.dart';

import '../common/discard_guard.dart';
import 'companion_page.dart';

// A widget link and the startup mode can arrive before the first room builds.
// Track the route at push time, not just the mounted page, per navigator.
final _roomRoutes = Expando<Route<void>>();

Future<void> openCompanionPage(NavigatorState navigator, {CompanionPage? page}) async {
  await pushCompanionRoom(
    navigator,
    () => MaterialPageRoute<void>(builder: (_) => page ?? const CompanionPage(sections: true)),
  );
}

Future<void> revealCompanionRoom(Route<dynamic> room) async {
  if (room.isCurrent) return;
  final navigator = room.navigator!;
  if (!await DiscardGuard.confirmLeave(navigator.context) || !room.isActive) return;
  navigator.popUntil((route) => route == room);
}

Future<void> pushCompanionRoom(
  NavigatorState navigator,
  Route<void> Function() create, {
  VoidCallback? onReuse,
}) async {
  final room = _roomRoutes[navigator];
  if (room != null && room.isActive) {
    await revealCompanionRoom(room);
    if (onReuse != null) {
      await WidgetsBinding.instance.endOfFrame;
      if (room.isCurrent) onReuse();
    }
    return;
  }
  final route = create();
  _roomRoutes[navigator] = route;
  try {
    await navigator.push(route);
  } finally {
    if (_roomRoutes[navigator] == route) _roomRoutes[navigator] = null;
  }
}
