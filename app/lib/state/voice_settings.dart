import 'dart:convert';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'android_features.dart';
import 'connection_state.dart';
import 'hosts_state.dart';

/// How 语音输入 listens. [deepseek]: DeepSeek's recognizer (the signed-in account or
/// the API key); [cloud]: an OpenAI-compatible service set up in 设置 › 语音; auto
/// uses DeepSeek's when someone can pay for it, else as before.
enum VoiceMode { auto, deepseek, system, engine, cloud }

/// How a recorded voice message is sent for the active host.
///
/// [standard] is the default: the chosen [VoiceMode] recognizes the recording
/// and inserts text into the composer (or the cloud/system path). [custom]
/// sends the recording to the host's voice-messages plugin as a long voice
/// message and never falls back to [standard].
enum VoicePath { standard, custom }

/// Remote hosts whose DSH engine can recognize speech for this phone.
///
/// On iOS the settings page only offers `System` and (while such a host is
/// connected) `Voice model`; the latter sends recordings to that host over the
/// existing SSH/relay connection. Selecting it is an explicit per-host opt-in:
/// [VoiceSettingsController.remoteOptInKey] remembers that host, while the local
/// [VoiceSettingsController.preferenceKey] stays independent. Choosing another
/// mode while the opted-in host is active revokes the remote opt-in.
bool isRemoteVoiceHostKind(HostKind kind) => kind == HostKind.ssh || kind == HostKind.relay;

bool isRemoteVoiceHost(HostRef host) => isRemoteVoiceHostKind(host.kind);

/// [mode] as it works on HarmonyOS's own engine, which has no voice model: one
/// chosen for a remote host's recognizer is automatic here.
VoiceMode voiceModeOnHarmonyLocal(VoiceMode mode) => mode == VoiceMode.engine ? VoiceMode.auto : mode;

/// HarmonyOS, talking to its own engine, which has no voice model.
final harmonyLocalVoiceProvider = Provider<bool>(
  (ref) => ref.watch(operatingSystemProvider) == 'ohos' && ref.watch(activeHostProvider).isLocal,
);

class VoiceSettingsController extends Notifier<VoiceMode> {
  static const preferenceKey = 'voice_recognition_mode';

  /// The remote host explicitly allowed to recognize this phone's dictation.
  /// Kept separate from [preferenceKey]: a local engine choice is not consent
  /// to send recordings to whichever remote host happens to be connected.
  static const remoteOptInKey = 'voice_recognition_remote_host';
  late Future<void> _loaded;
  VoiceMode _saved = VoiceMode.auto;
  DshClient? _remote;
  HostRef? _remoteOptIn;
  ProviderSubscription<HostRef>? _hostChanges;
  ProviderSubscription<AsyncValue<HostConnection?>>? _connectionChanges;

  // A phone/SSH preference is not permission to send audio to a Remote Host.
  bool allowsRemote(DshClient client) =>
      ref.mounted && identical(client, _remote) && identical(client, ref.read(activeConnectionProvider).value?.client);

  // Explicitly selecting this Host can replace an inherited engine preference.
  @override
  bool updateShouldNotify(VoiceMode previous, VoiceMode next) => previous != next || next == VoiceMode.engine;

