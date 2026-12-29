# Voice messages on DSH Go

Long voice messages can be uploaded to a DSH Host that runs the
`dsh-voice-messages` server plugin. The Host stores the original recording,
transcribes it asynchronously through its configured speech provider, and
delivers the transcript into the session as an ordinary user message with the
audio attachment. Terminal failures stay visible in the chat as a durable
notice record and never wake the agent.

## Transport

DSH Go already talks to DSH directly through `DshClient`:

* local engine and SSH hosts use `DshHttpCarrier` / `DshConnection` (the SSH
  host link forwards a local port to the remote `dsh web` and logs in with the
  session cookie);
* the encrypted Remote Relay carrier (`RemoteTunnelCarrier`) exposes only its
  fixed RPC allow-list and cannot call arbitrary HTTP routes.

The voice-messages feature therefore uses `DshHttpCarrier` only. No mobile
gateway is involved, and a Remote Relay host stays on the legacy `speech/*`
Remote / dictation path. The client probes the plugin with
`GET /api/voice-messages/list?limit=1` once per Host client generation; a 404
(or any refusal) keeps the legacy path.

## Server routes

All routes are authenticated exact Fetch routes on the shared `/api` channel
(owner cookie/session). Responses are HTTP 200 JSON envelopes
`{ "ok": true, "value": ... }` or `{ "ok": false, "error": { code, message, details } }`.

| Route | Method | Query | Purpose |
| --- | --- | --- | --- |
| `/api/voice-messages/upload` | POST | `sessionId` (required), `voiceId?`, `requestId?`, `name?`, `language?`, `providerId?` | Raw audio body (`content-type: application/octet-stream`), up to 900 s and 256 MiB; returns the queued job snapshot. |
| `/api/voice-messages/job` | GET | `voiceId` | One job snapshot. |
| `/api/voice-messages/list` | GET | `sessionId?`, `status?`, `limit?` | Jobs newest first. |
| `/api/voice-messages/retry` | POST | `voiceId` | Restart a failed/cancelled job with its retained audio. |
| `/api/voice-messages/cancel` | POST | `voiceId` | Cancel a pending/transcribing job. |

`packages/dsh_client/lib/src/voice_messages_api.dart` exposes the typed wrapper:
`voiceMessagesAvailable()`, `submitVoiceMessage()`, `voiceMessageJob()`,
`listVoiceMessages()`, `retryVoiceMessage()`, and `cancelVoiceMessage()` on
`DshClient`. Upload generates a `requestId` for server-side idempotency.

## Composer behavior

When the connected Host serves the plugin, a session is selected, the selected
voice mode is `VoiceMode.engine` (the explicit host-recognizer choice; the
per-host opt-in for a remote host), and the recording bridge is usable:

1. The composer's microphone action records a WAV (native recorder allows up
   to 900 s; the client asks for 899 s to stay under the server cap) without
   touching the composer draft.
2. On stop, the client uploads the recording to the current session and polls
   the job until it is terminal. The cancel key while transcribing cancels the
   server job; going to the background keeps an already-uploaded job running.
3. A successful job delivers a normal `user/message` with the transcript text
   and audio attachment; session follow shows it in the chat and the agent
   handles it normally.
4. A terminal failure appends `plugin:voice-messages/failed` to the session
   log. `ChatTranscript` maps that record to a `NoticeChatItem` of kind
   `voice-failed` with the error code/message and audio file name. It does not
   create a user message or start a turn. The notice row offers Retry, which
   calls `POST /api/voice-messages/retry` and starts a new job generation; a
   later success arrives as a new transcript user message.
5. If the plugin is absent, the Host is a relay, the session is not ready, or
   the user selected another voice mode (auto, system, cloud, DeepSeek), the existing dictation
   behavior (speech Remote or phone/cloud recognition inserted into the draft)
   remains unchanged.

The plugin record is an ignorable DSH plugin record, outside the
model-visible surface; the audio and transcript remain on the Host, and the
recording is sent only over the existing Host connection (SSH/local engine).
Transcription runs on the Host with its selected speech provider.

## Manual test checklist

* Build the app and connect to a Host that has the plugin enabled.
* Long-press the microphone and record more than two minutes (up to about
  15 minutes), then release. While the job runs the composer shows the
  transcribing state; when finished the transcript appears in the chat as a
  user message with an audio file card, and the agent responds.
* Send a short voice message.
* Force a terminal failure (for example disable the Host speech provider or
  break its network while the job is queued). Confirm the chat shows a
  failure notice row with the audio file name and a Retry action, no assistant
  reply/turn is started, and Retry after restoring the provider delivers the
  transcript.
* Reopen the app and the session: the failure notice and audio reference are
  still in history.
* Connect to an older Host without the plugin, or use a Remote Relay host:
  dictation into the draft still works as before.
