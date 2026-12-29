/// Server-side long voice messages (`dsh-voice-messages` plugin).
///
/// The plugin exposes five authenticated exact Fetch routes on the shared
/// `/api` channel. They are reachable only over the HTTP carrier
/// ([DshHttpCarrier]): the on-device engine and SSH/forwarded hosts use it,
/// while the encrypted Remote Relay carrier has a fixed RPC allow-list and
/// keeps using the legacy `speech/*` Remote instead.
library;

import 'dart:typed_data';

import 'carrier.dart';
import 'connection.dart';
import 'errors.dart';
import 'json.dart';
import 'models.dart' show FileAttachment;

/// Why a queued voice message failed.
class VoiceMessageFailure {
  const VoiceMessageFailure({required this.code, required this.message, required this.retryable});

  static VoiceMessageFailure? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return VoiceMessageFailure(
      code: asString(map['code']) ?? 'service-error',
      message: asString(map['message']) ?? 'Voice message transcription failed',
      retryable: map['retryable'] == true,
    );
  }

  final String code;
  final String message;
  final bool retryable;
}

/// Snapshot of one durable voice-message job.
class VoiceMessageJob {
  const VoiceMessageJob({
    required this.voiceId,
    required this.sessionId,
    required this.status,
    required this.generation,
    required this.attachment,
    required this.format,
    required this.durationSeconds,
    this.requestId,
    this.transcript,
    this.failure,
    this.noticeState = 'none',
    this.attempts = 0,
    this.maxAttempts = 0,
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  static VoiceMessageJob? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    final voiceId = asString(map['voiceId']);
    final sessionId = asString(map['sessionId']);
    if (voiceId == null || voiceId.isEmpty || sessionId == null || sessionId.isEmpty) return null;
    return VoiceMessageJob(
      voiceId: voiceId,
      sessionId: sessionId,
      requestId: asString(map['requestId']),
      status: asString(map['status']) ?? 'queued',
      generation: asInt(map['generation']) ?? 0,
      attachment: FileAttachment.fromJson(map['attachment']),
      format: asString(map['format']) ?? '',
      durationSeconds: asNum(map['durationSeconds'])?.toDouble() ?? 0,
      transcript: asString(map['transcript']),
      failure: VoiceMessageFailure.fromJson(map['error']),
      noticeState: asString(map['noticeState']) ?? 'none',
      attempts: asInt(map['attempts']) ?? 0,
      maxAttempts: asInt(map['maxAttempts']) ?? 0,
      createdAt: asInt(map['createdAt']) ?? 0,
      updatedAt: asInt(map['updatedAt']) ?? 0,
    );
  }

  final String voiceId;
  final String sessionId;
  final String? requestId;

  /// `queued`, `transcribing`, `transcribed`, `delivering`, `delivered`,
  /// `failed` or `cancelled`.
  final String status;
  final int generation;
  final FileAttachment attachment;
  final String format;
  final double durationSeconds;

  /// Trimmed transcript once one exists.
  final String? transcript;
  final VoiceMessageFailure? failure;
  final String noticeState;
  final int attempts;
  final int maxAttempts;
  final int createdAt;
  final int updatedAt;

  /// No further state changes are expected for this job.
  bool get terminal => status == 'delivered' || status == 'failed' || status == 'cancelled';

  /// A transcript was delivered to the session as a user message.
  bool get delivered => status == 'delivered';

  /// A terminal failure whose client-visible notice is ready.
  bool get failed => status == 'failed';
}

const _voiceMessagesBase = '/api/voice-messages';

/// Convenience entry points backed by the plugin's exact HTTP routes.
extension VoiceMessagesApi on DshClient {
  DshHttpCarrier? get _voiceHttp {
    final current = carrier;
    return current is DshHttpCarrier ? current : null;
  }

  /// Whether this client's carrier can reach the plugin's exact HTTP routes.
  /// (A relay carrier cannot; the feature stays unavailable there.)
  bool get supportsVoiceMessages => _voiceHttp != null;

  /// Probes whether the connected Host serves the voice-messages plugin.
  /// Only an HTTP 200 `{ok: true}` envelope counts; a 404 from an older Host
  /// (or any refusal) leaves the caller on the legacy speech path.
  Future<bool> voiceMessagesAvailable({Duration timeout = const Duration(seconds: 5)}) async {
    final http = _voiceHttp;
    if (http == null) return false;
    try {
      final response = await http.connection.get(
        '$_voiceMessagesBase/list',
        query: const {'limit': '1'},
        followRedirects: false,
        timeout: timeout,
        maxResponseBytes: 64 * 1024,
      );
      if (response.statusCode != 200) return false;
      final envelope = asMap(tryDecodeJson(response.text));
      return envelope?['ok'] == true;
    } on Object {
      return false;
    }
  }

