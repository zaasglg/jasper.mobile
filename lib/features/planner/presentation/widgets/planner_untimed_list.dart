import 'package:jospar/core/localization/app_translations.dart';
import 'planner_task_symbol.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:liquid_glass_fx/liquid_glass_fx.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_ui_tokens.dart';
import '../../data/models/planner_item_model.dart';

class PlannerUntimedList extends StatelessWidget {
  const PlannerUntimedList({
    super.key,
    required this.items,
    required this.busyIds,
    required this.onEdit,
    required this.onToggle,
    this.enableDrag = false,
  });
  final List<PlannerItemModel> items;
  final bool enableDrag;
  final Set<String> busyIds;
  final ValueChanged<PlannerItemModel> onEdit, onToggle;
  static const _cardHeight = 36.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 2, bottom: 4),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            4,
          ),
          child: Row(
            children: [
              Text(
                tr(context, 'Весь день'),
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.of(context).muted,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${items.length}',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  color: AppColors.of(context).muted,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: _cardHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, index) {
              final item = items[index];
              final busy = busyIds.contains(item.id);
              final useGlass =
                  defaultTargetPlatform == TargetPlatform.iOS &&
                  !MediaQuery.highContrastOf(context);
              final card = ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 208),
                child: Material(
                  color: useGlass
                      ? Colors.transparent
                      : AppColors.of(context).quietSurface,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey('planner-unscheduled-${item.id}'),
                    onTap: busy ? null : () => onEdit(item),
                    customBorder: const StadiumBorder(),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          onPressed: busy ? null : () => onToggle(item),
                          tooltip: item.completed
                              ? tr(context, 'Вернуть в план')
                              : tr(context, 'Отметить в ежедневнике'),
                          style: IconButton.styleFrom(
                            fixedSize: const Size(34, _cardHeight),
                            minimumSize: const Size(34, _cardHeight),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          icon: PlannerTaskSymbol(
                            item: item,
                            busy: busy,
                            size: 18,
                          ),
                        ),
                        Flexible(
                          child: Center(
                            widthFactor: 1,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(
                                start: 2,
                                end: 10,
                              ),
                              child: Text(
                                item.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: item.completed
                                      ? AppColors.of(context).muted
                                      : AppColors.of(context).ink,
                                  decoration: item.completed
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
              final surface = useGlass
                  ? Stack(
                      fit: StackFit.passthrough,
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(
                            child: LiquidGlass(
                              borderRadius: _cardHeight / 2,
                              interactive: false,
                              blurSigma: 8,
                              tint: AppColors.of(
                                context,
                              ).quietSurface.withValues(alpha: .65),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                        card,
                      ],
                    )
                  : card;
              if (!enableDrag || busy || item.external) return surface;
              return LongPressDraggable<PlannerItemModel>(
                key: ValueKey('planner-untimed-drag-${item.id}'),
                data: item,
                hitTestBehavior: HitTestBehavior.opaque,
                maxSimultaneousDrags: 1,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                feedback: Material(
                  elevation: 6,
                  color: AppColors.of(context).chatCanvas,
                  shape: const StadiumBorder(),
                  child: SizedBox(
                    width: 220,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          PlannerTaskSymbol(item: item, busy: false, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              item.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.of(context).ink,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                childWhenDragging: Opacity(opacity: .35, child: card),
                child: surface,
              );
            },
          ),
        ),
      ],
    ),
  );
}