  @override
  VoiceMode build() {
    _loaded = _load();
    return VoiceMode.auto;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      final stored = prefs.getString(preferenceKey);
      _saved = VoiceMode.values.firstWhere((mode) => mode.name == stored, orElse: () => VoiceMode.auto);
      final opted = HostRef.decode(prefs.getString(remoteOptInKey));
      if (!opted.isLocal) _remoteOptIn = opted;
      state = _saved;
      if (_remoteOptIn != null) _watchRemoteOptIn();
    } catch (_) {
      // Unreadable preferences: stay on auto for this run.
    }
  }

  Future<VoiceMode> ready() async {
    await _loaded;
    return ref.mounted ? state : VoiceMode.auto;
  }

  Future<void> setMode(VoiceMode mode, {DshClient? remote}) async {
    await _loaded;
    if (!ref.mounted) return;
    final host = ref.read(activeHostProvider);
    if (remote != null && mode == VoiceMode.engine) {
      if (host.isLocal || !identical(ref.read(activeConnectionProvider).value?.client, remote)) return;
      // An explicit selection for this host is remembered; the local engine
      // preference stays untouched so another remote host still needs opt-in.
      _remoteOptIn = host;
      _remote = remote;
      _watchRemoteOptIn();
      state = mode;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(remoteOptInKey, host.encode());
      return;
    }
    if (mode != VoiceMode.engine && host == _remoteOptIn) {
      _remoteOptIn = null;
      _remote = null;
      _connectionChanges?.close();
      _connectionChanges = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(remoteOptInKey);
    } else if (host != _remoteOptIn) {
      _remote = null;
    }
    _saved = mode;
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(preferenceKey, mode.name);
  }

  void _watchRemoteOptIn() {
    // Even a weak listener registers a connection for ref.exists. Tavern must
    // not start the local runtime just by checking microphone settings.
    _hostChanges ??= ref.listen(activeHostProvider, (_, _) => _syncRemoteOptIn(), weak: true);
    _syncRemoteOptIn();
  }

  void _syncRemoteOptIn() {
    if (!ref.mounted) return;
    final optIn = _remoteOptIn;
    if (optIn == null) return;
    if (ref.read(activeHostProvider) != optIn) {
      _connectionChanges?.close();
      _connectionChanges = null;
      if (_remote != null) {
        _remote = null;
        if (state == VoiceMode.engine) state = _saved;
      }
      return;
    }
    _connectionChanges ??= ref.listen(activeConnectionProvider, (_, _) => _syncRemoteConnection(), weak: true);
    _syncRemoteConnection();
  }

  void _syncRemoteConnection() {
    if (!ref.mounted) return;
    final optIn = _remoteOptIn;
    if (optIn == null || ref.read(activeHostProvider) != optIn) return;
    final client = ref.read(activeConnectionProvider).value?.client;
    if (client == null) {
      if (_remote != null) {
        _remote = null;
        if (state == VoiceMode.engine) state = _saved;
      }
      return;
    }
    _remote = client;
    state = VoiceMode.engine;
  }
}

final voiceSettingsProvider = NotifierProvider<VoiceSettingsController, VoiceMode>(VoiceSettingsController.new);

/// Hosts whose DSH connection exposes the shared HTTP channel where the
/// voice-messages plugin routes live. A Remote Relay host has a fixed RPC
/// allow-list and stays on the default path.
bool supportsCustomVoicePath(HostKind kind) => kind == HostKind.local || kind == HostKind.ssh;

/// Explicit per-host voice message path. The default is [VoicePath.standard];
/// [VoicePath.custom] is stored only for the hosts the person picked, never
/// inferred from what a host happens to support.
class VoicePathController extends Notifier<VoicePath> {
  static const preferenceKey = 'voice_message_path_custom_hosts';
  late Future<void> _loaded;
  final Set<String> _customHosts = {};
  ProviderSubscription<HostRef>? _hostChanges;

  @override
  VoicePath build() {
    _loaded = _load();
    return VoicePath.standard;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      final raw = prefs.getString(preferenceKey);
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is List) _customHosts.addAll(decoded.whereType<String>());
      }
      _syncHost();
      _hostChanges ??= ref.listen(activeHostProvider, (_, _) => _syncHost(), weak: true);
    } catch (_) {
      // Unreadable preferences: the standard path for this run.
    }
  }

  void _syncHost() {
    if (!ref.mounted) return;
    final host = ref.read(activeHostProvider);
    final next = _customHosts.contains(host.encode()) ? VoicePath.custom : VoicePath.standard;
    if (state != next) state = next;
  }

  Future<VoicePath> ready() async {
    await _loaded;
    return ref.mounted ? state : VoicePath.standard;
  }

  Future<void> setPath(VoicePath path) async {
    await _loaded;
    if (!ref.mounted) return;
    final host = ref.read(activeHostProvider);
    if (path == VoicePath.custom) {
      _customHosts.add(host.encode());
    } else {
      _customHosts.remove(host.encode());
    }
    state = path;
    try {
      final prefs = await SharedPreferences.getInstance();
      final hosts = _customHosts.toList()..sort();
      await prefs.setString(preferenceKey, jsonEncode(hosts));
    } catch (_) {
      // Kept for this run only.
    }
  }

  bool isCustomFor(HostRef host) => _customHosts.contains(host.encode());
}

final voicePathProvider = NotifierProvider<VoicePathController, VoicePath>(VoicePathController.new);
