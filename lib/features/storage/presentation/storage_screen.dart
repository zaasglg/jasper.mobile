import 'dart:typed_data';
import '../../chat/domain/repositories/chat_repository.dart';
import '../../chat/presentation/widgets/forward_message_sheet.dart';
import '../../tasks/presentation/cubit/task_creation_cubit.dart';
import 'package:jospar/core/localization/app_translations.dart';
import '../../../core/widgets/app_back_button.dart';
import '../../../core/widgets/app_composer_surface.dart';
import '../../../core/widgets/app_floating_action_button_location.dart';
import '../../../core/widgets/app_preference_segments.dart';
import '../../../core/widgets/app_settings_group.dart';
import '../../../core/widgets/app_snack_bar.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/theme/app_theme.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/widgets/app_action_menu.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../chat/data/services/chat_media_payload.dart';
import '../domain/entities/storage_scope.dart';
import '../domain/entities/storage_item.dart';
import '../domain/entities/storage_enums.dart';
import '../domain/storage_repository.dart';
import 'storage_cubit.dart';
import 'storage_file_screen.dart';

class StorageScreen extends StatelessWidget {
  const StorageScreen({required this.scope, super.key});
  final StorageScope scope;
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => StorageCubit(sl<StorageRepository>(), scope)..load(),
    child: _StorageBody(scope: scope),
  );
}

class _StorageBody extends StatefulWidget {
  const _StorageBody({required this.scope});
  final StorageScope scope;
  @override
  State<_StorageBody> createState() => _StorageBodyState();
}

class _StorageBodyState extends State<_StorageBody> {
  StorageCategory _category = StorageCategory.media;
  bool _grid = true;
  String _query = '';
  String? _author;
  bool _selecting = false;
  final _selected = <String>{};
  bool get _isProject => widget.scope.source == StorageSource.project;

  void _toggleSelection(StorageItem item) => setState(() {
    _selecting = true;
    if (!_selected.add(item.id)) _selected.remove(item.id);
  });

  void _clearSelection() => setState(() {
    _selecting = false;
    _selected.clear();
  });

  bool _isFile(StorageItem item) => item.kind != StorageFileKind.link;

  Future<void> _createTask(List<StorageItem> items) async {
    final files = <TaskCreationAttachment>[];
    await cubit.action(() async {
      var total = 0;
      for (final item in items) {
        final bytes = await cubit.readBytes(item);
        total += bytes.length;
        if (total > 35 * 1024 * 1024) {
          throw const StorageException(
            'Общий размер вложений должен быть не больше 35 МБ',
          );
        }
        final dataUrl = _attachmentData(item, bytes);
        files.add((
          id: item.id,
          name: item.name,
          size: bytes.length,
          type: UriData.parse(dataUrl).mimeType,
          dataUrl: dataUrl,
        ));
      }
    });
    if (!mounted || files.length != items.length) return;
    await context.push(
      Uri(
        path: '/tasks/new',
        queryParameters: {
          'workspaceId': widget.scope.workspaceId,
          'projectId': widget.scope.id,
        },
      ).toString(),
      extra: files,
    );
    if (mounted) await cubit.load();
  }

  String _attachmentData(StorageItem item, Uint8List bytes) {
    if (bytes.isEmpty) throw const StorageException('Файл пуст');
    if (bytes.length > ChatMediaPayload.maxFileBytes) {
      throw const StorageException('Максимальный размер файла — 25 МБ');
    }
    return ChatMediaPayload.dataUrl(
      item.name,
      bytes,
      mimeType: item.mimeType.isEmpty ? null : item.mimeType,
    );
  }

