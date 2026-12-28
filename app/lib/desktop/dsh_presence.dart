// DSH on this computer, as the host tells it (docs/design/desktop.md, GET /dsh-go/v1/dsh):
// whether it is installed, which version, whether it runs. It is optional: everything
// else works without it.

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';

/// The desktop host can run on its bundled Node even when npm is missing.
String computerDshFailure(L10n l10n, Object error) =>
    error is DshHttpException && error.message.contains('npm was not found on this host')
    ? l10n.desktopDshNpmMissing
    : l10n.computerDshFailed('$error');

@immutable
class DshPresence {
  const DshPresence({this.installed = false, this.version, this.running = false});

  factory DshPresence.fromJson(Map<String, Object?> json) => DshPresence(
    installed: json['installed'] == true,
    version: json['version'] is String ? json['version'] as String : null,
    running: json['running'] == true,
  );

  final bool installed;
  final String? version;
  final bool running;
}

abstract class DshPresenceController extends AsyncNotifier<DshPresence?> {
  /// `{"action":"start"}`: finds it and starts it (or uses the one running).
  Future<void> start();

  /// `{"action":"install"}`.
  Future<void> install();
}

/// The desktop app gives the real one, reading the host; elsewhere nothing is known.
final dshPresenceProvider = AsyncNotifierProvider<DshPresenceController, DshPresence?>(_Unknown.new);

class _Unknown extends DshPresenceController {
  @override
  Future<DshPresence?> build() async => null;

  @override
  Future<void> start() async {}

  @override
  Future<void> install() async {}
}
