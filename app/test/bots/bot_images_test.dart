import 'dart:async';
import 'dart:convert';

import 'package:dsh_app/state/attachments.dart';
import 'package:dsh_app/state/bots_state.dart';
import 'package:dsh_app/ui/bots/bot_chat_page.dart';
import 'package:dsh_app/ui/chat/composer.dart';
import 'package:dsh_app/ui/chat/widgets/attachments.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/support/harness.dart';
import '../shell/golden_harness.dart' show goldenApp;
import 'room_continue_test.dart' show frames;
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final bytes = base64Decode(tinyPhoto.split(',').last);
  DraftAttachment image(String name) => DraftAttachment.sniff(name, bytes);
  late FakeDsBotTransport host;
  late FakePicker picker;
  late ProviderContainer container;
  Composer editor(WidgetTester tester) => tester.widget<Composer>(find.byType(Composer));

  Future<void> pump(WidgetTester tester, {bool supported = true, bool readOnly = false}) async {
    usePhoneView(tester);
    final team = sampleTeam(working: false)
      ..['imageLimits'] = {
        'maxImagesPerMessage': 2,
        'mediaTypes': ['image/png'],
      };
    if (readOnly) team['readOnly'] = 'other';
    host = FakeDsBotTransport(team: team)..helloOnFeed = false;
    if (supported) {
      host.handlers['hello'] = (_) => {
        ...host.helloAnswer(),
        'capabilities': ['send', 'send-images'],
      };
    }
    var serial = 0;
    host.handlers['stage-image'] = (_) => {'id': 'photo-${++serial}'};
    picker = FakePicker()..images = [image('cat.png'), image('dog.png'), image('bird.png')];
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        home: const BotChatPage(botId: 'b2'),
        overrides: [...dsBotOverrides(host), attachmentPickerProvider.overrideWithValue(picker)],
      ),
    );
    await frames(tester);
    container = ProviderScope.containerOf(tester.element(find.byType(Composer)));
  }

  Future<void> pick(WidgetTester tester) async {
    await tester.tap(find.byType(AttachButton));
    await frames(tester);
    expect(find.text('文件'), findsNothing);
    await tester.tap(find.text('相册'));
    await frames(tester);
    expect(picker.calls, ['images:2']);
    expect(editor(tester).hasAttachments, isTrue);
    expect(tester.widget<ComposerTray>(find.byType(ComposerTray)).items, picker.images.take(2));
  }

  List<Map<String, Object?>> calls(String endpoint) => [
    for (final (name, args) in host.calls)
      if (name == endpoint) args,
  ];

  for (final readOnly in [false, true]) {
    testWidgets('no photo entry on legacy or read-only hosts: readOnly=$readOnly', (tester) async {
      await pump(tester, supported: readOnly, readOnly: readOnly);
      expect(find.byType(AttachButton), findsNothing);
      if (!readOnly) {
        editor(tester).controller.text = 'old host';
        editor(tester).onSend();
        await frames(tester);
        expect(calls('send').single, {'sessionId': 'b2', 'text': 'old host'});
      }
      expect(calls('stage-image'), isEmpty);
    });
  }

  testWidgets('image-only send stages one picture per request and posts just the IDs', (tester) async {
    await pump(tester);
    await pick(tester);
    expect(calls('stage-image'), isEmpty);
    editor(tester).onSend();
    await frames(tester);
    expect(calls('stage-image'), [
      for (final name in ['cat.png', 'dog.png']) {'mediaType': 'image/png', 'data': base64Encode(bytes), 'name': name},
    ]);
    expect(calls('send').single, {
      'sessionId': 'b2',
      'text': '',
      'images': ['photo-1', 'photo-2'],
    });
    expect(editor(tester).hasAttachments, isFalse);
    expect(container.read(botChatProvider('b2')).pending.single.images, 2);
  });

  for (final failAt in ['stage-image', 'send']) {
    testWidgets('a failed $failAt keeps the draft and retry stages fresh references', (tester) async {
      await pump(tester);
      await pick(tester);
      final original = host.handlers[failAt]!;
      host.handlers[failAt] = (_) => throw const DshRemoteException('bot/refused', 'busy');
      editor(tester).controller.text = 'caption';
      editor(tester).onSend();
      await frames(tester);
      expect(calls('send'), hasLength(failAt == 'send' ? 1 : 0));
      expect(editor(tester).controller.text, 'caption');
      expect(editor(tester).hasAttachments, isTrue);
      expect(container.read(botChatProvider('b2')).pending, isEmpty);
      host.handlers[failAt] = original;
      editor(tester).onSend();
      await frames(tester);
      expect(calls('send').last, {
        'sessionId': 'b2',
        'text': 'caption',
        'images': failAt == 'send' ? ['photo-3', 'photo-4'] : ['photo-1', 'photo-2'],
      });
    });
  }

  testWidgets('the next gallery pick is limited to the last available image slot', (tester) async {
    await pump(tester);
    picker.images = [image('first.png')];
    await pick(tester);
    picker.images = [image('second.png'), image('extra.png')];
    await tester.tap(find.byType(AttachButton));
    await frames(tester);
    await tester.tap(find.text('相册'));
    await frames(tester);
    expect(picker.calls, ['images:2', 'images:1']);
    final tray = tester.widget<ComposerTray>(find.byType(ComposerTray));
    expect(tray.items.map((image) => image.name), ['first.png', 'second.png']);
  });

  test('a text echo with the same caption cannot settle a picture', () {
    final picture = DsBotPending('cat', DateTime(2026), images: 1);
    const text = DsBotItem(kind: DsBotItemKind.user, text: 'cat');
    const image = DsBotItem(kind: DsBotItemKind.user, text: 'cat', images: 1);
    expect(settlePending([picture], [text]), [picture]);
    expect(settlePending([picture], [image]), isEmpty);
  });

  testWidgets('a late failure cannot restore the old caption onto new photos', (tester) async {
    await pump(tester);
    final gate = Completer<Object?>();
    host.handlers['send'] = (_) => gate.future;
    await pick(tester);
    editor(tester).controller.text = 'old caption';
    editor(tester).onSend();
    await frames(tester);
    expect(calls('send'), hasLength(1));
    picker.calls.clear();
    picker.images = [image('replacement.png')];
    await pick(tester);
    gate.completeError(const DshRemoteException('bot/refused', 'busy'));
    await frames(tester);
    expect(editor(tester).controller.text, isEmpty);
    expect(tester.widget<ComposerTray>(find.byType(ComposerTray)).items, picker.images);
  });

  for (final change in ['part', 'readOnly', 'boot']) {
    testWidgets('never dispatch staged images to a changed target: $change', (tester) async {
      await pump(tester);
      final gate = Completer<Object?>();
      host.handlers['stage-image'] = (_) => gate.future;
      await pick(tester);
      editor(tester).onSend();
      await frames(tester);
      final other = sampleTeam(working: false);
      if (change == 'boot') {
        final originalApi = container.read(dsBotProvider.notifier).api;
        host.handlers['hello'] = (_) => {
          ...host.helloAnswer(),
          'boot': 'boot-2',
          'capabilities': ['send', 'send-images'],
        };
        host.emit('hello', {'api': 1, 'boot': 'boot-2', 'seq': 0, 'revision': 1});
        await frames(tester);
        expect(container.read(dsBotProvider).hello?.boot, 'boot-2');
        expect(container.read(dsBotProvider.notifier).api, isNot(same(originalApi)));
      } else if (change == 'part') {
        (other['bots'] as List).firstWhere((bot) => bot['id'] == 'b2')['sessionId'] = 'another';
      } else {
        other['readOnly'] = 'other';
      }
      if (change != 'boot') {
        host.handlers['state'] = (_) => other;
        await container.read(dsBotProvider.notifier).refresh();
      }
      gate.complete({'id': 'retired'});
      await frames(tester);
      expect(calls('stage-image'), hasLength(1));
      expect(calls('send'), isEmpty);
      if (change != 'readOnly') expect(editor(tester).hasAttachments, isFalse);
    });
  }
}
