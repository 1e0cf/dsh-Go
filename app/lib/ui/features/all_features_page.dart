// 全部功能: every official DSH Web feature with a way in — the app's own page
// or the official page inside the app — as a hub of two-column cards in the
// accent; the nine headline features carry their tile in the user's style.
// It holds what you go to do now; settings live in 设置, and the last group
// is a few shortcuts there plus 全部设置 (settings search over the hub).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/agent_backend_state.dart' show activeAgentBackendProvider;
import '../../state/bots_state.dart';
import '../../state/host_display_order.dart';
import '../../state/sessions_state.dart';
import '../common/app_sheet.dart' show groupTitleStyle;
import '../common/feature_tile.dart';
import '../common/list_page_row.dart';
import '../common/overview_card.dart';
import '../common/pressable.dart';
import '../common/tile_grid.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../web/dsh_web_launcher.dart';
import '../web/web_target.dart';
import '../plugins/seats/seat_probe.dart';
import '../settings/search/settings_search_page.dart';
import '../settings/settings_screen.dart';
import 'feature_catalog.dart';
import 'feature_widgets.dart';

/// Opens DSH Web on a target; tests swap it for a recorder.
typedef DshWebOpener = void Function(BuildContext context, WidgetRef ref, DshWebTarget target);

final dshWebOpenerProvider = Provider<DshWebOpener>(
  (ref) =>
      (context, ref, target) => openDshWeb(context, ref, target: target),
);

/// 全部设置: the settings hub, with search open over it (back lands on the
/// hub, then here).
void openAllSettings(BuildContext context) {
  final navigator = Navigator.of(context);
  unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())));
  unawaited(navigator.push(SettingsSearchPage.route()));
}

final _pinned = NotifierProvider<HostDisplayOrder, List<String>>(() => HostDisplayOrder('features.pinned'));
final _collapsed = NotifierProvider<HostDisplayOrder, List<String>>(() => HostDisplayOrder('features.collapsed'));

class AllFeaturesPage extends ConsumerWidget {
  const AllFeaturesPage({super.key, this.sections});

  /// Defaults to [featureSectionsProvider]: [featureSections] and the
  /// host's plugin panels.
  final List<FeatureSection>? sections;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final dshAvailable = ref.watch(dshFeaturesAvailableProvider);
    // An external agent's chat on screen is no DSH conversation to act on.
    final sessionId = !dshAvailable || ref.watch(activeAgentBackendProvider) != null
        ? null
        : ref.watch(currentSessionProvider);
    final title = sessionId == null
        ? null
        : ref.watch(sessionsProvider).value?.where((s) => s.sessionId == sessionId).firstOrNull?.projections.title;

    void openWeb(FeatureItem item) => ref.read(dshWebOpenerProvider)(context, ref, item.webFor(sessionId)!);
    void open(FeatureItem item) {
      if (item.native case final page?) {
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page(sessionId)));
      } else if (item.action case final action?) {
        unawaited(Future.sync(() => action(context, ref, sessionId)));
      } else {
        openWeb(item);
      }
    }

    final List<FeatureSection> all = sections ?? ref.watch(featureSectionsProvider);
    final pins = ref.watch(_pinned);
    final collapsed = ref.watch(_collapsed);
    final byId = {for (final group in all) ?group.id: group};
    final ordered = [
      for (final id in pins) ?byId[id],
      for (final group in all)
        if (!pins.contains(group.id)) group,
    ];
    final page = AppPage.list(
      title: l10n.catalogAllFeatures,
      subtitle: Text(l10n.catalogAllFeaturesSubtitle),
      children: [
        if (dshAvailable)
          _ConversationCard(sessionId: sessionId, title: (title?.trim().isNotEmpty ?? false) ? title!.trim() : null),
        for (final section in ordered) ...[
          FeatureGroupLabel(
            section.titleIn(l10n),
            id: section.id,
            pinned: pins.contains(section.id),
            collapsed: collapsed.contains(section.id),
          ),
          if (!collapsed.contains(section.id)) ...[
            TileGrid(
              children: [
                for (final item in section.items)
                  FeatureTileFor(
                    item: item,
                    enabled: !item.needsSession || sessionId != null,
                    onOpen: () => open(item),
                    onOpenWeb: dshAvailable && item.hasNative && item.web != null ? () => openWeb(item) : null,
                  ),
              ],
            ),
            if (section.id == settingsFeatureSection)
              Padding(
                // The grid's 16 gutters and 12 between cards.
                padding: const EdgeInsets.only(top: 12),
                child: ListPageCard(
                  children: [
                    ListPageRow(
                      key: const ValueKey('all-settings'),
                      icon: AppIcons.search,
                      title: l10n.catalogAllSettings,
                      onTap: () => openAllSettings(context),
                    ),
                  ],
                ),
              ),
            if (section.note case final note?)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
                child: Text(
                  note,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: DshColors.of(context).textTertiary),
                ),
              ),
          ],
        ],
      ],
    );
    // Reads which plugins sit where when the engine hasn't said yet; outside
    // the list, so it is built at once and never part of its layout.
    return Stack(
      fit: StackFit.expand,
      children: [
        page,
        if (dshAvailable) const Positioned(left: 0, top: 0, child: SeatProbe()),
      ],
    );
  }
}