  /// Uploads one original audio recording (any ffmpeg-decodable format; the
  /// app records canonical 16 kHz mono PCM16 WAV) and returns its queued job.
  /// The exact original bytes are persisted by the Host before transcription
  /// starts; the Host later delivers a transcript user message or a
  /// client-visible failure notice without waking the agent on failure.
  Future<VoiceMessageJob> submitVoiceMessage({
    required String sessionId,
    required Uint8List audio,
    String? name,
    String? language,
    String? providerId,
    String? voiceId,
    String? requestId,
    DshHttpAbort? abort,
    Duration timeout = const Duration(minutes: 30),
  }) async {
    final http = _voiceHttp;
    if (http == null) {
      throw const DshProtocolException('voice-messages require the HTTP carrier');
    }
    final response = await http.connection.postBytes(
      '$_voiceMessagesBase/upload',
      audio,
      query: {
        'sessionId': sessionId,
        'requestId': requestId ?? uuidV4(),
        if (name != null && name.isNotEmpty) 'name': name,
        if (language != null && language.isNotEmpty) 'language': language,
        if (providerId != null && providerId.isNotEmpty) 'providerId': providerId,
        if (voiceId != null && voiceId.isNotEmpty) 'voiceId': voiceId,
      },
      contentType: 'application/octet-stream',
      followRedirects: false,
      timeout: timeout,
      maxResponseBytes: 1024 * 1024,
      abort: abort,
    );
    return _voiceJobFromResponse(response, 'voice-messages/upload');
  }

  /// Reads one job snapshot; null when the plugin or job does not exist.
  Future<VoiceMessageJob?> voiceMessageJob(
    String voiceId, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final value = await _voiceRequest(
      'GET',
      '$_voiceMessagesBase/job',
      query: {'voiceId': voiceId},
      timeout: timeout,
      notFoundIsNull: true,
    );
    return value == null ? null : VoiceMessageJob.fromJson(value);
  }

  /// Lists jobs (newest first), optionally filtered to one session/status.
  Future<List<VoiceMessageJob>> listVoiceMessages({
    String? sessionId,
    String? status,
    int? limit,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final value = await _voiceRequest(
      'GET',
      '$_voiceMessagesBase/list',
      query: {
        if (sessionId != null && sessionId.isNotEmpty) 'sessionId': sessionId,
        if (status != null && status.isNotEmpty) 'status': status,
        if (limit != null) 'limit': '$limit',
      },
      timeout: timeout,
    );
    final list = asListOrEmpty(value);
    return [
      for (final entry in list)
        if (VoiceMessageJob.fromJson(entry) case final job?) job,
    ];
  }

  /// Restarts a failed or cancelled job with its retained original audio;
  /// a new generation can deliver a fresh transcript user message.
  Future<VoiceMessageJob> retryVoiceMessage(
    String voiceId, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final value = await _voiceRequest(
      'POST',
      '$_voiceMessagesBase/retry',
      query: {'voiceId': voiceId},
      timeout: timeout,
    );
    return _requireVoiceJob(value, 'voice-messages/retry');
  }

  /// Cancels a queued/transcribing job; retained audio remains stored.
  Future<VoiceMessageJob> cancelVoiceMessage(
    String voiceId, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final value = await _voiceRequest(
      'POST',
      '$_voiceMessagesBase/cancel',
      query: {'voiceId': voiceId},
      timeout: timeout,
    );
    return _requireVoiceJob(value, 'voice-messages/cancel');
  }

  Future<Object?> _voiceRequest(
    String method,
    String path, {
    Map<String, String>? query,
    required Duration timeout,
    bool notFoundIsNull = false,
  }) async {
    final http = _voiceHttp;
    if (http == null) {
      throw const DshProtocolException('voice-messages require the HTTP carrier');
    }
    final response = method == 'POST'
        ? await http.connection.postBytes(
            path,
            const <int>[],
            query: query,
            contentType: 'application/octet-stream',
            followRedirects: false,
            timeout: timeout,
            maxResponseBytes: 1024 * 1024,
          )
        : await http.connection.get(
            path,
            query: query,
            followRedirects: false,
            timeout: timeout,
            maxResponseBytes: 1024 * 1024,
          );
    if (response.statusCode == 404 && notFoundIsNull) return null;
    if (response.statusCode == 404) {
      throw DshHttpException(404, '$path is not served by this Host', body: response.text);
    }
    if (response.statusCode != 200) {
      throw DshHttpException(response.statusCode, '$path failed', body: response.text);
    }
    final envelope = asMap(tryDecodeJson(response.text));
    if (envelope == null) throw DshProtocolException('$path: invalid JSON response');
    if (envelope['ok'] == true) return envelope['value'];
    final error = asMapOrEmpty(envelope['error']);
    if (notFoundIsNull && asString(error['code']) == 'voice/not-found') return null;
    throw DshRemoteException.fromJson(error);
  }

  VoiceMessageJob _voiceJobFromResponse(DshHttpResponse response, String endpoint) {
    if (response.statusCode != 200) {
      throw DshHttpException(response.statusCode, '$endpoint failed', body: response.text);
    }
    final envelope = asMap(tryDecodeJson(response.text));
    if (envelope == null) throw DshProtocolException('$endpoint: invalid JSON response');
    if (envelope['ok'] != true) throw DshRemoteException.fromJson(envelope['error']);
    return _requireVoiceJob(envelope['value'], endpoint);
  }
}

VoiceMessageJob _requireVoiceJob(Object? value, String endpoint) {
  final job = VoiceMessageJob.fromJson(value);
  if (job == null) throw DshProtocolException('$endpoint: invalid job response');
  return job;
}
