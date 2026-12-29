// Destination for regular shares and “Open with” files in the native chat.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/draft_store.dart';
import '../../state/sessions_state.dart';
import '../common/app_sheet.dart';
import '../common/list_page_row.dart';
import '../common/sheet_title_bar.dart';
import '../theme/app_icons.dart';
import 'sessions_drawer.dart' show sessionTitle;

typedef ShareDestination = ({ChatDraftOwner owner, String? session});

/// A null result means dismissed. A destination with no session means 新对话.
Future<ShareDestination?> chooseShareChat(BuildContext context) =>
    showAppSheet<ShareDestination>(context, heightFactor: 0.65, builder: (_) => const _ShareChatSheet());

class _ShareChatSheet extends ConsumerWidget {
  const _ShareChatSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final owner = ref.watch(chatDraftOwnerProvider);
    final current = ref.watch(currentSessionProvider);
    // The drawer's list already excludes archived chats, subagents and companions.
    final sessions = ref.watch(sessionsProvider);
    final other = sessions.asData?.value.where((s) => s.sessionId != current).toList() ?? const [];
    void choose(String? session) => Navigator.pop(context, (owner: owner, session: session));

    return Column(
      children: [
        SheetTitleBar(l10n.shellChooseShareChatTitle, maxLines: 2),
        if (sessions.isLoading) const LinearProgressIndicator(),
        Expanded(
          child: ListView.builder(
            itemCount: other.length + (current == null ? 1 : 2),
            itemBuilder: (context, index) {
              if (index == 0) {
                return ListPageRow(icon: AppIcons.newChat, title: l10n.commonNewChat, onTap: () => choose(null));
              }
              if (index == 1 && current != null) {
                return ListPageRow(icon: AppIcons.chat, title: l10n.featuresCurrentChat, onTap: () => choose(current));
              }
              final session = other[index - (current == null ? 1 : 2)];
              return ListPageRow(
                icon: AppIcons.chat,
                title: sessionTitle(session),
                titleMaxLines: 2,
                onTap: () => choose(session.sessionId),
              );
            },
          ),
        ),
      ],
    );
  }
}
