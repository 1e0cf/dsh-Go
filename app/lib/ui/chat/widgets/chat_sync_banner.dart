import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/attachments.dart';
import '../../../state/chat_state.dart';
import 'notice_row.dart';

/// Listen here so receiving a chunk doesn't rebuild the whole chat.
class ChatSyncBanner extends ConsumerWidget {
  const ChatSyncBanner({super.key, required this.sessionId, this.onReconnect});

  final String sessionId;
  final VoidCallback? onReconnect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sync = ref.watch(
      chatProvider(sessionId)
          .select((s) => (progress: s.syncProgress, lost: s.streamLost, error: s.syncError, retrying: s.resyncing)),
    );
    final progress = sync.progress;
    if (progress != null && progress.transfer != null) {
      return _ReceivingSnapshot(
        progress: progress,
        cancel: () => ref.read(chatProvider(sessionId).notifier).cancelSync(progress.epoch),
        retry: () => unawaited(ref.read(chatProvider(sessionId).notifier).resync(stalled: progress)),
      );
    }
    // A failed transport may no longer have a client to resync. Keep the
    // transfer cancel action above, and return to normal sync once connected.
    if (onReconnect case final reconnect?) {
      return ErrorBanner(
        info: true,
        message: l10n.chatDisconnected,
        action: (label: l10n.remoteReconnect, onPressed: reconnect),
      );
    }
    final retry = progress?.retry ?? 0;
    return ErrorBanner(
      maxLines: null,
      info: !sync.lost,
      message: sync.lost
          ? sync.error ?? l10n.stateChatSyncInterrupted
          : retry > 0
          ? l10n.stateChatSyncRetrying(retry)
          : l10n.stateChatSynchronizing,
      action: sync.retrying
          ? null
          : (
              label: l10n.stateChatSyncRetry,
              onPressed: () => unawaited(ref.read(chatProvider(sessionId).notifier).resync()),
            ),
    );
  }
}

class _ReceivingSnapshot extends StatefulWidget {
  const _ReceivingSnapshot({required this.progress, required this.cancel, required this.retry});
  final SessionSyncEvent progress;
  final VoidCallback cancel;
  final VoidCallback retry;

  @override
  State<_ReceivingSnapshot> createState() => _ReceivingSnapshotState();
}

class _ReceivingSnapshotState extends State<_ReceivingSnapshot> {
  Timer? _timer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _measureWait();
  }

  @override
  void didUpdateWidget(_ReceivingSnapshot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.progress != oldWidget.progress) _measureWait();
  }

  void _measureWait() {
    _timer?.cancel();
    _slow = false;
    // A completed transfer may still be waiting for history repair.
    _timer = Timer(const Duration(seconds: 10), () => setState(() => _slow = true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final progress = widget.progress;
    final p = progress.transfer!;
    final done = p.receivedChunks == p.totalChunks;
    final text = [
      if (progress.retry > 0) l10n.stateChatSyncRetrying(progress.retry),
      done ? l10n.stateChatSyncPreparing : l10n.stateChatSyncReceiving(p.receivedChunks, p.totalChunks),
      '${formatBytes(p.receivedBytes)} / ${formatBytes(p.totalBytes)}',
      if (_slow && !done) l10n.stateChatSyncSlow,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ErrorBanner(
          info: true,
          message: text.join(' · '),
          maxLines: null,
          action: (label: l10n.commonCancel, onPressed: widget.cancel),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LinearProgressIndicator(value: p.receivedBytes / p.totalBytes, minHeight: 3),
        ),
        if (_slow) TextButton(onPressed: widget.retry, child: Text(l10n.stateChatSyncRetry)),
      ],
    );
  }
}
