import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design/design.dart';

/// A pill segmented control whose selected pill glides to the new segment (Overview | History, Calendar | Timetable).
/// Equal-width segments, a 48 dp target each, labels fade between colours, announced as selectable buttons.
/// With reduce motion the pill simply jumps.
class SegmentedTabs<T> extends StatelessWidget {
  const SegmentedTabs({super.key, required this.options, required this.selected, required this.onChanged, required this.labelOf, this.iconOf});

  final List<T> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final String Function(T) labelOf;
  final IconData? Function(T)? iconOf;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final index = options.indexOf(selected).clamp(0, options.length - 1);
    final reduce = reduceMotion(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: t.sunken, borderRadius: BorderRadius.circular(Radii.pill)),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth / options.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: reduce ? Duration.zero : Motion.base,
                curve: Motion.emphasized,
                left: w * index,
                width: w,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: t.brand.solid, borderRadius: BorderRadius.circular(Radii.pill), boxShadow: t.dark ? const [] : t.shadowCard),
                ),
              ),
              Row(
                children: [
                  for (final o in options)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: o == selected,
                        label: labelOf(o),
                        excludeSemantics: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (o == selected) return;
                            HapticFeedback.selectionClick();
                            onChanged(o);
                          },
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (iconOf?.call(o) != null) ...[AnimatedSwitcher(duration: Motion.fast, child: Icon(iconOf!(o), key: ValueKey(o == selected), size: 18, color: o == selected ? t.brand.onSolid : t.textSecondary)), const SizedBox(width: 6)],
                                    Flexible(
                                      child: AnimatedDefaultTextStyle(
                                        duration: Motion.fast,
                                        style: context.text.labelLarge!.copyWith(color: o == selected ? t.brand.onSolid : t.textSecondary, fontWeight: o == selected ? FontWeight.w600 : FontWeight.w500),
                                        child: Text(labelOf(o), maxLines: 1, overflow: TextOverflow.ellipsis),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
