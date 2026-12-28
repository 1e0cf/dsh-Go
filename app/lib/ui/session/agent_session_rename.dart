import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/agent_backend_state.dart';
import '../workspace/text_prompt.dart';

AgentLiveSession? _target(AgentChatView view) => view.connected && view.capabilities.rename ? view.session : null;

/// Both the drawer action menu and the text prompt may outlive the opened
/// session. A replacement client can even have an identical session key.
Future<void> Function()? agentRenameAction(BuildContext context, WidgetRef ref) {
  final session = ref.watch(agentChatProvider.select(_target));
  if (session == null) return null;
  final scope = ref.watch(agentHistoryScopeProvider);
  if (scope.client == null) return null;

  bool current() =>
      context.mounted &&
      ref.read(agentHistoryScopeProvider) == scope &&
      identical(_target(ref.read(agentChatProvider)), session);

  return () async {
    if (!current()) return;
    final title = await showTextPrompt(
      context,
      title: context.l10n.commonRename,
      initial: ref.read(agentChatProvider).title?.trim() ?? '',
      maxLength: 80,
    );
    if (title == null || title.isEmpty || !current()) return;
    await ref.read(agentChatProvider.notifier).renameSession(title);
  };
}
