import 'package:dsh_client/dsh_client.dart';
import 'package:test/test.dart';

void main() {
  test('voice failure record becomes a visible notice without a user message', () {
    final transcript = ChatTranscript();
    final event = SessionLogEvent.fromJson({
      'seq': 5,
      'time': 1000,
      'type': 'plugin:voice-messages/failed',
      'data': {
        'voiceId': 'voice-1',
        'sessionId': 'session-1',
        'generation': 0,
        'code': 'invalid-audio',
        'message': 'ffmpeg rejected audio',
        'retryable': false,
        'attempts': 1,
        'attachment': {'attachmentId': 'sha256:abc', 'name': 'voice-message.wav', 'bytes': 1234},
        'durationSeconds': 12.5,
        'at': 1000,
      },
    });
    expect(event, isA<UnknownEvent>());
    transcript.apply(event);
    expect(transcript.items.whereType<UserChatItem>(), isEmpty);
    final notice = transcript.items.single as NoticeChatItem;
    expect(notice.kind, 'voice-failed');
    expect(notice.voiceId, 'voice-1');
    expect(notice.text, contains('invalid-audio'));
    expect(notice.text, contains('ffmpeg rejected audio'));
    expect(notice.text, contains('voice-message.wav'));
    expect(notice.text, contains('12.5s'));
  });

  test('voice job JSON parses attachment, error, and terminal status', () {
    final job = VoiceMessageJob.fromJson({
      'voiceId': 'voice-2',
      'sessionId': 'session-1',
      'requestId': 'req-1',
      'status': 'failed',
      'generation': 1,
      'attachment': {'attachmentId': 'sha256:def', 'name': 'note.m4a', 'bytes': 42},
      'format': 'mov,mp4,m4a',
      'durationSeconds': 3.2,
      'noticeState': 'delivered',
      'attempts': 2,
      'maxAttempts': 3,
      'error': {'code': 'service-error', 'message': 'provider failed', 'retryable': true},
      'createdAt': 10,
      'updatedAt': 20,
    });
    expect(job, isNotNull);
    expect(job!.voiceId, 'voice-2');
    expect(job.attachment.attachmentId, 'sha256:def');
    expect(job.attachment.name, 'note.m4a');
    expect(job.failure?.code, 'service-error');
    expect(job.failure?.retryable, isTrue);
    expect(job.terminal, isTrue);
    expect(job.failed, isTrue);
    expect(VoiceMessageJob.fromJson({'voiceId': '', 'sessionId': 's'}), isNull);
  });
}
