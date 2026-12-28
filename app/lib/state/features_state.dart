import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connection_state.dart';
import 'models_state.dart' show modelSelectionScopeProvider;
import 'new_chat_modes.dart';
import 'read_list_identity.dart';
import 'sessions_state.dart';
import 'workspaces_state.dart';

/// The active host's DSH client, or null while not connected or on an agents-only host.
DshClient? _client(Ref ref) {
  final conn = ref.watch(activeConnectionProvider).value;
  return conn != null && conn.hasDsh ? conn.client : null;
}

/// Re-runs [ref]'s provider when the Host emits one of [events].
void _refreshOn(Ref ref, DshClient client, Set<String> events, {String? settingsNamespace}) {
  final sub = client.hostEvents.listen((event) {
    if (event is HostReadyEvent ||
        (event is SettingsUpdatedEvent && event.namespace == settingsNamespace) ||
        (event is UnknownHostEvent && events.contains(event.event))) {
      ref.invalidateSelf();
    }
  });
  ref.onDispose(() => unawaited(sub.cancel()));
}

// ── 自动化任务 ────────────────────────────────────────────────────────────────

/// Every automation task on the active host (`schedule/catalog`), refreshed
/// on `schedule/changed`. Null while not connected.
final schedulesProvider = FutureProvider.autoDispose<List<ScheduleTask>?>((ref) async {
  final client = _client(ref);
  if (client == null) return null;
  _refreshOn(ref, client, const {'schedule/changed'});
  final tasks = await client.scheduleCatalog();
  // Active first, then by next run; inactive ones by when they last ran.
  tasks.sort((a, b) {
    if (a.active != b.active) return a.active ? -1 : 1;
    final at = a.scheduledAt ?? DateTime(9999);
    final bt = b.scheduledAt ?? DateTime(9999);
    return a.active ? at.compareTo(bt) : bt.compareTo(at);
  });
  return tasks;
});

/// Delivered runs of one task, newest first (first page).
final scheduleHistoryProvider = FutureProvider.autoDispose.family<ScheduleHistory, ScheduleTask>((ref, task) async {
  final client = _client(ref);
  if (client == null) return const ScheduleHistory();
  return client.scheduleHistory(task);
});

// ── 后台任务 ──────────────────────────────────────────────────────────────────

/// A session's background jobs (`job/list`): the whole set on every change,
/// running ones first. The chat header and side panel watch it, so like the
/// header's schedules it waits for the Host to be ready (its ready event runs
/// this again) instead of opening a connection of its own.
final jobsProvider = StreamProvider.autoDispose.family<List<JobInfo>, String>((ref, sessionId) {
  final client = _client(ref);
  if (client == null) return const Stream.empty();
  _refreshOn(ref, client, const {});
  if (client.mux.state != DshConnectionState.connected) return const Stream.empty();
  return client.watchJobs(sessionId).map((jobs) {
    final sorted = [...jobs]
      ..sort((a, b) {
        if (a.live != b.live) return a.live ? -1 : 1;
        final at = a.startedAt ?? DateTime(0);
        final bt = b.startedAt ?? DateTime(0);
        return bt.compareTo(at);
      });
    return sorted;
  });
});

// ── 技能 ──────────────────────────────────────────────────────────────────────

const _skillEvents = {'skills/change', 'commands/change', 'plugin-manager/changed', 'agent-preset/selected'};

// skills/list requires an existing session. Keep only the most recent
// confirmed read, in memory, for the same connection and account.
typedef _SkillTarget = ({String cwd, String preset});

class _RecentSkills {
  ({_SkillTarget target, List<SkillInfo> skills})? last;
}

final _recentSkills = Provider<_RecentSkills?>((ref) {
  ref.watch(modelSelectionScopeProvider);
  final connection = ref.watch(readListLiveConnectionProvider);
  if (connection == null || ref.watch(readListIdentityProvider) == null) return null;
  _refreshOn(ref, connection.client, _skillEvents);
  return _RecentSkills();
});

_SkillTarget? _skillTarget(Ref ref, String sessionId) {
  final rows = ref.read(sessionsProvider).asData?.value;
  final row = rows?.where((s) => s.sessionId == sessionId).firstOrNull;
  // Session header.cwd is the original directory. A later workspace-root/change
  // can move it. Do not infer the current directory from that or a cold hint.
  if (row == null || row.isSubagent || row.projectionsKind != 'sequenced') return null;
  final cwd = row.projections.values['workingDirectory'];
  final preset = row.projections.agentPreset;
  if (cwd is! String || cwd.isEmpty || preset == null || preset.isEmpty) return null;
  return (cwd: cwd, preset: preset);
}

