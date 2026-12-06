import 'project_cover_picker.dart';

import 'package:jospar/core/localization/app_translations.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/project_model.dart';
import '../../domain/entities/create_project_request.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../../core/theme/app_icon_sizes.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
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
    backgroundColor: AppColors.of(context).canvas,
    barrierColor: Colors.black.withValues(alpha: 0.36),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
    return BlocBuilder<ProjectsCubit, ProjectsState>(
      builder: (context, state) {
        final disabled = state.isCreating;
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _SheetHeader(
                    disabled: disabled,
                    onClose: _close,
                    parentName: widget.parent?.name,
                  ),
                  Divider(height: 1, color: colors.border),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            _LabeledTextField(
                              key: const Key('project_name_field'),
                              controller: _nameController,
                              label: 'Название',
                              required: true,
                              hint: 'Название проекта',
                              enabled: !disabled,
                              textInputAction: TextInputAction.next,
                              validator: _required(
                                tr(context, 'Укажите название'),
                              ),
                            ),
                            const SizedBox(height: 16),
                            if (widget.parent == null) ...[
                              _WorkspaceField(
                                workspaces: widget.workspaces,
                                selected: _workspace,
                                enabled: !disabled,
                                onChanged: (workspace) {
                                  if (workspace == null) return;
                                  setState(() => _workspace = workspace);
                                },
                              ),
                              const SizedBox(height: 16),
                            ],
                            _LabeledTextField(
                              key: const Key('project_description_field'),
                              controller: _descriptionController,
                              label: 'Описание',
                              hint: 'Краткое описание проекта...',
                              enabled: !disabled,
                              minLines: 3,
                              maxLines: 4,
                              textInputAction: TextInputAction.newline,
                            ),
                            const SizedBox(height: 16),
                            ProjectCoverPicker(
                              url: projectCoverPreview(_cover),
                              onChanged: (value) =>
                                  setState(() => _cover = value),
                              onPicking: (value) =>
                                  setState(() => _pickingCover = value),
                              enabled: !disabled,
                            ),
                            if (state.creationError
                                case final error?) ...<Widget>[
                              const SizedBox(height: 16),
                              _ErrorBanner(message: error),
                            ],
                            const SizedBox(height: 20),
                            _FooterActions(
                              isCreating: disabled,
                              onCancel: _close,
                              onSubmit: _pickingCover ? null : _submit,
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
        );
      },
    );
  }

  String? Function(String?) _required(String message) {
    return (value) => value == null || value.trim().isEmpty ? message : null;
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.disabled,
    required this.onClose,
    this.parentName,
  });

  final String? parentName;

  final bool disabled;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.outgoingMessage,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              LucideIcons.folder,
              size: AppIconSizes.standard,
              color: colors.accent,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(
                    context,
                    parentName == null ? 'Новый проект' : 'Новый подпроект',
                  ),
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: colors.ink,
                  ),
                ),
                if (parentName != null)
                  Text(
                    tr(context, 'Родительский проект: {p0}', {
                      'p0': parentName!,
                    }),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(fontSize: 13, color: colors.muted),
                  ),
              ],
            ),
          ),
          IconButton.outlined(
            tooltip: tr(context, 'Закрыть'),
            onPressed: disabled ? null : onClose,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(44),
              side: BorderSide(color: colors.border),
              foregroundColor: colors.ink,
              disabledForegroundColor: colors.muted,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            icon: const Icon(LucideIcons.x, size: AppIconSizes.standard),
          ),
        ],
      ),
    );
  }
}

class _LabeledTextField extends StatelessWidget {
  const _LabeledTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.enabled,
    this.required = false,
    this.validator,
    this.minLines,
    this.maxLines = 1,
    this.textInputAction,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final bool enabled;
  final bool required;
  final String? Function(String?)? validator;
  final int? minLines;
  final int maxLines;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _FieldLabel(label: label, required: required),
        const SizedBox(height: 7),
        TextFormField(
          controller: controller,
          enabled: enabled,
          minLines: minLines,
          maxLines: maxLines,
          textInputAction: textInputAction,
          validator: validator,
          style: GoogleFonts.inter(fontSize: 15, color: colors.ink),
          decoration: _inputDecoration(context, hint: hint),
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
        DropdownButtonFormField<WorkspaceModel>(
          key: const Key('project_workspace_dropdown'),
          initialValue: selected,
          isExpanded: true,
          icon: const Icon(
            LucideIcons.chevronDown,
            size: AppIconSizes.standard,
          ),
          borderRadius: BorderRadius.circular(12),
          dropdownColor: colors.quietSurface,
          style: GoogleFonts.inter(fontSize: 15, color: colors.ink),
          decoration: _inputDecoration(context),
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

class _FooterActions extends StatelessWidget {
  const _FooterActions({
    required this.isCreating,
    required this.onCancel,
    required this.onSubmit,
  });

  final bool isCreating;
  final VoidCallback onCancel;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final base = Theme.of(context).brightness == Brightness.dark
        ? FTheme.neutral.dark.touch
        : FTheme.neutral.light.touch;
    return FTheme(
      data: FThemeData(
        touch: true,
        colors: base.colors.copyWith(
          primary: colors.accent,
          primaryForeground: colors.onAccent,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow =
              constraints.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(1) > 1.3;
          final cancel = SizedBox(
            height: 48,
            width: double.infinity,
            child: FButton(
              key: const Key('cancel_project_button'),
              variant: FButtonVariant.outline,
              onPress: isCreating ? null : onCancel,
              child: Flexible(
                child: Text(
                  tr(context, 'Отмена'),
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          );
          final submit = SizedBox(
            height: 48,
            width: double.infinity,
            child: FButton(
              key: const Key('submit_project_button'),
              onPress: isCreating ? null : onSubmit,
              child: isCreating
                  ? SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.onAccent,
                      ),
                    )
                  : Flexible(
                      child: Text(
                        tr(context, 'Создать проект'),
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
            ),
          );

          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(width: double.infinity, child: submit),
                const SizedBox(height: 10),
                SizedBox(width: double.infinity, child: cancel),
              ],
            );
          }
          return Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              Expanded(flex: 2, child: cancel),
              const SizedBox(width: 12),
              Expanded(flex: 3, child: submit),
            ],
          );
        },
      ),
    );
  }
}

InputDecoration _inputDecoration(BuildContext context, {String? hint}) {
  final colors = AppColors.of(context);
  OutlineInputBorder border(Color color, [double width = 1]) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  return InputDecoration(
    hintText: hint,
    counterText: '',
    hintStyle: GoogleFonts.inter(color: colors.muted),
    filled: true,
    fillColor: colors.subtleSurface,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    border: border(Colors.transparent),
    enabledBorder: border(Colors.transparent),
    disabledBorder: border(Colors.transparent),
    focusedBorder: border(colors.accent),
    errorBorder: border(colors.error),
    focusedErrorBorder: border(colors.error),
    errorStyle: GoogleFonts.inter(fontSize: 11, color: colors.error),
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
