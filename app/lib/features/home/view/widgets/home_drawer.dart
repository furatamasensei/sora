import 'package:flutter_advanced_drawer/flutter_advanced_drawer.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../app/app_cubit.dart';
import '../../../../app/theme.dart';
import '../../../../l10n/l10n.dart';
import '../../../subscription/view/plan_avatar.dart';
import '../../../chat/bloc/chat_cubit.dart';
import '../../../chat/view/chat_view.dart' show LiveOrb;
import '../../../chat/view/session_list.dart';
import '../../../subscription/view/paid_row.dart';
import '../../../reminders/view/widgets/reminders_badge.dart';


/// The menu behind the home screen (the screen slides aside to show it): a new conversation, the pages off the home
/// screen, the stored conversations, and the account.
class HomeDrawer extends StatelessWidget {
  const HomeDrawer({super.key, required this.controller, this.permanent = false, this.location = ''});
  final AdvancedDrawerController controller;

  /// The open page's path, to mark its row (the panel stays up while pages change).
  final String location;

  bool _at(String path) => location == path || location.startsWith('$path/');

  /// Expanded width: the menu is a panel beside the content, so there is nothing to close.
  final bool permanent;

  /// The drawer stays open under the pushed page: back returns to the menu as it was, with no close animation and
  /// rebuild racing the page's push.
  Future<void> _go(BuildContext context, String path) async => context.go(path);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l = context.l10n;
    final pages = [
      (TablerIcons.calendarEvent, l.shellPageAgenda, '/agenda'),
      (TablerIcons.pill, l.shellPageMeds, '/meds'),
      (TablerIcons.checklist, l.shellPageTodo, '/todo'),
      (TablerIcons.notes, l.shellPageNotes, '/notes'),
      (TablerIcons.wallet, l.shellPageFinance, '/finance'),
      (TablerIcons.photo, l.shellPageLibrary, '/library'),
    ];
    final profile = context.select((AppCubit c) => c.state.profile);
    // the drawer package draws on Flutter's own Material; ink here needs material_ui's
    return Material(
      color: t.colorScheme.surfaceContainerLow,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Sora's logo: the live orb and her name
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 0, 16),
                child: Row(
                  spacing: 10,
                  children: [
                    const SizedBox.square(dimension: 32, child: LiveOrb()),
                    Expanded(child: Text('Sora', style: t.textTheme.titleLarge)),
                    IconButton(
                      tooltip: l.shellSearch,
                      icon: const Icon(TablerIcons.search, size: 20),
                      onPressed: () => _go(context, '/search'),
                    ),
                    RemindersBadge(
                      controller: controller,
                      location: location,
                      onOpen: () => _go(context, '/notifications'),
                    ),
                  ],
                ),
              ),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                icon: const Icon(TablerIcons.edit, size: 20),
                label: Text(l.shellNewChat),
                onPressed: () {
                  // go home first: the page changes even when the chat's own call fails
                  if (permanent && location != '/') context.go('/');
                  if (!permanent) controller.hideDrawer();
                  context.read<ChatCubit>().newChat();
                },
              ),
              const SizedBox(height: 8),
              // the pages and the stored conversations share one lazy list: a long history scrolls a page at a time
              Expanded(
                child: _SidebarListFades(
                  child: SessionList(
                    drawer: controller,
                    leading: [
                      for (final (icon, title, path) in pages)
                        DrawerTile(icon: icon, title: title, selected: _at(path), onTap: () => _go(context, path)),
                      PaidRow(
                        icon: TablerIcons.plug,
                        title: context.l10n.integrationsTitle,
                        path: '/integrations',
                        selected: _at('/integrations'),
                        open: (path) => _go(context, path),
                      ),
                      PaidRow(
                        icon: TablerIcons.calendarRepeat,
                        title: context.l10n.automationsTitle,
                        path: '/automations',
                        selected: _at('/automations'),
                        open: (path) => _go(context, path),
                      ),
                    ],
                  ),
                ),
              ),
              // the archive stays put above the account, not at the end of a history that may be long
              DrawerTile(
                icon: TablerIcons.archive,
                title: context.l10n.chatSessionArchive,
                selected: _at('/archive'),
                onTap: () => _go(context, '/archive'),
              ),
              Divider(height: 16, color: t.dividerColor),
              // the account: the profile page; settings beside it
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(28),
                      onTap: () => _go(context, '/profile'),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          spacing: 12,
                          children: [
                            PlanAvatar(profile, radius: 18),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    profile?.name ?? l.shellProfile,
                                    style: t.textTheme.titleSmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (profile != null)
                                    Text(
                                      profile.email,
                                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: l.shellSettings,
                    icon: const Icon(TablerIcons.settings),
                    onPressed: () => _go(context, '/settings'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fades both edges of the sidebar list into the panel colour, and only the top when it has scrolled.
class _SidebarListFades extends StatefulWidget {
  const _SidebarListFades({required this.child});
  final Widget child;

  @override
  State<_SidebarListFades> createState() => _SidebarListFadesState();
}

class _SidebarListFadesState extends State<_SidebarListFades> {
  ({bool scrolled, bool moreBelow}) _fades = (scrolled: false, moreBelow: false);

  void _update(ScrollMetrics m) {
    final fades = (
      scrolled: m.pixels > 0.5,
      // the bottom padding alone is not content waiting below the edge
      moreBelow: m.extentAfter > sidebarListBottomPadding + 0.5,
    );
    if (fades != _fades) setState(() => _fades = fades);
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.surfaceContainerLow;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        _update(n.metrics);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          _update(n.metrics);
          return false;
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // own ink canvas so the selected tile's pill is clipped by the list's edges, not the drawer's
            Material(type: MaterialType.transparency, child: widget.child),
            if (_fades.scrolled)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: fadeHeight,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: pageFade(c, begin: Alignment.topCenter, end: Alignment.bottomCenter),
                    ),
                  ),
                ),
              ),
            if (_fades.moreBelow)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: fadeHeight,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: pageFade(c, begin: Alignment.bottomCenter, end: Alignment.topCenter),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One row of the drawer: a pill that is filled when it is the current one.
class DrawerTile extends StatelessWidget {
  const DrawerTile({
    super.key,
    this.icon,
    required this.title,
    this.selected = false,
    required this.onTap,
    this.onLongPress,
    this.trailing,
  });
  final IconData? icon;
  final String title;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(vertical: -1),
      shape: const StadiumBorder(),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      horizontalTitleGap: 12,
      selected: selected,
      selectedColor: c.onSecondaryContainer,
      selectedTileColor: c.secondaryContainer,
      leading: icon == null ? null : Icon(icon, size: 20),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyLarge),
      trailing: trailing,
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
