import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import '../../domain/entities/project_model.dart';
import '../cubit/projects_cubit.dart';
import '../utils/project_move.dart';
import '../utils/project_tree.dart';

class ProjectDragPreview extends ChangeNotifier {
  final _keys = <String, GlobalKey>{};
  GlobalKey keyFor(String id) =>
      _keys.putIfAbsent(id, () => GlobalKey(debugLabel: 'project-drag-$id'));
  List<ProjectModel>? _snapshot;
  List<ProjectModel>? projects;
  String? sourceId;
  ProjectMove? move;
  Offset? _lastPointer;

  void start(List<ProjectModel> snapshot, String id) {
    _snapshot = snapshot;
    sourceId = id;
    move = null;
    _lastPointer = null;
  }

  void hover(ProjectMove next, Offset pointer) {
    if (_snapshot == null || sourceId == null || next == move) return;
    // Reflow alone must not change the target underneath a stationary pointer.
    if (_lastPointer != null && (pointer - _lastPointer!).distance < 6) return;
    _lastPointer = pointer;
    move = next;
    projects = applyProjectMove(_snapshot!, sourceId!, next);
    notifyListeners();
  }

  void finish() {
    if (_snapshot == null) return;
    _snapshot = null;
    projects = null;
    sourceId = null;
    move = null;
    _lastPointer = null;
    notifyListeners();
  }
}

class ProjectDragScope extends InheritedWidget {
  const ProjectDragScope({
    super.key,
    required this.active,
    this.preview,
    required super.child,
  });
  final ValueNotifier<bool> active;
  final ProjectDragPreview? preview;
  static ValueNotifier<bool> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProjectDragScope>()!.active;
  static ProjectDragPreview? previewOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProjectDragScope>()?.preview;
  @override
  bool updateShouldNotify(ProjectDragScope oldWidget) =>
      active != oldWidget.active || preview != oldWidget.preview;
}

Future<void> _move(
  BuildContext context,
  ProjectModel source,
  ProjectMove move,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final error = await context.read<ProjectsCubit>().moveProject(
    source.id,
    move,
  );
  if (context.mounted && error != null) {
    messenger.showSnackBar(SnackBar(content: Text(error)));
  }
}

class ProjectDrag extends StatefulWidget {
  const ProjectDrag({super.key, required this.project, required this.child});
  final ProjectModel project;
  final Widget child;
  @override
  State<ProjectDrag> createState() => _ProjectDragState();
}

class _ProjectDragState extends State<ProjectDrag> {
  final _captureKey = GlobalKey();
  final _image = ValueNotifier<ui.Image?>(null);
  Size _size = Size.zero;