  Future<void> _forward(List<StorageItem> items) async {
    final source = cubit;
    final (chat, dispose) = sl<OpenWorkspaceChat>()(widget.scope.workspaceId);
    final sent = <String, Set<String>>{};
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => ForwardMessageSheet.share(
          title: 'Переслать в мессенджер',
          loadTargets: chat.getConversations,
          onSend: (target) async {
            final completed = sent.putIfAbsent(target.threadId, () => {});
            for (final item in items) {
              if (completed.contains(item.id)) continue;
              final bytes = await source.readBytes(item);
              await chat.sendMessage(
                conversation: target,
                text: ChatMediaPayload.fileText(item.name, bytes.length),
                mention: _attachmentData(item, bytes),
              );
              completed.add(item.id);
            }
            return true;
          },
        ),
      );
    } finally {
      await dispose();
    }
  }

  Future<void> _download(List<StorageItem> items) => cubit.action(() async {
    final source = cubit;
    for (final item in items) {
      if (!mounted) return;
      final saved = await saveStorageFile(
        source.repository,
        widget.scope,
        item,
      );
      if (!saved) return;
    }
  });

  Future<void> _selectionMenu(
    List<StorageItem> items,
    StorageState state,
  ) async {
    final remove = items.every((item) => state.favorites.contains(item.id));
    final filesOnly = items.every(_isFile);
    final action = await showAppActionMenu<String>(
      context,
      title: tr(context, 'Выбрано: {p0}', {'p0': items.length}),
      groups: [
        [
          AppMenuAction(
            value: 'favorite',
            label: tr(context, remove ? 'Убрать из избранного' : 'В избранное'),
            icon: LucideIcons.star,
          ),
          if (filesOnly) ..._fileActions(),
        ],
      ],
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'favorite':
        await cubit.setFavorites(items, !remove);
        if (mounted && cubit.state.error == null) _clearSelection();
      case 'download':
        await _download(items);
      case 'forward':
        await _forward(items);
      case 'task':
        await _createTask(items);
    }
  }

  List<AppMenuAction<String>> _fileActions() => [
    AppMenuAction(
      value: 'download',
      label: tr(context, 'Скачать'),
      icon: LucideIcons.download,
    ),
    AppMenuAction(
      value: 'forward',
      label: tr(context, 'Переслать в мессенджер'),
      icon: LucideIcons.send,
    ),
    AppMenuAction(
      value: 'task',
      label: tr(context, 'Создать задачу'),
      icon: LucideIcons.listPlus,
    ),
  ];

  StorageCubit get cubit => context.read<StorageCubit>();
  static const labels = {
    StorageCategory.media: 'Медиа',
    StorageCategory.documents: 'Документы',
    StorageCategory.links: 'Ссылки',
    StorageCategory.favorites: 'Избранное',
    StorageCategory.summaries: 'Резюме встреч',
  };
  bool get _dark => Theme.of(context).brightness == Brightness.dark;
  static const _searchBorder = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(12)),
    borderSide: BorderSide.none,
  );
  void _selectCategory(StorageCategory? category) {
    if (category == null || category == _category) return;
    setState(() => _category = category);
    if (category == StorageCategory.summaries) cubit.loadSummaries();
  }

  Widget _storageTabs(
    List<StorageCategory> categories,
    int Function(StorageCategory) count,
  ) {
    final colors = AppColors.of(context);
    if (!_isProject) {
      final options = {
        for (final category in categories)
          category: tr(context, labels[category]!),
      };
      final labelWidth = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      );
      var minimumWidth = 6.0;
      for (final label in options.values) {
        labelWidth.text = TextSpan(
          text: label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        );
        labelWidth.layout();
        minimumWidth += labelWidth.width.ceil() + 24;
      }
      labelWidth.dispose();
      return LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          key: const Key('chat-storage-tabs'),
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: minimumWidth.clamp(constraints.maxWidth, double.infinity),
            child: AppPreferenceSegments<StorageCategory>(
              options: options,
              value: _category,
              onChanged: _selectCategory,
            ),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        if (defaultTargetPlatform == TargetPlatform.iOS &&
            !MediaQuery.highContrastOf(context) &&
            MediaQuery.textScalerOf(context).scale(13) <= 16 &&
            constraints.maxWidth >= 340) {
          return LiquidGlassSegmentedControl(
            expand: true,
            segments: [
              for (final category in categories)
                LiquidGlassSegment(label: tr(context, labels[category]!)),
            ],
            selectedIndex: categories.indexOf(_category),
            onChanged: (index) => _selectCategory(categories[index]),
          );
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: CupertinoSlidingSegmentedControl<StorageCategory>(
            groupValue: _category,
            backgroundColor: colors.subtleSurface,
            thumbColor: colors.canvas,
            padding: const EdgeInsets.all(3),
            onValueChanged: _selectCategory,
            children: {
              for (final category in categories)
                category: _categorySegment(category, count(category)),
            },
          ),
        );
      },
    );
  }

  Widget _categorySegment(StorageCategory category, int count) {
    final selected = category == _category;
    final color = selected
        ? Theme.of(context).colorScheme.onSurface
        : AppColors.of(context).muted;
    return Semantics(
      selected: selected,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                tr(context, labels[category]!),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
              if (category != StorageCategory.summaries || count > 0) ...[
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.accent
                        : (_dark ? Colors.white12 : const Color(0xFFE8E8EF)),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 10,
                      color: selected
                          ? Colors.white
                          : AppColors.of(context).muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _upload() async {
    await cubit.action(() async {
      final files = await FilePicker.pickFiles();
      if (files.isEmpty) return;
      for (final file in files) {
        final size = await file.length();
        if (size != null && size > ChatMediaPayload.maxFileBytes) {
          throw const StorageException('Максимальный размер файла — 25 МБ');
        }
        final bytes = await file.readAsBytes();
        if (!mounted) return;
        await cubit.repository.upload(widget.scope, file.name, bytes);
      }
      await cubit.load();
    });
  }

  Future<void> _menu(StorageItem item, {bool previewing = false}) async {
    if (!mounted || cubit.state.busy) return;
    final state = cubit.state;
    final action = await showAppActionMenu<String>(
      context,
      title: item.name,
      groups: [
        [
          if (!previewing && _canOpen(item))
            AppMenuAction(
              value: 'open',
              label: item.kind == StorageFileKind.link
                  ? tr(context, 'Открыть ссылку')
                  : tr(context, 'Просмотреть'),
              icon: LucideIcons.externalLink,
            ),
          AppMenuAction(
            value: 'favorite',
            label: state.favorites.contains(item.id)
                ? tr(context, 'Убрать из избранного')
                : tr(context, 'В избранное'),
            icon: LucideIcons.star,
          ),
          if (_isProject && _isFile(item)) ..._fileActions(),
          if (!_isProject && item.canOpen && _isFile(item))
            AppMenuAction(
              value: 'download',
              label: tr(context, 'Скачать'),
              icon: LucideIcons.download,
            ),
          if (item.taskId != null || item.messageId != null)
            AppMenuAction(
              value: 'source',
              label: item.taskId != null
                  ? tr(context, 'Открыть задачу')
                  : tr(context, 'Перейти к сообщению'),
              icon: LucideIcons.arrowRight,
            ),
          if (item.canAnalyze && item.canOpen)
            AppMenuAction(
              value: 'analyze',
              label: tr(context, 'Распознать задачи из файла'),
              icon: LucideIcons.sparkles,
            ),
        ],
        [
          if (widget.scope.source == StorageSource.chat &&
              item.authorId == state.userId)
            AppMenuAction(
              value: 'delete',
              label: tr(context, 'Удалить сообщение с файлом'),
              icon: LucideIcons.trash2,
              destructive: true,
            ),
        ],
      ],
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'open':
        await _open(item);
      case 'favorite':
        await cubit.favorite(item);
      case 'download':
        await _download([item]);
      case 'forward':
        await _forward([item]);
      case 'task':
        await _createTask([item]);
      case 'source':
        if (item.taskId != null) {
          await context.push('/tasks/${Uri.encodeComponent(item.taskId!)}');
        } else {
          context.pop(item.messageId);
        }
      case 'delete':
        if (await showAppConfirmation(
              context,
              tr(context, 'Удалить файл?'),
              tr(
                context,
                'Сообщение с этим вложением будет удалено из переписки.',
              ),
              confirmLabel: 'Удалить',
              destructive: true,
            ) &&
            mounted) {
          await cubit.delete(item);
        }
      case 'analyze':
        if (!await showAppConfirmation(
              context,
              tr(context, 'Создать задачи из файла?'),
              tr(
                context,
                'Документ будет распознан, а найденные задачи появятся в инбоксе этого workspace.',
              ),
              confirmLabel: 'Создать задачи',
            ) ||
            !mounted) {
          return;
        }
        final result = await cubit.analyze(item);
        if (!mounted || result == null) return;
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            context: context,
            tone: result.alreadyImported
                ? AppSnackBarTone.info
                : AppSnackBarTone.success,
            content: Text(
              result.alreadyImported
                  ? tr(context, 'Документ уже обработан')
                  : tr(context, "Создано задач: {p0}", {'p0': result.created}),
            ),
            action: result.undoBatchId == null
                ? null
                : SnackBarAction(
                    label: tr(context, 'Отменить'),
                    onPressed: () => cubit.action(
                      () => cubit.repository.undoImport(
                        widget.scope,
                        result.undoBatchId!,
                      ),
                    ),
                  ),
          ),
        );
    }
  }

  bool _canOpen(StorageItem item) =>
      item.canOpen ||
      (_isProject && item.kind == StorageFileKind.image && item.taskId != null);

  Future<void> _open(StorageItem item) async {
    if (item.kind == StorageFileKind.link) {
      await cubit.action(() => openStorageLink(item.url ?? ''));
    } else if (_canOpen(item)) {
      await context.push(
        '/storage-file',
        extra: _isProject
            ? (
                scope: widget.scope,
                item: item,
                showActions: () => _menu(item, previewing: true),
                storageCubit: cubit,
              )
            : (widget.scope, item),
      );
    } else {
      await _menu(item);
    }
  }

  Future<void> _filter(StorageState state) async {
    final people = {
      for (final item in state.items.where((e) => e.authorId.isNotEmpty))
        item.authorId: item.authorName.isEmpty
            ? tr(context, 'Участник')
            : item.authorName,
    };
    final selected = await showAppActionMenu<String>(
      context,
      title: tr(context, 'Автор'),
      grouped: !_isProject,
      closeInHeader: !_isProject,
      groups: [
        [
          AppMenuAction(
            value: '',
            label: tr(context, 'Все участники'),
            icon: LucideIcons.users,
            selected: _author == null,
          ),
          for (final person in people.entries)
            AppMenuAction(
              value: person.key,
              label: person.value,
              icon: LucideIcons.user,
              selected: _author == person.key,
            ),
        ],
      ],
    );
    if (mounted && selected != null) {
      setState(() => _author = selected.isEmpty ? null : selected);
    }
  }

  double get _listBottomPadding => _isProject ? 24 : 88;

  Future<void> _refresh() {
    return _category == StorageCategory.summaries
        ? cubit.loadSummaries()
        : cubit.load();
  }

  Widget _emptyFiles(Widget child) => CustomScrollView(
    physics: const AlwaysScrollableScrollPhysics(),
    slivers: [
      SliverFillRemaining(hasScrollBody: false, child: Center(child: child)),
    ],
  );

  Widget _storageToolbar(StorageState state) {
    final colors = AppColors.of(context);
    final border = _isProject
        ? _searchBorder
        : _searchBorder.copyWith(borderRadius: BorderRadius.circular(24));
    final search = TextField(
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: tr(context, 'Поиск файлов'),
        hintStyle: TextStyle(color: colors.muted, fontSize: 13),
        isDense: true,
        filled: _isProject,
        fillColor: _dark
            ? Theme.of(context).colorScheme.surfaceContainerHighest
            : const Color(0xFFF5F5F8),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        prefixIcon: Icon(LucideIcons.search, size: 17, color: colors.muted),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 40,
          minHeight: 48,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: const BorderSide(color: AppColors.accent),
        ),
      ),
      onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
    );
    final filter = IconButton(
      style: IconButton.styleFrom(
        backgroundColor: _author != null
            ? colors.accent.withValues(alpha: 0.14)
            : Colors.transparent,
        foregroundColor: _author == null ? colors.ink : colors.accent,
      ),
      tooltip: tr(context, 'Фильтр по автору'),
      onPressed: () => _filter(state),
      icon: const Icon(LucideIcons.users, size: 19),
    );
    final view = IconButton(
      tooltip: tr(context, _grid ? 'Списком' : 'Плиткой'),
      onPressed: () => setState(() => _grid = !_grid),
      icon: Icon(_grid ? LucideIcons.list : LucideIcons.layoutGrid, size: 19),
    );
    return Row(
      children: [
        Expanded(
          child: _isProject ? search : AppComposerSurface(child: search),
        ),
        const SizedBox(width: 8),
        if (_isProject) ...[
          filter,
          view,
        ] else
          AppComposerSurface(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(dimension: 48, child: view),
                SizedBox.square(dimension: 48, child: filter),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocConsumer<StorageCubit, StorageState>(
    listener: (context, state) {
      if (state.error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            context: context,
            tone: AppSnackBarTone.error,
            content: Text(tr(context, state.error!)),
          ),
        );
      }
    },
    builder: (context, state) {
      final selectedItems = state.items
          .where((item) => _selected.contains(item.id))
          .toList();
      final categories = StorageCategory.values.where(
        (e) =>
            widget.scope.source == StorageSource.chat ||
            e != StorageCategory.summaries,
      );
      bool matches(StorageItem item) =>
          (_author == null || item.authorId == _author) &&
          '${item.name} ${item.taskTitle} ${item.taskDisplayId} ${item.authorName}'
              .toLowerCase()
              .contains(_query);
      final filtered = state.items.where(matches).toList();
      int count(StorageCategory category) =>
          category == StorageCategory.summaries
          ? state.summaryTotal
          : filtered
                .where(
                  (e) => category == StorageCategory.favorites
                      ? state.favorites.contains(e.id)
                      : e.category == category,
                )
                .length;
      final items = filtered
          .where(
            (e) => _category == StorageCategory.favorites
                ? state.favorites.contains(e.id)
                : e.category == _category,
          )
          .toList();
      final groups = <String, List<StorageItem>>{};
      for (final item in items) {
        final key = storageMonth(item.date);
        (groups[key] ??= []).add(item);
      }
      final colors = AppColors.of(context);
      final back = AppBackButton(
        tooltip: tr(context, 'Назад'),
        onPressed: _selecting ? _clearSelection : context.pop,
      );
      final title = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _selecting
                ? tr(context, 'Выбрано: {p0}', {'p0': selectedItems.length})
                : tr(context, 'Кладовка'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          Text(
            widget.scope.title,
            style: TextStyle(fontSize: 11, color: colors.muted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      );
      return Scaffold(
        backgroundColor: !_isProject
            ? AppSettingsGroup.pageColor(context)
            : _dark
            ? Theme.of(context).colorScheme.surface
            : AppColors.of(context).quietSurface,
        floatingActionButtonLocation: AppFloatingActionButtonLocation(context),
        floatingActionButton: _isProject
            ? null
            : AppComposerSurface(
                circular: true,
                child: SizedBox.square(
                  dimension: 56,
                  child: IconButton(
                    tooltip: tr(context, 'Добавить файл'),
                    color: colors.ink,
                    onPressed: state.busy ? null : _upload,
                    icon: const Icon(LucideIcons.plus, size: 26),
                  ),
                ),
              ),
        appBar: AppBar(
          toolbarHeight:
              56 +
              (MediaQuery.textScalerOf(context).scale(18) - 18).clamp(0, 36) *
                  1.8,
          backgroundColor: !_isProject
              ? AppSettingsGroup.pageColor(context)
              : _dark
              ? Theme.of(context).colorScheme.surface
              : Colors.white,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          centerTitle: false,
          titleSpacing: 0,
          leadingWidth: _isProject ? 56 : 64,
          systemOverlayStyle: _dark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          leading: _isProject
              ? back
              : Center(
                  child: AppComposerSurface(
                    circular: true,
                    child: SizedBox.square(dimension: 48, child: back),
                  ),
                ),
          title: _isProject
              ? title
              : AppComposerSurface(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: title,
                  ),
                ),
          actions: [
            if (_isProject)
              IconButton(
                tooltip: tr(
                  context,
                  _selecting ? 'Действия с файлами' : 'Выбрать файлы',
                ),
                onPressed:
                    state.busy ||
                        state.loading ||
                        (_selecting && selectedItems.isEmpty)
                    ? null
                    : _selecting
                    ? () => _selectionMenu(selectedItems, state)
                    : () => setState(() => _selecting = true),
                icon: Icon(
                  _selecting ? LucideIcons.ellipsis : LucideIcons.listChecks,
                ),
              ),
            if (!_isProject) const SizedBox(width: 16),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: _storageToolbar(state),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: _storageTabs(categories.toList(), count),
              ),
              if (widget.scope.source == StorageSource.project &&
                  _category == StorageCategory.favorites)
                Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    tr(
                      context,
                      'Избранное проекта хранится на этом устройстве',
                    ),
                    style: TextStyle(fontSize: 11),
                  ),
                ),
              if (state.loading || state.busy)
                const LinearProgressIndicator(minHeight: 2),
              if (state.progress.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(state.progress),
                ),
              Expanded(
                child: RefreshIndicator(
                  key: const Key('storage-pull-to-refresh'),
                  onRefresh: _refresh,
                  child: _category == StorageCategory.summaries
                      ? _summaries(state)
                      : state.items.isEmpty && state.loading
                      ? _emptyFiles(Text(tr(context, 'Собираем файлы…')))
                      : state.items.isEmpty && state.error != null
                      ? _emptyFiles(
                          TextButton(
                            onPressed: cubit.load,
                            child: Text(tr(context, 'Повторить загрузку')),
                          ),
                        )
                      : items.isEmpty
                      ? _emptyFiles(Text(tr(context, 'Здесь пока нет файлов')))
                      : CustomScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          slivers: [
                            for (final group in groups.entries) ...[
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  20,
                                  20,
                                  12,
                                ),
                                sliver: SliverToBoxAdapter(
                                  child: Text(
                                    group.key,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.of(context).muted,
                                    ),
                                  ),
                                ),
                              ),
                              if (_grid)
                                SliverPadding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  sliver: SliverGrid(
                                    delegate: SliverChildBuilderDelegate(
                                      (context, index) =>
                                          _tile(group.value[index], state),
                                      childCount: group.value.length,
                                    ),
                                    gridDelegate:
                                        SliverGridDelegateWithMaxCrossAxisExtent(
                                          maxCrossAxisExtent: 280,
                                          mainAxisExtent:
                                              180 +
                                              (MediaQuery.textScalerOf(
                                                        context,
                                                      ).scale(12) -
                                                      12) *
                                                  4,
                                          crossAxisSpacing: 10,
                                          mainAxisSpacing: 10,
                                        ),
                                  ),
                                )
                              else
                                SliverPadding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  sliver: SliverList.builder(
                                    itemCount: group.value.length,
                                    itemBuilder: (context, index) => _tile(
                                      group.value[index],
                                      state,
                                      list: true,
                                      striped: index.isEven,
                                    ),
                                  ),
                                ),
                            ],
                            SliverToBoxAdapter(
                              child: SizedBox(height: _listBottomPadding),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  Widget _summaries(StorageState state) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: EdgeInsets.fromLTRB(16, 16, 16, _listBottomPadding),
    children: [
      if (state.loadingSummaries) const LinearProgressIndicator(minHeight: 2),
      if (state.summaries.isEmpty &&
          !state.loadingSummaries &&
          state.error != null)
        TextButton(
          onPressed: () => cubit.loadSummaries(),
          child: Text(tr(context, 'Повторить загрузку резюме')),
        ),
      if (state.summaries.isEmpty &&
          !state.loadingSummaries &&
          state.error == null)
        Padding(
          padding: EdgeInsets.all(40),
          child: Center(child: Text(tr(context, 'Резюме встреч пока нет'))),
        ),
      for (final item in state.summaries)
        _chatStorageCard(
          ListTile(
            leading: _chatStorageIcon(LucideIcons.fileText),
            title: Text(
              item.number.isEmpty ? tr(context, 'Резюме встречи') : item.number,
            ),
            subtitle: Text(
              '${'${item.date.day} ${storageMonth(item.date.toLocal())}'} · ${item.authorName}',
            ),
            trailing: const Icon(LucideIcons.chevronRight, size: 16),
            onTap: () =>
                context.push('/storage-summary', extra: (widget.scope, item)),
          ),
        ),
      if (state.summaries.length < state.summaryTotal)
        TextButton(
          onPressed: state.loadingSummaries
              ? null
              : () => cubit.loadSummaries(more: true),
          child: Text(tr(context, 'Загрузить ещё')),
        ),
    ],
  );
  Widget _chatStorageCard(Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: AppComposerSurface(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    ),
  );

  Widget _chatStorageIcon(IconData icon) {
    final colors = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: SizedBox.square(
        dimension: 40,
        child: Icon(icon, size: 18, color: colors.accent),
      ),
    );
  }

  Widget _tile(
    StorageItem item,
    StorageState state, {
    bool list = false,
    bool striped = false,
  }) {
    final icon = switch (item.kind) {
      StorageFileKind.image => LucideIcons.image,
      StorageFileKind.video => LucideIcons.circlePlay,
      StorageFileKind.audio => LucideIcons.music2,
      StorageFileKind.link => LucideIcons.link,
      _ => LucideIcons.fileText,
    };
    final colors = AppColors.of(context);
    final selected = _selected.contains(item.id);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(_isProject ? 14 : 24),
      side: BorderSide(
        color: selected
            ? colors.accent
            : (_dark
                  ? colors.border
                  : !_isProject
                  ? colors.border.withValues(alpha: 0.72)
                  : Color.alphaBlend(
                      colors.ink.withValues(alpha: .20),
                      colors.canvas,
                    )),
      ),
    );
    void tap() => _selecting ? _toggleSelection(item) : _open(item);
    void startSelection() => _toggleSelection(item);
    final selectionIcon = Icon(
      selected ? LucideIcons.circleCheck : LucideIcons.circle,
      color: selected ? colors.accent : colors.muted,
    );
    final menu = IconButton(
      style: IconButton.styleFrom(
        fixedSize: const Size.square(44),
        minimumSize: const Size.square(44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
        foregroundColor: colors.ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      tooltip: tr(context, 'Действия с файлом'),
      onPressed: state.busy ? null : () => _menu(item),
      icon: Ink(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: colors.badgeSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(LucideIcons.ellipsis, size: 17),
      ),
    );
    final favoriteIcon = Icon(
      Icons.star_rounded,
      size: 16,
      color: _dark ? Colors.amber : Colors.amber.shade800,
      semanticLabel: tr(context, 'Избранное'),
    );
    final metadata = [
      item.sizeLabel,
      item.authorName,
      item.taskDisplayId,
    ].where((e) => e.isNotEmpty).join(' · ');
    if (list) {
      final row = ListTile(
        key: ValueKey('storage-list-${item.id}'),
        shape: _isProject
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
            : null,
        minTileHeight: _isProject ? 60 : null,
        minVerticalPadding: _isProject ? 8 : null,
        contentPadding: _isProject
            ? const EdgeInsetsDirectional.only(start: 12, end: 6)
            : null,
        horizontalTitleGap: _isProject ? 12 : null,
        minLeadingWidth: _isProject ? 28 : null,
        tileColor: _isProject && striped ? colors.subtleSurface : null,
        selectedTileColor: _isProject ? colors.outgoingMessage : null,
        selectedColor: _isProject ? colors.ink : null,
        selected: selected,
        onLongPress: _isProject && !state.busy ? startSelection : null,
        leading: _isProject
            ? Icon(icon, size: 20, color: colors.accent)
            : _chatStorageIcon(icon),
        title: Text(
          item.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _isProject
              ? const TextStyle(fontWeight: FontWeight.w600)
              : null,
        ),
        subtitle: _isProject && metadata.isEmpty
            ? null
            : Padding(
                padding: EdgeInsets.only(top: _isProject ? 3 : 0),
                child: Text(
                  metadata,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _isProject ? TextStyle(color: colors.muted) : null,
                ),
              ),
        trailing: _selecting
            ? SizedBox(width: 44, child: selectionIcon)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.favorites.contains(item.id)) favoriteIcon,
                  menu,
                ],
              ),
        onTap: state.busy ? null : tap,
      );
      if (!_isProject) return _chatStorageCard(row);
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(type: MaterialType.transparency, child: row),
      );
    }
    Widget preview = Icon(
      icon,
      size: 24,
      color: Theme.of(context).colorScheme.primary,
    );
    if (item.kind == StorageFileKind.image) {
      final data = item.dataUrl;
      if (data != null && data.startsWith('data:image/')) {
        try {
          preview = Image.memory(
            UriData.parse(data).contentAsBytes(),
            fit: BoxFit.cover,
            width: double.infinity,
            cacheWidth: 400,
            errorBuilder: (_, _, _) => Icon(icon, size: 20),
          );
        } catch (_) {
          /* Show the file icon for damaged thumbnails. */
        }
      } else if (data != null && Uri.tryParse(data)?.scheme == 'https') {
        preview = CachedNetworkImage(
          imageUrl: data,
          fit: BoxFit.cover,
          width: double.infinity,
          memCacheWidth: 400,
          errorWidget: (_, _, _) => Icon(icon, size: 20),
        );
      }
    }
    final card = Material(
      color: !_isProject
          ? Colors.transparent
          : _dark
          ? Theme.of(context).colorScheme.surfaceContainerLow
          : Colors.white,
      shape: shape,
      borderOnForeground: true,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: state.busy ? null : tap,
        onLongPress: _isProject && !state.busy ? startSelection : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                width: double.infinity,
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: .045),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    preview,
                    if (item.kind == StorageFileKind.image &&
                        item.dataUrl != null)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Padding(
                            padding: const EdgeInsets.all(1),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: _dark
                                      ? Colors.white.withValues(alpha: .1)
                                      : Colors.black.withValues(alpha: .1),
                                ),
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(_isProject ? 13 : 23),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (state.favorites.contains(item.id))
                      Positioned(top: 8, left: 8, child: favoriteIcon),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 6, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (_selecting)
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: selectionIcon,
                    )
                  else
                    menu,
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Text(
                metadata,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  color: AppColors.of(context).muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return _isProject ? card : AppComposerSurface(child: card);
  }
}

String storageMonth(DateTime date) {
  if (date.millisecondsSinceEpoch == 0) return 'Без даты';
  const months = [
    'Январь',
    'Февраль',
    'Март',
    'Апрель',
    'Май',
    'Июнь',
    'Июль',
    'Август',
    'Сентябрь',
    'Октябрь',
    'Ноябрь',
    'Декабрь',
  ];
  return '${months[date.month - 1]} ${date.year}';
}