class FeatureGroupLabel extends ConsumerWidget {
  const FeatureGroupLabel(this.text, {super.key, required this.id, required this.pinned, required this.collapsed});

  final String text;
  final String? id;
  final bool pinned;
  final bool collapsed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = Text(text, style: groupTitleStyle(context));
    final key = id;
    if (key == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
        child: Semantics(header: true, child: title),
      );
    }
    void toggle(NotifierProvider<HostDisplayOrder, List<String>> provider) {
      final ids = ref.read(provider);
      unawaited(ref.read(provider.notifier).save(ids.contains(key) ? ([...ids]..remove(key)) : [key, ...ids]));
    }

    final muted = DshColors.of(context).textTertiary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 10, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              expanded: !collapsed,
              child: Pressable(
                onTap: () => toggle(_collapsed),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    spacing: 6,
                    children: [
                      Flexible(child: title),
                      Icon(collapsed ? AppIcons.expand : AppIcons.collapse, size: 16, color: muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '${pinned ? l10n.shellUnpin : l10n.commonPin} · $text',
            iconSize: 18,
            color: pinned ? Theme.of(context).colorScheme.primary : muted,
            onPressed: () {
              toggle(_pinned);
              if (!pinned) Scrollable.of(context).position.jumpTo(0);
            },
            icon: Icon(pinned ? AppIcons.pinActive : AppIcons.pin),
          ),
        ],
      ),
    );
  }
}

/// One feature as a card: its [FeatureTile] when it has one, else its icon on
/// an accent circle; 「网页版」 in the corner for items that only live there, a
/// small globe for items that have both.
class FeatureTileFor extends ConsumerWidget {
  const FeatureTileFor({
    super.key,
    required this.item,
    this.tint,
    required this.onOpen,
    this.onOpenWeb,
    this.enabled = true,
  });

  final FeatureItem item;

  /// An identity hue for the circle instead of the accent.
  final int? tint;
  final VoidCallback onOpen;

  /// Secondary way in for items that have both.
  final VoidCallback? onOpenWeb;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final unread = item.id == 'ds-bot' ? ref.watch(dsBotInboxProvider.select((inbox) => inbox.total)) : 0;
    return FeatureCard(
      icon: item.icon,
      art: switch (item.tile) {
        final kind? => FeatureTile(kind, size: FeatureCard.glyph),
        null => null,
      },
      tint: tint,
      title: item.title,
      subtitle: enabled ? item.summary : l10n.catalogOpenChatFirst,
      enabled: enabled,
      // 「网页版」 itself needs no badge saying so.
      badge: unread > 0
          ? (unread > 99 ? '99+' : '$unread')
          : item.webOnly && item.web != const DshWebTarget()
          ? l10n.commonWeb
          : null,
      corner: onOpenWeb == null
          ? null
          : IconButton(
              tooltip: l10n.commonOpenInWeb,
              padding: EdgeInsets.zero,
              iconSize: FeatureCard.cornerIcon,
              onPressed: enabled ? onOpenWeb : null,
              icon: Icon(AppIcons.webApp, color: scheme.onSurfaceVariant),
            ),
      onTap: onOpen,
    );
  }
}

/// The hub's overview: which conversation the 「当前对话」 tiles act on; a tap
/// goes back to it.
class _ConversationCard extends ConsumerWidget {
  const _ConversationCard({required this.sessionId, this.title});

  final String? sessionId;
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final open = sessionId != null;
    return OverviewCard(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      leading: OverviewGlyph(open ? AppIcons.chat : AppIcons.conversations, tint: open ? 0 : 7),
      title: Text(open ? (title ?? l10n.commonUntitledChat) : l10n.catalogNoOpenChat),
      subtitle: Text(open ? l10n.catalogOpenChat : l10n.catalogOpenOrCreateChat),
      onTap: open ? () => openSessionInChat(context, ref, sessionId) : null,
    );
  }
}