  Future<void> _capture() async {
    final boundary = _captureKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.hasSize) return;
    setState(() => _size = boundary.size);
    if (boundary.debugNeedsPaint) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !boundary.attached || boundary.debugNeedsPaint) return;
    }
    final image = await boundary.toImage(
      pixelRatio: MediaQuery.devicePixelRatioOf(context).clamp(1, 2),
    );
    if (!mounted) {
      image.dispose();
      return;
    }
    final old = _image.value;
    _image.value = image;
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  bool _mouse = false;
  Timer? _scrollTimer;
  double _scrollDelta = 0;

  @override
  void dispose() {
    _scrollTimer?.cancel();
    _image.value?.dispose();
    _image.dispose();
    super.dispose();
  }

  void _autoScroll(DragUpdateDetails details) {
    final scroll = Scrollable.maybeOf(context);
    if (scroll == null) return;
    final box = scroll.context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final y = box.globalToLocal(details.globalPosition).dy;
    _scrollDelta = y < 60
        ? -6
        : y > box.size.height - 60
        ? 6
        : 0;
    _scrollTimer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted || !scroll.position.hasPixels || _scrollDelta == 0) return;
      final position = scroll.position;
      position.jumpTo(
        (position.pixels + _scrollDelta).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    });
  }

  ProjectModel _current(ProjectModel project) {
    final roots = buildProjectTree(
      context.read<ProjectsCubit>().state.projects,
    );
    return [
          for (final root in roots) root,
          for (final root in roots) ...projectDescendants(root),
        ].where((p) => p.id == project.id).firstOrNull ??
        project;
  }

  @override
  Widget build(BuildContext context) {
    final active = ProjectDragScope.of(context);
    final source = _current(widget.project);
    final preview = ProjectDragScope.previewOf(context);
    final busy = context.select(
      (ProjectsCubit cubit) =>
          cubit.state.isUpdating ||
          cubit.state.isMoving ||
          cubit.state.isLoading ||
          cubit.state.isCreating,
    );
    if (source.parentId != null) return widget.child;
    final feedback = ValueListenableBuilder<ui.Image?>(
      valueListenable: _image,
      builder: (_, image, _) => SizedBox(
        key: const Key('project-drag-feedback'),
        width: _size.width,
        height: _size.height,
        child: RawImage(image: image, fit: BoxFit.fill),
      ),
    );
    void hover(DragTargetDetails<ProjectModel> details) {
      if (busy || details.data.id == source.id) return;
      final order = buildProjectTree(
        preview?.projects ?? context.read<ProjectsCubit>().state.projects,
      );
      final from = order.indexWhere((p) => p.id == details.data.id);
      final to = order.indexWhere((p) => p.id == source.id);
      final next = projectMove(
        _current(details.data),
        source,
        from < to ? 'after' : 'before',
      );
      if (next != null) preview?.hover(next, details.offset);
    }

    final target = DragTarget<ProjectModel>(
      onWillAcceptWithDetails: (details) {
        final valid =
            !busy &&
            _current(details.data).parentId == null &&
            (details.data.id == source.id ||
                projectMove(_current(details.data), source, 'before') != null);
        if (valid && details.data.id != source.id) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) hover(details);
          });
        }
        return valid;
      },
      onMove: hover,
      onAcceptWithDetails: (details) {
        final order = buildProjectTree(
          context.read<ProjectsCubit>().state.projects,
        );
        final from = order.indexWhere((p) => p.id == details.data.id);
        final to = order.indexWhere((p) => p.id == source.id);
        final requested = projectMove(
          _current(details.data),
          source,
          from < to ? 'after' : 'before',
        );
        final move = details.data.id == source.id
            ? preview?.move
            : requested == null
            ? null
            : preview?.move ?? requested;
        if (!busy && _current(details.data).parentId == null && move != null) {
          _move(context, details.data, move);
        }
      },
      builder: (context, candidates, rejected) => Opacity(
        opacity: preview?.sourceId == source.id ? .25 : 1,
        child: widget.child,
      ),
    );
    void start() {
      preview?.start(context.read<ProjectsCubit>().state.projects, source.id);
      active.value = true;
      setState(() {});
    }

    void end(DraggableDetails _) {
      _scrollTimer?.cancel();
      _scrollTimer = null;
      active.value = false;
      preview?.finish();
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _capture(),
      child: RepaintBoundary(
        key: _captureKey,
        child: MouseRegion(
          onEnter: (event) {
            final mouse = event.kind == PointerDeviceKind.mouse;
            if (mouse != _mouse) setState(() => _mouse = mouse);
          },
          child: _mouse
              ? Draggable<ProjectModel>(
                  data: source,
                  maxSimultaneousDrags: busy ? 0 : 1,
                  dragAnchorStrategy: childDragAnchorStrategy,
                  feedback: feedback,
                  onDragStarted: start,
                  onDragUpdate: _autoScroll,
                  onDragEnd: end,
                  childWhenDragging: target,
                  child: target,
                )
              : LongPressDraggable<ProjectModel>(
                  data: source,
                  maxSimultaneousDrags: busy ? 0 : 1,
                  delay: const Duration(milliseconds: 350),
                  dragAnchorStrategy: childDragAnchorStrategy,
                  feedback: feedback,
                  onDragStarted: start,
                  onDragUpdate: _autoScroll,
                  onDragEnd: end,
                  childWhenDragging: target,
                  child: target,
                ),
        ),
      ),
    );
  }
}
