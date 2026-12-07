import 'project_cover_picker.dart';

import 'package:jospar/core/localization/app_translations.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_ui_tokens.dart';
import '../../../../core/widgets/app_composer_surface.dart';
import '../../domain/entities/project_model.dart';
import '../../domain/entities/create_project_request.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../../core/theme/app_icon_sizes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../workspaces/domain/entities/workspace_model.dart';
import '../../../workspaces/presentation/cubit/workspace_cubit.dart';
import '../../../workspaces/presentation/cubit/workspace_state.dart';
import '../cubit/projects_cubit.dart';
import '../cubit/projects_state.dart';

Future<void> showCreateProjectFlow(
  BuildContext context, {
  ProjectModel? parent,
}) async {
  final workspaceState = context.read<WorkspaceCubit>().state;
  if (workspaceState is! WorkspaceLoaded ||
      workspaceState.selected == null ||
      workspaceState.workspaces.isEmpty) {
    return;
  }

  final initialWorkspace = parent == null
      ? workspaceState.selected!
      : workspaceState.workspaces.firstWhere(
          (workspace) => workspace.id == parent.workspaceId,
        );
  final projectsCubit = context.read<ProjectsCubit>();
  final workspaceCubit = context.read<WorkspaceCubit>();
  final messenger = ScaffoldMessenger.of(context);
  final createdInWorkspace = await showModalBottomSheet<WorkspaceModel>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.of(context).chatCanvas,
    barrierColor: Colors.black.withValues(alpha: 0.36),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppSpacing.xl)),
    ),
    builder: (_) => BlocProvider<ProjectsCubit>.value(
      value: projectsCubit,
      child: CreateProjectSheet(
        workspaces: parent == null
            ? workspaceState.workspaces
            : [initialWorkspace],
        parent: parent,
        initialWorkspace: initialWorkspace,
      ),
    ),
  );

  if (createdInWorkspace == null || !context.mounted) return;
  if (createdInWorkspace.id != initialWorkspace.id) {
    await workspaceCubit.select(createdInWorkspace);
    if (!context.mounted) return;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      appSnackBar(
        context: context,
        tone: AppSnackBarTone.success,
        content: Text(
          tr(context, 'Проект создан'),
          style: GoogleFonts.inter(fontWeight: FontWeight.w600),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

class CreateProjectSheet extends StatefulWidget {
  const CreateProjectSheet({
    super.key,
    required this.workspaces,
    required this.initialWorkspace,
    this.parent,
  });

  final List<WorkspaceModel> workspaces;
  final WorkspaceModel initialWorkspace;
  final ProjectModel? parent;

  @override
  State<CreateProjectSheet> createState() => _CreateProjectSheetState();
}

class _CreateProjectSheetState extends State<CreateProjectSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  late WorkspaceModel _workspace;
  String? _cover;
  bool _pickingCover = false;

  @override
  void initState() {
    super.initState();
    _workspace = widget.initialWorkspace;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final validFields = _formKey.currentState?.validate() ?? false;
    if (!validFields || _pickingCover) return;

    final success = await context.read<ProjectsCubit>().createProject(
      CreateProjectRequest(
        code: _generateProjectCode(),
        name: _nameController.text,
        description: _descriptionController.text,
        cover: _cover,
        workspaceId: widget.parent?.workspaceId ?? _workspace.id,
        parentId: widget.parent?.id,
        progress: 0,
        isPinned: false,
      ),
    );
    if (success && mounted) Navigator.of(context).pop(_workspace);
  }

  String _generateProjectCode() {
    final timestamp = DateTime.now().millisecondsSinceEpoch
        .toRadixString(36)
        .toUpperCase();
    final suffix = timestamp.length > 8
        ? timestamp.substring(timestamp.length - 8)
        : timestamp.padLeft(8, '0');
    return 'PRJ-$suffix';
  }

  void _close() => Navigator.of(context).pop<WorkspaceModel>();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final parent = widget.parent;
    return BlocBuilder<ProjectsCubit, ProjectsState>(
      builder: (context, state) {
        final disabled = state.isCreating;
        final name = _LabeledTextField(
          key: const Key('project_name_field'),
          controller: _nameController,
          label: parent == null ? 'Название' : 'Название подпроекта',
          required: true,
          hint: 'Введите название',
          enabled: !disabled,
          textInputAction: TextInputAction.next,
          validator: _required(tr(context, 'Укажите название')),
        );
        final description = _LabeledTextField(
          key: const Key('project_description_field'),
          controller: _descriptionController,
          label: 'Описание · необязательно',
          enabled: !disabled,
          minLines: 2,
          maxLines: 4,
          textInputAction: TextInputAction.newline,
        );
        final cover = ProjectCoverPicker(
          expandedPresets: true,
          url: projectCoverPreview(_cover),
          onChanged: (value) => setState(() => _cover = value),
          onPicking: (value) => setState(() => _pickingCover = value),
          enabled: !disabled,
        );
        return PopScope(
          canPop: !disabled,
          child: AnimatedPadding(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: EdgeInsets.only(bottom: keyboardInset),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.92,
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _ProjectSheetHeader(
                      parentName: parent?.name,
                      onClose: disabled ? null : _close,
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.xs,
                          AppSpacing.md,
                          AppSpacing.lg,
                        ),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              _ProjectFormGroup(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    name,
                                    const SizedBox(height: AppSpacing.smMd),
                                    if (parent == null) ...[
                                      _WorkspaceField(
                                        workspaces: widget.workspaces,
                                        selected: _workspace,
                                        enabled: !disabled,
                                        onChanged: (workspace) {
                                          if (workspace == null) return;
                                          setState(
                                            () => _workspace = workspace,
                                          );
                                        },
                                      ),
                                      const SizedBox(height: AppSpacing.smMd),
                                    ],
                                    description,
                                  ],
                                ),
                              ),
                              const SizedBox(height: AppSpacing.smMd),
                              _ProjectFormGroup(child: cover),
                              if (state.creationError case final error?) ...[
                                const SizedBox(height: AppSpacing.md),
                                _ErrorBanner(message: error),
                              ],
                              const SizedBox(height: AppSpacing.mdLg),
                              FilledButton(
                                key: const Key('submit_project_button'),
                                onPressed: disabled || _pickingCover
                                    ? null
                                    : _submit,
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(
                                    AppSpacing.touchTarget,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.smMd,
                                  ),
                                  backgroundColor: colors.accent,
                                  foregroundColor: colors.onAccent,
                                  shape: const StadiumBorder(),
                                ),
                                child: Text(
                                  tr(
                                    context,
                                    disabled
                                        ? 'Создание…'
                                        : parent == null
                                        ? 'Создать проект'
                                        : 'Создать подпроект',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  String? Function(String?) _required(String message) {
    return (value) => value == null || value.trim().isEmpty ? message : null;
  }
}

class _ProjectSheetHeader extends StatelessWidget {
  const _ProjectSheetHeader({required this.parentName, required this.onClose});

  final String? parentName;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.mdLg,
        AppSpacing.mdLg,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    tr(
                      context,
                      parentName == null ? 'Новый проект' : 'Новый подпроект',
                    ),
                    style: AppTypography.pageTitle(context),
                  ),
                ),
                if (parentName != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    tr(context, 'Родительский проект: {p0}', {
                      'p0': parentName!,
                    }),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body(
                      context,
                    )?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.smMd),
          AppComposerSurface(
            circular: true,
            child: IconButton(
              tooltip: tr(context, 'Закрыть'),
              onPressed: onClose,
              constraints: const BoxConstraints.tightFor(
                width: AppSpacing.touchTarget,
                height: AppSpacing.touchTarget,
              ),
              icon: const Icon(LucideIcons.x, size: AppIconSizes.standard),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProjectFormGroup extends StatelessWidget {
  const _ProjectFormGroup({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: colors.dark ? colors.quietSurface : colors.canvas,
      borderRadius: BorderRadius.circular(AppSpacing.lg),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: child,
      ),
    );
  }
}

class _LabeledTextField extends StatelessWidget {
  const _LabeledTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    required this.enabled,
    this.required = false,
    this.validator,
    this.minLines,
    this.maxLines = 1,
    this.textInputAction,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool enabled;
  final bool required;
  final String? Function(String?)? validator;
  final int? minLines;
  final int maxLines;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) {
    final fieldLabel = tr(context, label);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FieldLabel(label: fieldLabel, required: required),
        const SizedBox(height: 7),
        AppComposerSurface(
          child: Semantics(
            label: fieldLabel,
            child: TextFormField(
              controller: controller,
              enabled: enabled,
              minLines: minLines,
              maxLines: maxLines,
              textInputAction: textInputAction,
              validator: validator,
              style: AppTypography.body(context),
              decoration: _composerDecoration(
                context,
                hint: trn(context, hint),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.label, this.required = false});

  final String label;
  final bool required;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          TextSpan(text: label),
          if (required)
            TextSpan(
              text: ' *',
              style: TextStyle(color: colors.error),
            ),
        ],
      ),
      maxLines: 2,
      style: GoogleFonts.inter(
        fontSize: 13,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: colors.ink,
      ),
    );
  }
}

class _WorkspaceField extends StatelessWidget {
  const _WorkspaceField({
    required this.workspaces,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final List<WorkspaceModel> workspaces;
  final WorkspaceModel selected;
  final bool enabled;
  final ValueChanged<WorkspaceModel?> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final items = workspaces.any((workspace) => workspace.id == selected.id)
        ? workspaces
        : <WorkspaceModel>[selected, ...workspaces];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _FieldLabel(label: tr(context, 'workspace')),
        const SizedBox(height: 7),
        AppComposerSurface(
          child: Semantics(
            label: tr(context, 'workspace'),
            child: DropdownButtonFormField<WorkspaceModel>(
              key: const Key('project_workspace_dropdown'),
              initialValue: selected,
              isExpanded: true,
              icon: const Icon(
                LucideIcons.chevronDown,
                size: AppIconSizes.standard,
              ),
              borderRadius: BorderRadius.circular(AppRadius.lg),
              dropdownColor: colors.quietSurface,
              style: AppTypography.body(context)?.copyWith(color: colors.ink),
              decoration: _composerDecoration(context),
              onChanged: enabled ? onChanged : null,
              selectedItemBuilder: (context) => items
                  .map((workspace) => _WorkspaceOption(workspace: workspace))
                  .toList(growable: false),
              items: items
                  .map(
                    (workspace) => DropdownMenuItem<WorkspaceModel>(
                      value: workspace,
                      child: _WorkspaceOption(workspace: workspace),
                    ),
                  )
                  .toList(growable: false),
            ),
          ),
        ),
      ],
    );
  }
}

class _WorkspaceOption extends StatelessWidget {
  const _WorkspaceOption({required this.workspace});

  final WorkspaceModel workspace;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        _WorkspaceMark(workspace: workspace),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            workspace.name.isEmpty
                ? tr(context, 'Без названия')
                : workspace.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _WorkspaceMark extends StatelessWidget {
  const _WorkspaceMark({required this.workspace});

  final WorkspaceModel workspace;

  @override
  Widget build(BuildContext context) {
    final name = workspace.name.trim();
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _parseWorkspaceColor(workspace.color),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        name.isEmpty ? 'W' : name.characters.first.toUpperCase(),
        style: GoogleFonts.inter(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.error.withValues(alpha: .08),
        border: Border.all(color: colors.error.withValues(alpha: .35)),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(
        message,
        style: GoogleFonts.inter(fontSize: 13, color: colors.error),
      ),
    );
  }
}

InputDecoration _composerDecoration(BuildContext context, {String? hint}) {
  final colors = AppColors.of(context);
  const border = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(22)),
    borderSide: BorderSide.none,
  );
  final errorBorder = border.copyWith(
    borderSide: BorderSide(color: colors.error),
  );
  return InputDecoration(
    hintText: hint,
    filled: false,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    constraints: const BoxConstraints(minHeight: 44),
    border: border,
    enabledBorder: border,
    disabledBorder: border,
    focusedBorder: border,
    errorBorder: errorBorder,
    focusedErrorBorder: errorBorder,
  );
}

Color _parseWorkspaceColor(String? value) {
  final hex = value?.replaceFirst('#', '').trim();
  if (hex == null || (hex.length != 6 && hex.length != 8)) {
    return AppColors.accent;
  }
  final parsed = int.tryParse(hex, radix: 16);
  if (parsed == null) return AppColors.accent;
  return Color(hex.length == 6 ? 0xFF000000 | parsed : parsed);
}
