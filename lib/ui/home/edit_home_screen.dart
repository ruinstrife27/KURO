import 'package:flutter/material.dart';

import '../../services/home_layout.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../glass/glass_kit.dart';
import 'see_all/see_all_scaffold.dart';

/// Edit Home: every section of Home in its order, with a handle to drag it to
/// another place and a switch to show or hide it. Changes are kept at once.
class EditHomeScreen extends StatelessWidget {
  const EditHomeScreen({super.key, this.store});

  /// For tests; the app's own store otherwise.
  final HomeLayoutStore? store;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final layouts = store ?? HomeLayoutStore.shared;
    return ListenableBuilder(
      listenable: layouts,
      builder: (context, _) {
        final layout = layouts.layout;
        final shown = layout.visible.length;
        return SeeAllScaffold(
          title: 'Edit Home',
          subtitle: 'Drag to reorder. $shown of ${layout.order.length} shown',
          extra: layout.isStandard
              ? null
              : FlatTextButton(
                  label: 'Reset to the usual order',
                  fontSize: 15,
                  color: kuro.accent,
                  onTap: () => layouts.set(HomeLayout.standard),
                ),
          slivers: [
            SliverReorderableList(
              itemCount: layout.order.length,
              onReorder: (from, to) {
                final section = layout.order[from];
                layouts.set(layout.moved(section, to > from ? to - 1 : to));
              },
              onReorderStart: (_) => KuroHaptics.light(),
              proxyDecorator: (child, index, animation) => Material(
                color: Colors.transparent,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: kuro.tint(0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: child,
                ),
              ),
              itemBuilder: (context, index) {
                final section = layout.order[index];
                return _SectionRow(
                  key: ValueKey('edit_home_${section.name}'),
                  section: section,
                  index: index,
                  shown: !layout.hidden.contains(section),
                  onToggle: () => layouts.set(layout.toggled(section)),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _SectionRow extends StatelessWidget {
  const _SectionRow({
    super.key,
    required this.section,
    required this.index,
    required this.shown,
    required this.onToggle,
  });

  final HomeSection section;
  final int index;
  final bool shown;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: kuro.divider, width: 0.8)),
        ),
        constraints: const BoxConstraints(minHeight: 60),
        child: Row(
          children: [
            ReorderableDragStartListener(
              index: index,
              child: Semantics(
                label: 'Drag to move ${section.label}',
                child: SizedBox(
                  width: 48,
                  height: 56,
                  child: Icon(Icons.drag_handle_rounded, color: kuro.inkMuted),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                section.label,
                style: TextStyle(
                  color: shown ? kuro.ink : kuro.inkMuted,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Semantics(
              label: section.label,
              child: Switch(value: shown, onChanged: (_) => onToggle()),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}
