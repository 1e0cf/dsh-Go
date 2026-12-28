import 'package:dsh_client/dsh_client.dart' show CotTranslationLimits;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../speech/speech_out.dart' show speakable;
import '../../../state/cot_translation_state.dart';
import '../../theme/app_icons.dart';
import '../secret_mask.dart';

/// Only live DSH conversations own a session on the translation host.
/// Pending bubbles, replays and external agents don't mount this widget.
class TranslatableMessage extends StatefulWidget {
  const TranslatableMessage({super.key, required this.sessionId, required this.source, required this.child});

  final String sessionId;
  final String? source;
  final Widget child;

  // Probe the optional service only when the menu opens. Its limits call
  // carries no text. Translate the visible prose only on an explicit tap.
  static WidgetBuilder menuBuilder(
    BuildContext context,
    String text,
    Widget Function(BuildContext, VoidCallback?) build,
  ) {
    // Capture the row now. It may have scrolled away when the sheet rebuilds.
    final row = context.findAncestorStateOfType<_TranslatableMessageState>();
    if (row == null || row.widget.source == null) return (sheet) => build(sheet, null);
    final prose = speakable(translationLinesOutsideFences(maskSecrets(text, mark: '•')).join('\n'));
    if (prose.isEmpty) return (sheet) => build(sheet, null);
    final sessionId = row.widget.sessionId;
    final source = row.widget.source;
    return (sheet) => Consumer(
      builder: (_, ref, _) {
        final limits = ref.watch(cotTranslationProvider).value;
        final translate = ref.watch(reasoningTranslatorProvider);
        if (limits == null || translate == null) return build(sheet, null);
        return build(sheet, () {
          if (!row.mounted || row.widget.sessionId != sessionId || row.widget.source != source) return;
          // Resolve auto once. All fragments and retries belong to this request.
          final autoLanguage = limits.targetLanguage == 'auto' ? reasoningUiLanguage : null;
          final target = autoLanguage == null
              ? limits
              : CotTranslationLimits(
                  maxTextChars: limits.maxTextChars,
                  provider: limits.provider,
                  targetLanguage: autoLanguage,
                  availableProviders: limits.availableProviders,
                );
          row._show(
            ReasoningTranslation(
              maxTextChars: target.maxTextChars,
              translate: (part) => translate(part, limits: target, sessionId: sessionId),
            )..update(prose, running: false),
            autoLanguage: autoLanguage,
          );
        });
      },
    );
  }

  @override
  State<TranslatableMessage> createState() => _TranslatableMessageState();
}

class _TranslatableMessageState extends State<TranslatableMessage> with AutomaticKeepAliveClientMixin {
  ReasoningTranslation? _translation;
  String? _autoLanguage;

  @override
  bool get wantKeepAlive => _translation != null;

  void _show(ReasoningTranslation? next, {String? autoLanguage}) =>
      setState(() => _replace(next, autoLanguage: autoLanguage));

  void _replace(ReasoningTranslation? next, {String? autoLanguage}) {
    _translation?.dispose();
    _translation = next;
    _autoLanguage = autoLanguage;
    updateKeepAlive();
  }

  @override
  void didUpdateWidget(TranslatableMessage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_translation != null && (widget.sessionId != oldWidget.sessionId || widget.source != oldWidget.source)) {
      _replace(null);
    }
  }

  @override
  void dispose() {
    _translation?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = context.l10n;
    if (_autoLanguage != null && _autoLanguage != reasoningUiLanguage) _replace(null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        widget.child,
        if (_translation case final translation?)
          ListenableBuilder(
            listenable: translation,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      icon: const Icon(AppIcons.translate, size: 16),
                      label: Text(l10n.chatViewOriginal),
                      onPressed: () => _show(null),
                    ),
                    if (translation.pending) Text(l10n.chatTranslating),
                    if (translation.failed) ...[
                      Text(l10n.chatTranslationUnavailable),
                      TextButton(onPressed: translation.retry, child: Text(l10n.commonRetry)),
                    ],
                  ],
                ),
                // Service output is plain text, never interactive Markdown.
                if (!translation.pending && !translation.failed) SelectionArea(child: Text(translation.text)),
              ],
            ),
          ),
      ],
    );
  }
}
