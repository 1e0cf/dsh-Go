import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/settings/diagnostics_page.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

void main() {
  testWidgets('a running engine with a failed client offers a connection-only retry without showing raw errors', (
    tester,
  ) async {
    await tester.runAsync(loadGoldenFonts);
    usePhoneSurface(tester);
    var attempts = 0;
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        home: ProviderScope(
          retry: (_, _) => null,
          overrides: [
            localConnectionProvider.overrideWithBuild((ref, notifier) async {
              if (++attempts == 1) throw const DshHttpException(401, 'private-details');
              return null;
            }),
            localRuntimeProvider.overrideWith(
              () => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus)),
            ),
            localRuntimeLogsProvider.overrideWithBuild((ref, notifier) => sampleLogs),
            settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
          ],
          child: const DiagnosticsPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('private-details'), findsNothing);
    expect(find.textContaining('没能通过引擎的验证'), findsOneWidget);
    final retry = find.text('重试');
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(retry, findsNothing);
    expect(find.textContaining('没能通过引擎的验证'), findsNothing);
  });
}
