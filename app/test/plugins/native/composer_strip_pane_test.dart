import 'package:dsh_app/plugins/native/native_model.dart';
import 'package:dsh_app/plugins/native/native_state.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/plugins/native/composer_strip.dart';
import 'package:dsh_app/ui/plugins/native/native_panel.dart';
import 'package:dsh_app/ui/session/conversation_panel.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../chat/support/harness.dart';
import 'support.dart';

class _Plugins extends ConversationPaneController {
  @override
  String build() => ConversationPanel.plugins;
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const running = ChatState(loading: false, running: true);
  const idle = ChatState(loading: false);
  final panel = find.byType(ConversationPanel);
  final lines = find.descendant(of: panel, matching: find.byType(ComposerStrip));

  Future<(ChatHarness, ValueNotifier<String>)> open(WidgetTester t, FakeBridge bridge) async {
    final session = ValueNotifier('s1');
    addTearDown(session.dispose);
    final harness = ChatHarness(
      session: 's1',
      states: const {'s1': running, 's2': running},
      extra: [...nativeOverrides(bridge), conversationPaneProvider.overrideWith(_Plugins.new)],
    );
    await t.pumpWidget(
      testApp(
        Scaffold(
          body: ValueListenableBuilder(
            valueListenable: session,
            builder: (context, id, _) => Consumer(
              builder: (context, ref, _) => Column(
                children: [
                  Expanded(
                    child: ConversationPanel(sessionId: id, onOpen: (_) {}),
                  ),
                  ComposerStripSlot(sessionId: id, visible: !ref.watch(chatProvider(id)).running),
                ],
              ),
            ),
          ),
        ),
        overrides: harness.overrides,
      ),
    );
    await pumpFrames(t);
    return (harness, session);
  }

  void push(FakeBridge bridge, String id, String text) {
    bridge.socket.push({
      't': 'data',
      'sub': bridge.socket.subOf(id)!['sub'],
      'rev': '1',
      'data': {'text': text},
    });
  }

  testWidgets('during a reply, the plugins pane reuses the composer feed and its tap within that session', (t) async {
    final bridge = FakeBridge(
      contributions([
        plugin(
          'workflow',
          strip: [
            {'id': 'nodes', 'live': true, 'tappable': true},
          ],
        ),
      ]),
    );
    final (harness, session) = await open(t, bridge);
    expect(find.byKey(const ValueKey('pane-find-plugins')), findsOneWidget);
    push(bridge, 'nodes', 'First workflow');
    await pumpFrames(t);
    expect(t.widget<ComposerStrip>(lines).text, 'First workflow');
    expect(bridge.socket.sent.where((m) => m['t'] == 'sub' && m['id'] == 'nodes'), hasLength(1));
    await t.tap(lines);
    await pumpFrames(t);
    expect(bridge.invocations.single.scope, const DshGoScope(sessionId: 's1'));
    expect(bridge.invocations.single.surface, 'composer.strip');

    harness.controllers['s1']!.emit(idle);
    await pumpFrames(t);
    expect(lines, findsNothing);
    expect(find.text('First workflow'), findsOneWidget);
    harness.controllers['s1']!.emit(running);
    await pumpFrames(t);
    expect(lines, findsOneWidget);
    expect(bridge.socket.sent.where((m) => m['t'] == 'sub' && m['id'] == 'nodes'), hasLength(1));
    session.value = 's2';
    await t.pump();
    expect(lines, findsNothing);
    await pumpFrames(t);
    expect(bridge.socket.subOf('nodes')!['scope'], {'sessionId': 's2'});
    push(bridge, 'nodes', 'Second workflow');
    await pumpFrames(t);
    expect(t.widget<ComposerStrip>(lines).text, 'Second workflow');
    await t.tap(lines);
    await pumpFrames(t);
    expect(bridge.invocations.last.scope, const DshGoScope(sessionId: 's2'));

    final container = ProviderScope.containerOf(t.element(panel));
    await container
        .read(nativeSurfacePrefsProvider.notifier)
        .set(HostRef.local, 'workflow', NativeSurface.composerStrip, false);
    await pumpFrames(t);
    expect(lines, findsNothing);
    expect(find.byKey(const ValueKey('pane-find-plugins')), findsOneWidget);
  });

  testWidgets('a status line still opens its declared panel from the running conversation', (t) async {
    final bridge = FakeBridge(contributions([usagePlugin()]));
    bridge.views['dsh-go-example-usage/usage'] = const DshGoView(
      pkg: 'dsh-go-example-usage',
      id: 'usage',
      title: '用量',
      view: {'type': 'metric', 'label': '本对话', 'value': '¥0.42'},
    );
    await open(t, bridge);
    final editor = t.element(find.byType(NativePanelView));
    push(bridge, 'cost', '本对话 ¥0.42');
    await pumpFrames(t);
    expect(t.element(find.byType(NativePanelView)), same(editor), reason: 'the active panel keeps its form state');
    await t.tap(find.text('状态条'));
    await pumpFrames(t);
    await t.tap(lines);
    await pumpFrames(t);
    expect(t.widget<NativePanelPage>(find.byType(NativePanelPage)).sessionId, 's1');
    expect(bridge.invocations, isEmpty);
  });
}
