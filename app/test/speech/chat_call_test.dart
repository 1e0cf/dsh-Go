import 'dart:async';
import 'dart:typed_data';

import 'package:dsh_app/speech/call/chat_call.dart';
import 'package:dsh_app/speech/call/voice_call.dart';
import 'package:dsh_app/speech/speech_audio.dart';
import 'package:dsh_app/speech/speech_out.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';
import 'speech_fakes.dart';

class _Local extends ActiveHostController {
  @override
  HostRef build() => HostRef.local;
}

void main() {
  testWidgets('speech under an approval card stays a chat message', (tester) async {
    const question = UserQuestionRequest(
      eventId: 'access',
      sessionId: 'one',
      questions: [
        UserQuestion(id: 'confirm', question: '授权吗？', intent: {'kind': 'approval'}),
      ],
    );
    final harness = ChatHarness(
      session: 'one',
      states: {
        'one': const ChatState(loading: false, running: true, questions: [question]),
      },
      extra: [activeHostProvider.overrideWith(_Local.new)],
    );
    final container = ProviderContainer(overrides: harness.overrides);
    final conversation = ChatCallConversation(container, () async => 'one');
    try {
      expect(await conversation.send('稍等一下'), isTrue);
      final chat = harness.controllers['one']!;
      expect(chat.sent, ['稍等一下']);
      expect(chat.answers, isEmpty);
    } finally {
      conversation.dispose();
      container.dispose();
    }
  });

  for (final delayed in [false, true]) {
    testWidgets('the first send cannot end the next call turn (late failure: $delayed)', (tester) async {
      final harness = ChatHarness(session: 'one', extra: [activeHostProvider.overrideWith(_Local.new)]);
      final container = ProviderContainer(overrides: harness.overrides);
      final chat = container.read(chatProvider('one').notifier) as FakeChatController;
      final audio = FakeAudio();
      final cloud = FakeCloud();
      final out = FakeOut();
      final call = VoiceCallController(
        audio: audio,
        conversation: ChatCallConversation(container, () async => 'one'),
        recognizer: () async => cloud,
        voice: () => out,
        choices: () async => (bargeIn: true, speaker: true, spokenHint: null, pause: CallPause.normal),
      );
      Future<void> say(String text) async {
        cloud.text = text;
        audio.emit(const SpeechStart(over: false));
        audio.emit(Utterance(Uint8List(32044), const Duration(seconds: 1)));
        await tester.pump();
      }

      try {
        await call.start();
        final gate = Completer<bool>();
        if (delayed) chat.sendResult = gate.future;
        await say('第一句');
        await tester.pump(const Duration(minutes: 1));
        chat.sendResult = delayed ? null : gate.future;
        await say('第二句');
        expect(chat.sent, ['第一句', '第二句']);
        if (delayed) gate.complete(false);
        await tester.pump(const Duration(minutes: 1));
        expect(call.phase, CallPhase.thinking);
        expect(call.error, isNull);
        if (!delayed) gate.complete(true);
        await tester.pump();
        chat.emit(const ChatState(running: true));
        chat.emit(
          const ChatState(
            items: [AssistantChatItem(id: 'reply', text: '听到了', reasoning: '')],
          ),
        );
        await tester.pump();
        expect(out.added, ['听到了']);
        expect(out.finished, isTrue);
        out.emit(const SpeechOutDone());
        expect(call.phase, CallPhase.listening);
        expect(call.ended, isNull);
      } finally {
        call.dispose();
        container.dispose();
      }
    });
  }
}