/// Read only what an open chat already confirmed. Never open a session or
/// use another project's skills to populate a new chat.
final recentSkillsForNewChatProvider = Provider.autoDispose<List<SkillInfo>>((ref) {
  if (!ref.exists(_recentSkills)) return const [];
  final last = ref.watch(_recentSkills)?.last;
  if (last == null) return const [];
  final connection = ref.watch(readListLiveConnectionProvider);
  final prefs = ref.watch(workspacePrefsProvider);
  if (connection == null || !prefs.loaded) return const [];
  final cwd = prefs.selected != null
      ? ref.watch(selectedWorkspaceProvider)?.path
      : connection.isLocal
      ? localWorkspaceDir
      : connection.workingDirectory ?? ref.watch(recentWorkspaceForNewChatProvider)?.path;
  if (cwd != last.target.cwd) return const [];
  final picked = ref.watch(pendingNewChatModesProvider.select((s) => s.preset));
  final presets = newChatPresets(ref.watch(agentPresetsProvider).asData?.value);
  final preset = picked == null ? defaultPreset(presets) : presets.where((p) => p.id == picked).firstOrNull;
  return preset?.id == last.target.preset && preset?.broken == null ? last.skills : const [];
});

/// Skills the user can call with `/name` in [sessionId], refreshed when
/// skill files or the Host command catalog change.
final skillsProvider = FutureProvider.autoDispose.family<List<SkillInfo>?, String>((ref, sessionId) async {
  final client = _client(ref);
  if (client == null) return null;
  // The skills page does not need to start a session list to seed a preview.
  final recent = ref.exists(sessionsProvider) ? ref.watch(_recentSkills) : null;
  if (recent == null) _refreshOn(ref, client, _skillEvents);
  final target = recent == null ? null : _skillTarget(ref, sessionId);
  final skills = await client.listSkills(sessionId);
  skills.sort((a, b) => a.name.compareTo(b.name));
  if (ref.mounted && recent != null && target != null && _skillTarget(ref, sessionId) == target) {
    recent.last = (target: target, skills: skills);
  }
  return skills;
});

// ── Agent 预设 ────────────────────────────────────────────────────────────────

/// Agent presets in the Host's order; refreshed when the default changes.
final agentPresetsProvider = FutureProvider.autoDispose<List<AgentPresetInfo>?>((ref) async {
  final client = _client(ref);
  if (client == null) return null;
  _refreshOn(ref, client, const {'agent-preset/selected'}, settingsNamespace: 'agent-preset-registry');
  return client.listAgentPresets();
});

/// One preset's YAML.
final agentPresetDocumentProvider = FutureProvider.autoDispose.family<AgentPresetDocument, String>((ref, id) async {
  final client = _client(ref);
  if (client == null) throw const DshClosedException('not connected');
  return client.readAgentPreset(id);
});

// ── 权限预设 ──────────────────────────────────────────────────────────────────

/// One selectable permission preset.
class PermissionOption {
  const PermissionOption(this.value, this.name, [this.description]);
  final String value;
  final String name;
  final String? description;
}

/// What the 权限 page shows: the presets, the session's current one and
/// the default for new sessions.
class PermissionState {
  const PermissionState({
    required this.options,
    required this.hostDefault,
    this.defaultOptions,
    this.current,
    this.defaultRevision,
    this.invalidDefault = false,
  });

  final List<PermissionOption> options;
  final List<PermissionOption>? defaultOptions;
  final bool invalidDefault;

  /// Effective default for new sessions (`permission.defaultPreset`, else
  /// the catalog's default).
  final String hostDefault;

  /// The session's preset (`permissions` projection); `custom` when it was
  /// changed outside the presets. Null without a session.
  final String? current;

  /// Revision of the `permission` settings namespace (for the write);
  /// null when the namespace is missing (read-only default).
  final int? defaultRevision;
}

/// Permission presets for [sessionId] (null = new chat: no current value).
final permissionStateProvider = FutureProvider.autoDispose.family<PermissionState?, String?>((ref, sessionId) async {
  final client = _client(ref);
  if (client == null) return null;
  _refreshOn(ref, client, const {'permission-presets/catalog-changed'}, settingsNamespace: 'permission');
  final section = await client.settingsSection('permission').catchError((Object _) => null);
  final stored = section?.value['defaultPreset'];
  final catalog = await client.permissionPresets().catchError((Object error) {
    // Previous app versions offered the session-only Auto preset as a default.
    // Keep the explicit reset available when that makes the catalog fail.
    if (stored == 'auto' &&
        error is DshRemoteException &&
        error.message.contains('permission: unknown default preset')) {
      return (
        options: <({String value, String name, String? description})>[],
        defaultOptions: <({String value, String name, String? description})>[],
        defaultPreset: 'auto',
      );
    }
    throw error;
  });
  final projections = sessionId == null ? null : await client.projections(sessionId).catchError((Object _) => null);
  return PermissionState(
    options: [for (final o in catalog.options) PermissionOption(o.value, o.name, o.description)],
    defaultOptions: [for (final o in catalog.defaultOptions) PermissionOption(o.value, o.name, o.description)],
    hostDefault: stored is String ? stored : catalog.defaultPreset,
    current: projections?.permissionPreset,
    defaultRevision: section?.writable == true ? section?.revision : null,
    invalidDefault: stored == 'auto' && catalog.options.isEmpty,
  );
});
