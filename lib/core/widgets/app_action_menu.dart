import '../theme/app_ui_tokens.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';
import 'package:jospar/core/localization/app_translations.dart';
import '../theme/app_icon_sizes.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../theme/app_theme.dart';

/// Presentation configuration for one action in an app menu.
class AppMenuAction<T> {
  const AppMenuAction({
    required this.value,
    required this.label,
    required this.icon,
    this.enabled = true,
    this.destructive = false,
    this.muted = false,
    this.opensSubmenu = false,
    this.selected = false,
  });
  final T value;
  final String label;
  final IconData icon;
  final bool enabled, destructive, muted, opensSubmenu, selected;
}

Future<T?> showAppActionMenu<T>(
  BuildContext context, {
  required String title,
  String? eyebrow,
  bool grouped = false,
  bool closeInHeader = false,
  bool useRootNavigator = false,
  required List<List<AppMenuAction<T>>> groups,
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: useRootNavigator,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(grouped ? 32 : 28),
      ),
    ),
    builder: (sheetContext) => AppActionSheet<T>(
      title: title,
      eyebrow: eyebrow,
      grouped: grouped,
      closeInHeader: closeInHeader,
      groups: groups,
      onSelected: (value) => Navigator.pop(sheetContext, value),
      onCancel: () => Navigator.pop(sheetContext),
    ),
  );
}

class AppActionMenuButton<T> extends StatelessWidget {
  const AppActionMenuButton({
    super.key,
    required this.title,
    required this.groups,
    required this.onSelected,
    this.loadGroups,
    this.eyebrow,
    this.grouped = false,
    this.closeInHeader = false,
    this.tooltip = 'Действия',
    this.enabled = true,
    this.icon = LucideIcons.ellipsis,
    this.child,
  });
  final String title, tooltip;
  final String? eyebrow;
  final List<List<AppMenuAction<T>>> groups;
  final Future<List<List<AppMenuAction<T>>>?> Function()? loadGroups;
  final FutureOr<void> Function(T) onSelected;
  final bool enabled, grouped, closeInHeader;
  final IconData icon;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    Future<void> open() async {
      final menuGroups = loadGroups == null ? groups : await loadGroups!();
      if (!context.mounted || menuGroups == null) return;
      final value = await showAppActionMenu<T>(
        context,
        title: title,
        eyebrow: eyebrow,
        grouped: grouped,
        closeInHeader: closeInHeader,
        groups: menuGroups,
      );
      if (value != null && context.mounted) {
        await onSelected(value);
      }
    }

    if (child != null) {
      return Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: enabled ? open : null,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(widthFactor: 1, heightFactor: 1, child: child),
          ),
        ),
      );
    }
    return IconButton(
      tooltip: tooltip,
      onPressed: enabled ? open : null,
      icon: Icon(icon, size: AppIconSizes.standard),
      visualDensity: VisualDensity.compact,
    );
  }
}

class AppActionSheet<T> extends StatelessWidget {
  const AppActionSheet({
    super.key,
    required this.title,
    required this.groups,
    required this.onSelected,
    required this.onCancel,
    this.eyebrow,
    this.grouped = false,
    this.closeInHeader = false,
  });
  final String title;
  final String? eyebrow;
  final bool grouped, closeInHeader;
  final List<List<AppMenuAction<T>>> groups;
  final ValueChanged<T> onSelected;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final glass =
        defaultTargetPlatform == TargetPlatform.iOS &&
        !MediaQuery.highContrastOf(context);
    final close = closeInHeader
        ? IconButton(
            tooltip: tr(context, 'Закрыть'),
            onPressed: onCancel,
            style: IconButton.styleFrom(
              backgroundColor: glass
                  ? Colors.transparent
                  : colors.onSurface.withValues(alpha: .07),
            ),
            icon: const Icon(LucideIcons.x, size: 18),
          )
        : null;
    final groups = this.groups.where((group) => group.isNotEmpty).toList();
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (close != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(title, style: AppTypography.title(context)),
                    ),
                    const SizedBox(width: 12),
                    if (glass)
                      LiquidGlassContainer(
                        shape: const LiquidGlassShape.circle(),
                        child: close,
                      )
                    else
                      close,
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (eyebrow != null)
                      Text(
                        tr(context, eyebrow!),
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colors.onSurfaceVariant,
                          letterSpacing: 0.4,
                        ),
                      ),
                    if (eyebrow != null) const SizedBox(height: 6),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 17,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (groups.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          tr(context, 'Нет доступных вариантов'),
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ),
                    if (grouped)
                      for (final group in groups)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: ColoredBox(
                              color: closeInHeader
                                  ? (dark
                                        ? const Color(0xFF262626)
                                        : const Color(0xFFF5F5F5))
                                  : AppColors.of(context).subtleSurface,
                              child: Column(
                                children: [
                                  for (final (index, action)
                                      in group.indexed) ...[
                                    if (index > 0)
                                      Divider(
                                        height: 1,
                                        indent: 44,
                                        endIndent: 12,
                                        color: AppColors.of(context).border,
                                      ),
                                    _AppActionRow<T>(
                                      action: action,
                                      grouped: true,
                                      onTap: () => onSelected(action.value),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        )
                    else
                      for (var index = 0; index < groups.length; index++) ...[
                        if (index > 0)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Divider(
                              height: 1,
                              color: colors.outlineVariant.withValues(
                                alpha: 0.5,
                              ),
                            ),
                          ),
                        for (final action in groups[index])
                          _AppActionRow<T>(
                            action: action,
                            onTap: () => onSelected(action.value),
                          ),
                      ],
                  ],
                ),
              ),
            ),
            if (closeInHeader)
              const SizedBox(height: 8)
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                child: SizedBox(
                  height: 48,
                  child: TextButton(
                    onPressed: onCancel,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.onSurface,
                      backgroundColor: colors.surfaceContainerHighest
                          .withValues(alpha: 0.6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(grouped ? 28 : 14),
                      ),
                      textStyle: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Text(tr(context, 'Отмена')),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AppActionRow<T> extends StatelessWidget {
  const _AppActionRow({
    required this.action,
    required this.onTap,
    this.grouped = false,
  });
  final bool grouped;
  final AppMenuAction<T> action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final destructive = action.destructive;
    final enabled = action.enabled;
    final foreground = !enabled
        ? colors.onSurface.withValues(alpha: 0.38)
        : destructive
        ? colors.error
        : colors.onSurface;
    final iconColor = !enabled
        ? colors.onSurface.withValues(alpha: 0.3)
        : destructive
        ? colors.error
        : action.muted
        ? colors.onSurfaceVariant
        : AppColors.accent;
    final nextStep = action.opensSubmenu;
    return Semantics(
      selected: action.selected,
      enabled: enabled,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: grouped ? 14 : 12,
              vertical: grouped ? 13 : 7,
            ),
            child: Row(
              children: [
                if (grouped)
                  Icon(action.icon, size: 19, color: foreground)
                else
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: iconColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      action.icon,
                      size: AppIconSizes.standard,
                      color: iconColor,
                    ),
                  ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    tr(context, action.label),
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: foreground,
                    ),
                  ),
                ),
                if (action.selected) ...[
                  const SizedBox(width: 8),
                  Icon(
                    LucideIcons.check,
                    size: AppIconSizes.standard,
                    color: AppColors.accent,
                  ),
                ] else if (nextStep) ...[
                  const SizedBox(width: 8),
                  Icon(
                    LucideIcons.chevronRight,
                    size: AppIconSizes.standard,
                    color: colors.onSurfaceVariant.withValues(
                      alpha: enabled ? 0.55 : 0.25,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
