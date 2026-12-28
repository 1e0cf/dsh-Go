part of 'drawer_view_state.dart';

/// Only run while a folder opts in. Wait for both live lists: a workspace
/// edge can precede the session itself, or arrive after its first message.
final drawerWorkspaceFilingProvider = Provider.autoDispose<void>((ref) {
  if (!ref.watch(drawerViewProvider.select((view) => view.folders.any((f) => f.autoFile != null)))) return;
  final chats = _workspaceChats(ref);
  if (chats == null) return;
  final (:rows, :registry) = chats;
  final bot = ref.watch(dsBotSessionFilterProvider);
  final host = ref.watch(activeHostProvider);
  final visible = {
    for (final s in rows)
      if (!bot(host, s.sessionId)) s.sessionId,
  };
  unawaited(ref.read(drawerViewProvider.notifier)._fileNewChats(registry, visible));
});

extension DrawerWorkspaceFiling on DrawerViewController {
  /// One destination per workspace. Changing or removing a rule never moves
  /// existing members. A manually moved chat stays wherever the person put it.
  Future<void> linkWorkspace(String folderId, Workspace? workspace, {bool Function()? isCurrent}) => _update((view) {
    final folder = view.byId(folderId);
    if (folder == null || folder.autoFile?.id == workspace?.workspaceId) return view;
    final rule = workspace == null ? null : (id: workspace.workspaceId, seen: workspace.sessionIds.toSet());
    return view.copyWith(
      folders: [
        for (final f in view.folders)
          if (f.id == folderId)
            f.copyWith(autoFile: () => rule)
          else if (rule != null && f.autoFile?.id == rule.id)
            f.copyWith(autoFile: () => null)
          else
            f,
      ],
    );
  }, isCurrent: isCurrent);

  Future<void> _fileNewChats(WorkspacesState registry, Set<String> visible) => _update((view) {
    final occupied = view.folderOf.keys.toSet();
    final folders = [...view.folders];
    var changed = false;
    for (final (i, folder) in view.folders.indexed) {
      final rule = folder.autoFile;
      if (rule == null) continue;
      final workspace = registry.byId(rule.id);
      if (workspace == null) continue;
      final fresh = {
        for (final id in workspace.sessionIds)
          if (visible.contains(id) && !rule.seen.contains(id)) id,
      };
      if (fresh.isEmpty) continue;
      changed = true;
      folders[i] = folder.copyWith(
        autoFile: () => (id: rule.id, seen: {...rule.seen, ...fresh}),
        sessionIds: [...fresh.where(occupied.add), ...folder.sessionIds],
      );
    }
    return changed ? view.copyWith(folders: folders) : view;
  });
}
