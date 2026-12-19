import 'package:jospar/features/chat/presentation/widgets/video_note_message.dart';
import 'package:jospar/features/chat/presentation/widgets/video_note_capture.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jospar/features/tasks/presentation/widgets/task_comment_attachment.dart';
import 'package:jospar/features/tasks/presentation/widgets/task_checklists_editor.dart';
import 'package:jospar/features/tasks/presentation/cubit/task_details_state.dart';
import 'package:jospar/core/di/service_locator.dart';
import 'package:jospar/features/planner/domain/entities/planner_checklist_source.dart';
import 'package:jospar/features/planner/domain/repositories/planner_repository.dart';
import 'task_test_app.dart';
import 'package:jospar/features/projects/domain/entities/project_task_model.dart';
import 'package:jospar/features/projects/domain/entities/task_assignee_model.dart';
import 'package:jospar/features/projects/domain/entities/task_epic_model.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/core/theme/app_theme.dart';
import 'package:jospar/features/profile/domain/entities/user_profile.dart';
import 'package:jospar/features/profile/domain/repositories/profile_repository.dart';
import 'package:jospar/features/tasks/domain/entities/kanban_column_model.dart';
import 'package:jospar/features/tasks/data/models/task_detail_model.dart';
import 'package:jospar/features/tasks/domain/repositories/task_details_repository.dart';
import 'package:jospar/features/tasks/presentation/cubit/task_details_cubit.dart';
import 'package:jospar/features/tasks/presentation/screens/task_details_screen.dart';

Future<void> _expandSection(WidgetTester tester, String title) async {
  final section = find.byKey(ValueKey('task-section-$title'));
  await tester.scrollUntilVisible(
    section,
    180,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(section);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('discussion video hold routes release and swipe cancellation', (
    tester,
  ) async {
    final cubit = TaskDetailsCubit(_DetailsRepository(), _ProfileRepository());
    addTearDown(cubit.close);
    await cubit.load('task-1');
    await tester.pumpWidget(
      TaskTestApp(
        home: BlocProvider.value(
          value: cubit,
          child: const TaskDetailsScreen(taskId: 'task-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final camera = find.byKey(const Key('discussion-video-note'));
    final input = find.byKey(const Key('discussion_input'));
    final send = find.byKey(const Key('discussion_send'));
    final attach = find.byKey(const Key('discussion_attach'));
    final microphone = find.byKey(const Key('voice-record'));
    final actionPosition = tester.getCenter(camera);
    expect(actionPosition.dx, greaterThan(tester.getRect(attach).right));
    expect(actionPosition.dx, lessThan(tester.getRect(input).left));
    final microphonePosition = tester.getCenter(microphone);
    await tester.enterText(input, 'Черновик');
    await tester.pump();
    expect(camera, findsNothing);
    expect(tester.getCenter(send), microphonePosition);
    tester.widget<TextField>(input).focusNode!.unfocus();
    await tester.pump();
    expect(camera, findsOneWidget);
    await tester.enterText(input, '');
    tester.widget<TextField>(input).focusNode!.unfocus();
    await tester.pump();
    expect(send, findsNothing);
    expect(microphone, findsOneWidget);
    final recorder = find.byType(VideoNoteCapture);
    final release = await tester.startGesture(tester.getCenter(camera));
    await tester.pump(const Duration(milliseconds: 550));
    final hold = tester.widget<VideoNoteCapture>(recorder).holdAction!;
    expect(hold.value, VideoNoteHoldAction.holding);
    await release.up();
    expect(hold.value, VideoNoteHoldAction.release);
    await tester.pump();
    await tester.tap(find.byIcon(LucideIcons.x).hitTestable().last);
    await tester.pumpAndSettle();
    expect(recorder, findsNothing);

    final cancel = await tester.startGesture(tester.getCenter(camera));
    await tester.pump(const Duration(milliseconds: 550));
    await cancel.moveBy(const Offset(-90, 0));
    await cancel.up();
    expect(hold.value, VideoNoteHoldAction.cancel);
    await tester.pumpAndSettle();
    expect(recorder, findsNothing);

    await tester.tap(camera);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(tester.widget<VideoNoteCapture>(recorder).quickTap, isTrue);
    await tester.tap(find.byIcon(LucideIcons.x).hitTestable().last);
    await tester.pumpAndSettle();
    expect(recorder, findsNothing);
  });

  testWidgets('keeps discussion open despite a saved collapsed preference', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'task-section:user-1:task-1:discussion': false,
    });
    final preferences = await SharedPreferences.getInstance();
    sl.registerSingleton<SharedPreferences>(preferences);
    addTearDown(() => sl.unregister<SharedPreferences>());
    final cubit = TaskDetailsCubit(
      _DiscussionRepository(),
      _ProfileRepository(),
    );
    addTearDown(cubit.close);
    await cubit.load('task-1');

    Future<void> open() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        TaskTestApp(
          home: BlocProvider.value(
            value: cubit,
            child: const TaskDetailsScreen(taskId: 'task-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final description = find.text('Описание задачи');
    final discussion = find.byKey(const Key('discussion_input'));
    await open();
    expect(description, findsOneWidget);
    expect(discussion, findsOneWidget);
    final heading = find.byKey(const ValueKey('task-section-Обсуждение'));
    expect(tester.widget<InkWell>(heading).onTap, isNull);
    expect(
      find.byKey(const ValueKey('section-disclosure-Обсуждение')),
      findsNothing,
    );
    await open();
    expect(discussion.hitTestable(), findsOneWidget);
    expect(
      find.byKey(const PageStorageKey('discussion-messages')),
      findsOneWidget,
    );
    await tester.enterText(discussion, 'Новый комментарий');
    await tester.pump();
    expect(find.byKey(const Key('discussion_send')), findsOneWidget);
    expect(description, findsOneWidget);
  });

  testWidgets('renders compatible video notes as round players', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskCommentAttachment(
            file: const TaskFileModel(
              id: 'video',
              name: 'video-note-1234-8s.mp4',
              type: 'video/mp4',
              dataUrl: 'data:video/mp4;base64,AA==',
            ),
            onOpen: () {},
          ),
        ),
      ),
    );
    expect(
      find.byKey(const Key('video-note-video-note-1234-8s.mp4')),
      findsOneWidget,
    );
    expect(find.text('0:08'), findsOneWidget);

    const signedUrl =
        'https://files.example.test/recording?signature=test#reference';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskCommentAttachment(
            file: TaskFileModel.fromJson({
              'id': 'stored-video',
              'name': 'video-note-1796586637479-5s.mp4',
              'size': '477184',
              'type': 'video/mp4',
              'url': signedUrl,
            }),
            onOpen: () {},
          ),
        ),
      ),
    );
    final player = tester.widget<VideoNotePlayer>(find.byType(VideoNotePlayer));
    expect(player.networkSource, Uri.parse(signedUrl));
    expect(player.showPreview, isTrue);
    expect(find.byType(ClipOval), findsOneWidget);
    expect(find.text('0:05'), findsOneWidget);
    expect(find.text('video-note-1796586637479-5s.mp4'), findsNothing);
  });

  testWidgets('title tap validates, retries failed save, saves and cancels', (
    tester,
  ) async {
    final repository = _TitleRepository();
    final cubit = TaskDetailsCubit(repository, _ProfileRepository());
    addTearDown(cubit.close);
    await cubit.load('task-1');
    await tester.pumpWidget(
      TaskTestApp(
        theme: AppTheme.light,
        home: BlocProvider.value(
          value: cubit,
          child: const TaskDetailsScreen(taskId: 'task-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('task-title-edit')));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('task-title-field'));
    await tester.enterText(field, '   ');
    await tester.tap(find.byKey(const Key('task-title-save')));
    await tester.pumpAndSettle();
    expect(find.text('Введите название задачи'), findsOneWidget);
    expect(repository.calls, 0);
    await tester.enterText(field, '  Новое название  ');
    repository.fail = true;
    await tester.tap(find.byKey(const Key('task-title-save')));
    await tester.pumpAndSettle();
    expect(cubit.state.task!.title, 'Мобильная задача');
    expect(field, findsOneWidget);
    expect(
      tester.widget<TextField>(field).controller!.text,
      '  Новое название  ',
    );
    repository.fail = false;
    await tester.tap(find.byKey(const Key('task-title-save')));
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(cubit.state.task!.title, 'Новое название');
    expect(find.text('Новое название'), findsOneWidget);
    await tester.tap(find.byKey(const Key('task-title-edit')));
    await tester.pumpAndSettle();
    await tester.enterText(field, 'Не сохранять');
    await tester.tap(find.byKey(const Key('task-title-cancel')));
    await tester.pumpAndSettle();
    expect(cubit.state.task!.title, 'Новое название');
    expect(repository.calls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'HTML description is readable in the card and editor without changing source on save',
    (tester) async {
      final repository = _HtmlDetailsRepository();
      final cubit = TaskDetailsCubit(repository, _ProfileRepository());
      addTearDown(cubit.close);
      await cubit.load('task-1');
      await tester.pumpWidget(
        TaskTestApp(
          home: BlocProvider.value(
            value: cubit,
            child: const TaskDetailsScreen(taskId: 'task-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Школа & библиотека', findRichText: true),
        findsOneWidget,
      );
      expect(find.text(_HtmlDetailsRepository.html), findsNothing);
      await tester.tap(
        find.textContaining('Школа & библиотека', findRichText: true),
      );
      await tester.pumpAndSettle();
      final editor = find.widgetWithText(TextField, 'Школа & библиотека');
      expect(editor, findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Сохранить'));
      await tester.pumpAndSettle();
      expect(repository.saved, isNull);
      expect(cubit.state.detail.description, _HtmlDetailsRepository.html);
      await tester.tap(
        find.textContaining('Школа & библиотека', findRichText: true),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Школа & библиотека'),
        'Новое описание',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Сохранить'));
      await tester.pumpAndSettle();
      expect(repository.saved?.description, '<p>Новое описание</p>');
      expect(
        find.textContaining('Новое описание', findRichText: true),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'task opens inline discussion at the latest comment below files and history',
    (tester) async {
      final cubit = TaskDetailsCubit(
        _DiscussionRepository(commentCount: 6),
        _ProfileRepository(),
      );
      addTearDown(cubit.close);
      await cubit.load('task-1');
      await tester.pumpWidget(
        TaskTestApp(
          home: BlocProvider.value(
            value: cubit,
            child: const TaskDetailsScreen(taskId: 'task-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final messages = find.byKey(const PageStorageKey('discussion-messages'));
      expect(find.byKey(const Key('open-task-discussion')), findsNothing);
      expect(find.byKey(const Key('discussion_input')), findsOneWidget);
      final files = find.byKey(const ValueKey('task-section-Файлы'));
      final history = find.byKey(const ValueKey('task-section-История'));
      final discussion = find.byKey(const ValueKey('task-section-Обсуждение'));
      for (final section in [files, history]) {
        expect(
          tester.getBottomLeft(section).dy,
          lessThan(tester.getTopLeft(discussion).dy),
        );
      }
      await tester.ensureVisible(messages);
      await tester.pumpAndSettle();
      expect(find.text('Сообщение 5').hitTestable(), findsOneWidget);
      final controller = tester.widget<ListView>(messages).controller!;
      expect(controller.position.pixels, controller.position.minScrollExtent);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('comment-bubble-own')),
        200,
        scrollable: find.descendant(
          of: messages,
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.byKey(const ValueKey('comment-bubble-own')), findsOneWidget);
    },
  );

  testWidgets(
    'reply button appears on an incoming mention and focuses the draft',
    (tester) async {
      final cubit = TaskDetailsCubit(
        _DiscussionRepository(incomingText: '<p>@[Данияр Исаев] проверь</p>'),
        _ProfileRepository(),
      );
      addTearDown(cubit.close);
      await cubit.load('task-1');
      await tester.pumpWidget(
        TaskTestApp(
          home: BlocProvider.value(
            value: cubit,
            child: const TaskDetailsScreen(taskId: 'task-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final reply = find.byKey(const ValueKey('comment-reply-other'));
      expect(find.byKey(const ValueKey('comment-reply-own')), findsNothing);
      expect(find.byKey(const ValueKey('comment-reply-unknown')), findsNothing);
      await Scrollable.ensureVisible(tester.element(reply), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(reply.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('@Алина '), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
    },
  );

  testWidgets(
    'fullscreen discussion fills the screen and keeps the comment draft',
    (tester) async {
      final cubit = TaskDetailsCubit(
        _DiscussionRepository(commentCount: 20),
        _ProfileRepository(),
      );
      addTearDown(cubit.close);
      await cubit.load('task-1');
      await tester.pumpWidget(
        TaskTestApp(
          home: BlocProvider.value(
            value: cubit,
            child: const TaskDetailsScreen(taskId: 'task-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final input = find.byKey(const Key('discussion_input'));
      final messages = find.byKey(const PageStorageKey('discussion-messages'));
      final fullscreen = find.byTooltip('Открыть на весь экран');
      final draft = 'Черновик комментария';
      await tester.enterText(input, draft);
      await tester.ensureVisible(fullscreen);
      await tester.pumpAndSettle();
      final inlineHeight = tester.getSize(messages).height;
      await tester.tap(fullscreen);
      await tester.pumpAndSettle();

      expect(find.text('Описание задачи'), findsNothing);
      expect(find.text(draft), findsOneWidget);
      expect(tester.getSize(messages).height, greaterThan(inlineHeight));
      expect(
        find.byKey(const Key('discussion_send')).hitTestable(),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Вернуться к задаче'));
      await tester.pumpAndSettle();
      expect(find.text('Описание задачи'), findsOneWidget);
      expect(find.text(draft), findsOneWidget);

      await tester.ensureVisible(fullscreen);
      await tester.tap(fullscreen);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(fullscreen, findsOneWidget);
      expect(find.text(draft), findsOneWidget);
    },
  );

  testWidgets(
    'discussion places own messages right and others left by user id',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      tester.platformDispatcher.supportsShowingSystemContextMenu = true;
      addTearDown(
        tester.platformDispatcher.resetSupportsShowingSystemContextMenu,
      );

      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final cubit = TaskDetailsCubit(
        _DiscussionRepository(),
        _ProfileRepository(),
      );
      addTearDown(cubit.close);
      await cubit.load('task-1');
      await tester.pumpWidget(
        TaskTestApp(
          theme: AppTheme.dark,
          home: BlocProvider.value(
            value: cubit,
            child: const TaskDetailsScreen(taskId: 'task-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final messages = find.byKey(const PageStorageKey('discussion-messages'));
      await tester.ensureVisible(messages);
      await tester.pumpAndSettle();
      final scroll = tester.widget<ListView>(messages).controller!;
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Align>(find.byKey(const ValueKey('comment-alignment-own')))
            .alignment,
        Alignment.centerRight,
      );
      expect(
        tester
            .widget<Align>(
              find.byKey(const ValueKey('comment-alignment-other')),
            )
            .alignment,
        Alignment.centerLeft,
      );
      expect(find.text('Вы'), findsNothing);
      expect(
        tester.widget<Text>(find.text('Моё сообщение')).style!.color,
        const AppPalette(true).ink,
      );
      final bubble = tester.widget<Container>(
        find.byKey(const ValueKey('comment-bubble-own')),
      );
      final decoration = bubble.decoration! as BoxDecoration;
      expect(decoration.color, const AppPalette(true).outgoingMessage);
      expect(
        (decoration.borderRadius! as BorderRadius).bottomRight,
        const Radius.circular(6),
      );

      scroll.jumpTo(scroll.position.minScrollExtent);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Align>(
              find.byKey(const ValueKey('comment-alignment-unknown')),
            )
            .alignment,
        Alignment.centerLeft,
      );
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      final input = find.byKey(const Key('discussion_input'));
      expect(
        tester.getBottomLeft(find.byKey(const Key('discussion-docked'))).dy,
        568,
      );
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isFalse);
      for (final key in [
        'discussion_attach',
        'discussion-video-note',
        'voice-record',
      ]) {
        expect(tester.getSize(find.byKey(Key(key))), const Size.square(44));
      }
      expect(tester.getSize(input).height, greaterThanOrEqualTo(44));

      await tester.ensureVisible(input);
      await tester.enterText(input, 'Проверь');
      tester.view.viewInsets = const FakeViewPadding(bottom: 120);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final dock = find.byKey(const Key('discussion-docked'));
      expect(dock, findsOneWidget);
      expect(tester.getBottomLeft(dock).dy, 568 - 120);
      final pinnedPosition = tester.getCenter(input);
      final pageScroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      pageScroll.position.jumpTo(pageScroll.position.pixels - 24);
      await tester.pumpAndSettle();
      expect(tester.getCenter(input), pinnedPosition);

      final field = tester.widget<TextField>(input);
      final editable = tester.state<EditableTextState>(
        find.descendant(of: input, matching: find.byType(EditableText)),
      );
      expect(
        field.contextMenuBuilder?.call(editable.context, editable),
        isA<AdaptiveTextSelectionToolbar>(),
      );
      await tester.enterText(input, 'Проверь, @Али');
      await tester.pumpAndSettle();
      final suggestions = find.byKey(const Key('discussion-mentions'));
      final person = find.descendant(
        of: suggestions,
        matching: find.text('Алина'),
      );
      await tester.ensureVisible(person);
      expect(
        tester.getBottomLeft(suggestions).dy,
        lessThan(tester.getTopLeft(input).dy),
      );
      await tester.tap(person);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(input).controller!.text,
        'Проверь, @Алина ',
      );
      expect(suggestions, findsNothing);
      await tester.ensureVisible(find.byKey(const Key('discussion_send')));
      await tester.tap(find.byKey(const Key('discussion_send')));
      await tester.pumpAndSettle();
      expect(cubit.state.detail.comments.last.text, 'Проверь, @[Алина]');
      final discussionScroll = tester.widget<ListView>(messages).controller!;
      expect(
        discussionScroll.position.pixels,
        closeTo(discussionScroll.position.minScrollExtent, 1),
      );

      await tester.scrollUntilVisible(
        messages,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      final messageScroll = tester.state<ScrollableState>(
        find.descendant(of: messages, matching: find.byType(Scrollable)),
      );
      expect(messageScroll.position.maxScrollExtent, greaterThan(0));
      messageScroll.position.jumpTo(messageScroll.position.minScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('Проверь, @Алина'), findsOneWidget);
      expect(find.byKey(const ValueKey('comment-reply-own')), findsNothing);
      messageScroll.position.jumpTo(messageScroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final reply = find.byKey(const ValueKey('comment-bubble-other'));
      await Scrollable.ensureVisible(tester.element(reply), alignment: .5);
      await tester.enterText(input, 'Есть уточнение');
      tester.widget<TextField>(input).focusNode!.unfocus();
      tester.view.resetViewInsets();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(tester.element(reply), alignment: .5);
      await tester.pumpAndSettle();
      await tester.longPress(reply);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ответить'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(input).controller!.text,
        'Есть уточнение @Алина ',
      );
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);

      tester.widget<TextField>(input).focusNode!.unfocus();
      tester.view.resetViewInsets();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pumpAndSettle();
      final ownActions = find.byKey(const ValueKey('comment-bubble-own'));
      final otherActions = find.byKey(const ValueKey('comment-bubble-other'));
      expect(
        find.byKey(const ValueKey('comment-actions-unknown')),
        findsNothing,
      );
      messageScroll.position.jumpTo(messageScroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(tester.element(ownActions), alignment: .5);
      await tester.pumpAndSettle();
      await tester.longPress(ownActions);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Редактировать'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('comment-edit-input')),
        'Исправленный комментарий',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(
        cubit.state.detail.comments.first.text,
        'Исправленный комментарий',
      );
      expect(cubit.state.detail.comments.first.isEdited, isTrue);
      expect(await cubit.editComment('own', 'Вторая правка'), isFalse);
      expect(await cubit.editComment('other', 'Чужая правка'), isFalse);
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();

      await Scrollable.ensureVisible(
        tester.element(otherActions),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.longPress(otherActions);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('discussion_composer')),
          matching: find.byType(LiquidGlassContainer),
        ),
        findsNWidgets(2),
      );
      final reactionButton = find.byTooltip('👍').hitTestable().last;
      final previewFinder = find.byKey(const ValueKey('comment-preview-other'));
      final preview = tester.getRect(previewFinder);
      final previewBody = tester.widget<RichText>(
        find.descendant(
          of: previewFinder,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is RichText &&
                widget.text.toPlainText().startsWith('Ответ другого участника'),
          ),
        ),
      );
      expect(
        previewBody.text.style?.decoration,
        isNot(TextDecoration.underline),
      );
      expect(
        tester.getRect(find.byKey(const Key('comment-reaction-tray'))).bottom,
        lessThan(preview.top),
      );
      expect(
        tester.getRect(find.byKey(const Key('comment-context-actions'))).top,
        greaterThan(preview.bottom),
      );
      await tester.tap(reactionButton);
      await tester.pumpAndSettle();
      final reacted = cubit.state.detail.comments.firstWhere(
        (comment) => comment.id == 'other',
      );
      expect(reacted.reactions.single['emoji'], '👍');
      expect(reacted.reactions.single['authors'], ['Данияр Исаев']);
      final savedReaction = find.byKey(const ValueKey('comment-reaction-👍'));
      expect(
        find.descendant(of: savedReaction, matching: find.text('1')),
        findsNothing,
      );
      final bubbleBounds = tester.getRect(otherActions);
      final reactionBounds = tester.getRect(savedReaction);
      expect(reactionBounds.top, lessThan(bubbleBounds.bottom));
      expect(reactionBounds.bottom, greaterThan(bubbleBounds.bottom));
      expect(await cubit.toggleCommentReaction('other', '👏'), isTrue);
      await tester.pumpAndSettle();
      final secondReaction = find.byKey(const ValueKey('comment-reaction-👏'));
      expect(savedReaction, findsNothing);
      expect(secondReaction, findsOneWidget);
      await tester.tap(secondReaction);
      await tester.pumpAndSettle();
      expect(
        cubit.state.detail.comments
            .firstWhere((comment) => comment.id == 'other')
            .reactions,
        isEmpty,
      );
      await Scrollable.ensureVisible(
        tester.element(otherActions),
        alignment: .5,
      );
      await tester.longPress(otherActions);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Ещё'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Животные и природа'));
      await tester.pumpAndSettle();
      expect(find.text('Животные и природа'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('task-reaction-search')),
        'ракета',
      );
      await tester.pumpAndSettle();
      final extraReaction = find.byTooltip('🚀');
      await tester.ensureVisible(extraReaction);
      await tester.tap(extraReaction);
      await tester.pumpAndSettle();
      expect(
        cubit.state.detail.comments
            .firstWhere((comment) => comment.id == 'other')
            .reactions
            .single['emoji'],
        '🚀',
      );
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );

  testWidgets(
    'checklist item actions assign, set deadline, schedule and delete',
    (tester) async {
      final planner = _ChecklistPlanner();
      sl.registerSingleton<PlannerRepository>(planner);
      addTearDown(() => sl.unregister<PlannerRepository>());
      final cubit = TaskDetailsCubit(
        _DetailsRepository(),
        _ProfileRepository(),
      );
      addTearDown(cubit.close);
      await cubit.load('task-1');
      await tester.pumpWidget(
        TaskTestApp(
          home: Scaffold(
            body: BlocProvider.value(
              value: cubit,
              child: BlocBuilder<TaskDetailsCubit, TaskDetailsState>(
                builder: (_, state) => SingleChildScrollView(
                  child: TaskChecklistsEditor(
                    checklists: state.detail.checklists,
                    enabled: !state.isSaving,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> selectAction(String label) async {
        await tester.tap(find.byTooltip('Действия пункта'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      await selectAction('Участники');
      expect(find.byKey(const Key('checklist-item-text')), findsNothing);
      expect(find.text('Срок'), findsNothing);
      await tester.ensureVisible(find.text('Алина'));
      await tester.tap(find.text('Алина'));
      await tester.ensureVisible(find.byKey(const Key('checklist-item-save')));
      await tester.tap(find.byKey(const Key('checklist-item-save')));
      await tester.pumpAndSettle();
      expect(cubit.state.detail.checklists.single.items.single.assigneeIds, [
        'user-2',
      ]);

      await selectAction('Срок');
      expect(find.byKey(const Key('checklist-item-text')), findsNothing);
      expect(find.text('Алина'), findsNothing);
      await tester.tap(find.text('Не задан'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('checklist-item-save')));
      await tester.tap(find.byKey(const Key('checklist-item-save')));
      await tester.pumpAndSettle();
      expect(
        cubit.state.detail.checklists.single.items.single.dueDate,
        isNotNull,
      );

      await selectAction('Добавить в ежедневник');
      expect(find.text('Дата'), findsOneWidget);
      expect(find.text('Время'), findsOneWidget);
      await tester.tap(find.text('Добавить'));
      await tester.pumpAndSettle();
      expect(planner.source?.checklistId, 'checklist-1');
      expect(planner.source?.itemId, 'item-1');
      expect(planner.text, 'Первый пункт');

      await tester.tap(find.byTooltip('Действия пункта'));
      await tester.pumpAndSettle();
      expect(find.text('В ежедневнике'), findsOneWidget);
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(cubit.state.detail.checklists.single.items, hasLength(1));
      await selectAction('Удалить');
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();
      expect(cubit.state.detail.checklists.single.items, isEmpty);

      await tester.tap(find.text('Добавить элемент'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Новый элемент проверки');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        cubit.state.detail.checklists.single.items.single.text,
        'Новый элемент проверки',
      );
      // The input stays open and focused for the next element.
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('elements nest one level and a parent takes its children', (
    tester,
  ) async {
    final cubit = TaskDetailsCubit(_DetailsRepository(), _ProfileRepository());
    addTearDown(cubit.close);
    await cubit.load('task-1');
    await tester.pumpWidget(
      TaskTestApp(
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: BlocBuilder<TaskDetailsCubit, TaskDetailsState>(
              builder: (_, state) => SingleChildScrollView(
                child: TaskChecklistsEditor(
                  checklists: state.detail.checklists,
                  enabled: !state.isSaving,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Добавить вложенный элемент'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Дочерний');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final child = cubit.state.detail.checklists.single.items.last;
    expect(child.text, 'Дочерний');
    expect(child.parentId, 'item-1');
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    // Only the parent offers nesting.
    expect(find.byTooltip('Добавить вложенный элемент'), findsOneWidget);

    await tester.tap(find.byTooltip('Свернуть вложенные'));
    await tester.pumpAndSettle();
    expect(find.text('Дочерний'), findsNothing);
    await tester.tap(find.byTooltip('Развернуть вложенные'));
    await tester.pumpAndSettle();
    expect(find.text('Дочерний'), findsOneWidget);

    await tester.tap(find.byTooltip('Действия пункта').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Вложенные элементы тоже будут удалены.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(cubit.state.detail.checklists.single.items, isEmpty);
    expect(tester.takeException(), isNull);
  });

  test(
    'the first element creates a checklist and failures roll back',
    () async {
      final repository = _ChecklistRepository();
      final cubit = TaskDetailsCubit(repository, _ProfileRepository());
      addTearDown(cubit.close);
      await cubit.load('task-1');
      await cubit.deleteChecklist('checklist-1');

      expect(await cubit.addChecklistItem('Первый'), isTrue);
      final list = cubit.state.detail.checklists.single;
      expect(list.name, 'Чек-лист');
      expect(list.items.single.text, 'Первый');

      expect(
        await cubit.addChecklistItem(
          'Без родителя',
          listId: list.id,
          parentId: 'gone',
        ),
        isFalse,
      );

      final before = cubit.state.detail;
      repository.fail = true;
      expect(await cubit.addChecklistItem('Второй'), isFalse);
      expect(cubit.state.detail, before);
    },
  );

  test(
    'checklist changes preserve other detail and roll back failed saves',
    () async {
      final repository = _ChecklistRepository();
      final cubit = TaskDetailsCubit(repository, _ProfileRepository());
      addTearDown(cubit.close);
      await cubit.load('task-1');
      final original = cubit.state.detail;
      await cubit.addChecklist(name: 'Второй');
      final id = cubit.state.detail.checklists.last.id;
      await cubit.modifyChecklist(
        id,
        (list) => list.copyWith(
          sections: const [
            TaskChecklistSectionModel(
              id: 'section',
              name: 'Раздел',
              items: [TaskChecklistItemModel(id: 'nested', text: 'Пункт')],
            ),
          ],
        ),
      );
      await cubit.toggleChecklistItem(id, 'nested');
      expect(cubit.state.detail.checklists.last.completed, 1);
      await cubit.moveChecklist(id, -1);
      expect(cubit.state.detail.checklists.first.id, id);
      await cubit.modifyChecklist(
        id,
        (list) => list.copyWith(name: 'Изменён', sections: []),
      );
      expect(cubit.state.detail.checklists.first.toJson()['sections'], isEmpty);
      expect(cubit.state.detail.comments, original.comments);
      expect(cubit.state.detail.description, original.description);
      final beforeFailure = cubit.state.detail;
      repository.fail = true;
      await cubit.deleteChecklist(id);
      expect(cubit.state.detail, beforeFailure);
      expect(cubit.state.isSaving, isFalse);
      expect(cubit.state.actionErrorMessage, isNotNull);
      repository.fail = false;
      await cubit.deleteChecklist(id);
      expect(cubit.state.detail.checklists.length, original.checklists.length);
    },
  );

  testWidgets('shows exact estimate and red overtime for a paused timer', (
    tester,
  ) async {
    final cubit = TaskDetailsCubit(_OvertimeRepository(), _ProfileRepository());
    addTearDown(cubit.close);
    await cubit.load('task-1');
    await tester.pumpWidget(
      TaskTestApp(
        home: BlocProvider.value(
          value: cubit,
          child: const TaskDetailsScreen(taskId: 'task-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _expandSection(tester, 'Тайминг задачи');
    await tester.ensureVisible(find.text('ТАЙМИНГ'));
    expect(find.text('0 ч 1 м'), findsOneWidget);
    expect(find.text('00 ч : 01 м : 13 с'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('+13 с')).style!.color,
      AppColors.error,
    );
    expect(find.text('0.0 ч'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('edits timing and clears it', (tester) async {
    final repository = _DetailsRepository();
    final cubit = TaskDetailsCubit(repository, _ProfileRepository());
    addTearDown(cubit.close);
    await cubit.load('task-1');
    await tester.pumpWidget(
      TaskTestApp(
        theme: AppTheme.dark,
        home: BlocProvider.value(
          value: cubit,
          child: const TaskDetailsScreen(taskId: 'task-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _expandSection(tester, 'Тайминг задачи');
    await tester.ensureVisible(find.text('ТАЙМИНГ'));
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('task-timing-minutes')), '-1');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Введите целое число от 0'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('task-timing-minutes')), '30');
    await tester.enterText(find.byKey(const Key('task-timing-hours')), '1');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('1 ч 30 м'), findsOneWidget);
    expect(cubit.state.task!.estimate, 2);
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    final hours = find.byKey(const Key('task-timing-hours'));
    final minutes = find.byKey(const Key('task-timing-minutes'));
    TextField timingField(Finder field) => tester.widget<TextField>(
      find.descendant(of: field, matching: find.byType(TextField)),
    );

    expect(timingField(hours).controller!.text, '1');
    expect(timingField(minutes).controller!.text, '30');
    await tester.enterText(hours, '1');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    final hoursField = find.descendant(
      of: hours,
      matching: find.byType(TextField),
    );
    final field = tester.widget<TextField>(hoursField);
    expect(field.controller!.text, isEmpty);
    final fieldContext = tester.element(hoursField);
    expect(
      field.decoration!
          .applyDefaults(Theme.of(fieldContext).inputDecorationTheme)
          .fillColor,
      AppColors.of(fieldContext).subtleSurface,
    );
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('0 ч 30 м'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    expect(timingField(hours).controller!.text, isEmpty);
    expect(timingField(hours).decoration!.hintText, '0');
    expect(timingField(minutes).controller!.text, '30');
    await tester.tap(find.text('Убрать тайминг'));
    await tester.pumpAndSettle();
    expect(find.text('0 ч'), findsNWidgets(2));
    expect(cubit.state.task!.estimate, 0);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    for (final field in [hours, minutes]) {
      expect(timingField(field).controller!.text, isEmpty);
      expect(timingField(field).decoration!.hintText, '0');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('timer starts, ticks, pauses and resets', (tester) async {
    final repository = _DetailsRepository();
    final cubit = TaskDetailsCubit(repository, _ProfileRepository());
    addTearDown(cubit.close);
    await cubit.load('task-1');
    await tester.pumpWidget(
      TaskTestApp(
        home: BlocProvider.value(
          value: cubit,
          child: const TaskDetailsScreen(taskId: 'task-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _expandSection(tester, 'Тайминг задачи');
    await tester.ensureVisible(find.byKey(const Key('task-timer-toggle')));
    await tester.tap(find.byKey(const Key('task-timer-toggle')));
    await tester.pumpAndSettle();
    expect(repository.lastTimerAction, 'start');
    expect(find.byTooltip('Приостановить таймер'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.byKey(const Key('task-timer-toggle')));
    await tester.pumpAndSettle();
    expect(repository.lastTimerAction, 'pause');
    expect(find.text('00 ч : 00 м : 03 с'), findsOneWidget);
    await tester.tap(find.byKey(const Key('task-timer-reset')));
    await tester.pumpAndSettle();
    expect(repository.lastTimerAction, 'reset');
    expect(find.text('00 ч : 00 м : 00 с'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('edits multiple assignees and removes all assignments', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final repository = _DetailsRepository();
    final cubit = TaskDetailsCubit(repository, _ProfileRepository());
    addTearDown(cubit.close);
    await cubit.load('task-1');
    await tester.pumpWidget(
      TaskTestApp(
        home: BlocProvider.value(
          value: cubit,
          child: const TaskDetailsScreen(taskId: 'task-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Исполнители'));
    await tester.tap(find.text('Исполнители'));
    await tester.pumpAndSettle();
    expect(find.text('Выбрано: 1'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const Key('save-assignees')).hitTestable(),
      findsOneWidget,
    );
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ListTile>(find.byKey(const ValueKey('assignee-user-1')))
          .selected,
      isTrue,
    );
    await tester.tap(find.text('Алина'));
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(repository.savedIds, ['user-1', 'user-2']);
    await tester.tap(find.text('Исполнители'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Снять всех'));
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(repository.savedIds, isEmpty);
    expect(find.text('Не назначены'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dependencies use one heading and open the editor on tap', (
    tester,
  ) async {
    final cubit = TaskDetailsCubit(_DetailsRepository(), _ProfileRepository());
    addTearDown(cubit.close);
    await cubit.load('task-1');
    await tester.pumpWidget(
      TaskTestApp(
        home: BlocProvider.value(
          value: cubit,
          child: const TaskDetailsScreen(taskId: 'task-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _expandSection(tester, 'Зависимости');
    expect(find.text('Зависимости'), findsOneWidget);
    expect(find.text('Связи'), findsNothing);
    final emptyState = find.text('Нет зависимостей');
    await tester.ensureVisible(emptyState);
    await tester.tap(emptyState);
    await tester.pumpAndSettle();
    expect(find.text('Поиск задач'), findsOneWidget);
  });

  testWidgets('renders the task detail on a narrow mobile viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = _DetailsRepository();
    final cubit = TaskDetailsCubit(repository, _ProfileRepository());
    addTearDown(cubit.close);

    await tester.pumpWidget(
      TaskTestApp(
        theme: AppTheme.light,
        home: BlocProvider<TaskDetailsCubit>.value(
          value: cubit,
          child: const TaskDetailsScreen(taskId: 'task-1'),
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Загрузка задачи…'), findsOneWidget);

    await cubit.load('task-1');
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    final glass = find.byKey(const Key('task-app-bar-glass'));
    expect(glass, findsNothing);
    final outerScroll = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    outerScroll.position.jumpTo(32);
    await tester.pumpAndSettle();
    expect(glass, findsOneWidget);
    outerScroll.position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(glass, findsNothing);
    expect(find.text('OPB-42'), findsOneWidget);
    expect(find.text('Мобильная задача'), findsOneWidget);
    expect(find.text('Ресурс'), findsOneWidget);
    expect(find.byTooltip('История группы ресурсов'), findsNothing);
    await _expandSection(tester, 'Ресурс');
    expect(find.byTooltip('История группы ресурсов'), findsOneWidget);
    expect(find.byTooltip('Добавить ресурс'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('task-section-add-Ресурс')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.scrollUntilVisible(
      find.text('Чек-листы'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Чек-листы'), findsOneWidget);
    final budgetPosition = tester.getTopLeft(find.text('Бюджет'));
    final materialsPosition = tester.getTopLeft(find.text('Материалы'));
    expect(materialsPosition.dy, closeTo(budgetPosition.dy, 24));
    expect(materialsPosition.dx, greaterThan(budgetPosition.dx));
    await _expandSection(tester, 'Файлы');
    final gridToggle = find.byTooltip('Файлы сеткой');
    await tester.ensureVisible(gridToggle);
    await tester.pumpAndSettle();
    await tester.tap(gridToggle);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('task-files-grid')), findsOneWidget);
    await _expandSection(tester, 'История');
    expect(find.byKey(const Key('task-files-grid')), findsOneWidget);
    await _expandSection(tester, 'Файлы');
    expect(find.byKey(const Key('task-files-grid')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _DetailsRepository
    implements
        TaskDetailsRepository,
        TaskAssigneesRepository,
        TaskTimingRepository,
        TaskTimerRepository {
  @override
  Future<TaskDetailsPayload> updateEstimate(
    String taskId,
    int minutes, {
    TaskDetailModel? detail,
  }) async => payload.copyWith(
    task: payload.task.copyWith(estimate: (minutes / 60).ceilToDouble()),
    detail: (detail ?? payload.detail).copyWith(estimateMinutes: minutes),
  );
  String? lastTimerAction;
  @override
  Future<TaskDetailsPayload> timerAction(String taskId, String action) async {
    lastTimerAction = action;
    return payload.copyWith(
      task: payload.task.copyWith(
        timerStartedAt: action == 'start' ? DateTime.now() : null,
        timerElapsedMs: action == 'pause' ? 3000 : 0,
      ),
    );
  }

  List<String> savedIds = [];
  @override
  Future<List<TaskAssigneeModel>> getAssigneeCandidates(
    String projectId,
  ) async => const [
    TaskAssigneeModel(userId: 'user-1', name: 'Данияр Исаев'),
    TaskAssigneeModel(userId: 'user-2', name: 'Алина'),
  ];
  @override
  Future<TaskDetailsPayload> updateAssignees(
    String taskId,
    List<String> userIds,
  ) async {
    savedIds = userIds;
    return payload.copyWith(
      task: payload.task.copyWith(
        assignees: (await getAssigneeCandidates(
          'project-1',
        )).where((user) => userIds.contains(user.userId)).toList(),
      ),
    );
  }

  final TaskDetailsPayload payload = TaskDetailsPayload(
    task: const ProjectTaskModel(
      id: 'task-1',
      displayId: 'OPB-42',
      title: 'Мобильная задача',
      projectId: 'project-1',
      status: 'PROGRESS',
      progress: 35,
      assignees: <TaskAssigneeModel>[
        TaskAssigneeModel(userId: 'user-1', name: 'Данияр Исаев'),
      ],
      epics: <TaskEpicModel>[TaskEpicModel(id: 'epic-1', name: 'Архитектура')],
    ),
    detail: const TaskDetailModel(
      description: 'Описание задачи',
      checklists: <TaskChecklistModel>[
        TaskChecklistModel(
          id: 'checklist-1',
          name: 'Проверка',
          items: <TaskChecklistItemModel>[
            TaskChecklistItemModel(id: 'item-1', text: 'Первый пункт'),
          ],
        ),
      ],
      comments: <TaskCommentModel>[
        TaskCommentModel(
          id: 'comment-1',
          author: 'Данияр Исаев',
          text: 'Комментарий',
        ),
      ],
    ),
    resources: const <TaskResourceModel>[
      TaskResourceModel(
        id: 'resource-1',
        name: 'Бюджет',
        planValue: 1000,
        factValue: 500,
      ),
      TaskResourceModel(
        id: 'resource-2',
        order: 1,
        name: 'Материалы',
        planValue: 300,
        factValue: 120,
      ),
    ],
  );

  @override
  Future<TaskDetailsPayload> getTask(String taskId) async => payload;

  @override
  Future<List<TaskHistoryEntryModel>> getHistory(String taskId) async {
    return const <TaskHistoryEntryModel>[];
  }

  @override
  Future<List<KanbanColumnModel>> getColumns(String projectId) async {
    return const <KanbanColumnModel>[
      KanbanColumnModel(
        id: 'column-1',
        name: 'Разработка',
        statusMap: 'PROGRESS',
        projectId: 'project-1',
      ),
    ];
  }

  @override
  Future<TaskDetailsPayload> updateDetail(
    String taskId,
    TaskDetailModel detail,
  ) async => payload.copyWith(detail: detail);

  @override
  Future<TaskDetailsPayload> updateEnd(String taskId, DateTime? end) async {
    return payload.copyWith(task: payload.task.copyWith(end: end));
  }

  @override
  Future<TaskDetailsPayload> updateProgress(
    String taskId,
    int progress, {
    String? status,
  }) async {
    return payload.copyWith(
      task: payload.task.copyWith(
        progress: progress.toDouble(),
        status: status,
      ),
    );
  }
}

class _DiscussionRepository extends _DetailsRepository {
  _DiscussionRepository({this.commentCount = 3, this.incomingText});

  final int commentCount;
  final String? incomingText;

  @override
  Future<TaskDetailsPayload> getTask(String taskId) async => payload.copyWith(
    detail: payload.detail.copyWith(
      comments: <TaskCommentModel>[
        TaskCommentModel(
          id: 'own',
          time: DateTime.now().toIso8601String(),
          authorId: 'user-1',
          author: 'Данияр Исаев',
          text: 'Моё сообщение',
        ),
        TaskCommentModel(
          id: 'other',
          time: DateTime.now()
              .subtract(const Duration(hours: 2))
              .toIso8601String(),
          authorId: 'user-2',
          author: 'Алина',
          text:
              incomingText ??
              'Ответ другого участника, который может занимать несколько строк на узком экране',
        ),
        TaskCommentModel(
          id: 'unknown',
          time: DateTime.now()
              .subtract(const Duration(hours: 1))
              .toIso8601String(),
          author: 'Данияр Исаев',
          text: 'Имя совпадает, но ID неизвестен',
        ),
        for (var index = 3; index < commentCount; index++)
          TaskCommentModel(
            id: 'extra-$index',
            author: 'Алина',
            authorId: 'user-2',
            text: 'Сообщение $index',
          ),
      ].take(commentCount).toList(),
    ),
  );
}

class _ChecklistRepository extends _DetailsRepository {
  bool fail = false;
  @override
  Future<TaskDetailsPayload> updateDetail(
    String taskId,
    TaskDetailModel detail,
  ) async {
    if (fail) throw const TaskDetailsException('Нет подключения');
    return payload.copyWith(detail: detail);
  }
}

class _OvertimeRepository extends _DetailsRepository {
  @override
  Future<TaskDetailsPayload> getTask(String taskId) async => payload.copyWith(
    task: payload.task.copyWith(estimate: 1, timerElapsedMs: 73000),
    detail: payload.detail.copyWith(estimateMinutes: 1),
  );
}

class _ProfileRepository implements ProfileRepository {
  @override
  Future<UserProfile> updateAvatar(String avatarUrl) async =>
      (await getCurrentUser()).copyWith(avatarUrl: avatarUrl);

  @override
  Future<UserProfile> getCurrentUser() async {
    return const UserProfile(
      id: 'user-1',
      name: 'Данияр Исаев',
      email: 'user@example.test',
    );
  }
}

class _HtmlDetailsRepository extends _DetailsRepository {
  static const html = '<p>Школа &amp; <strong>библиотека</strong></p>';
  TaskDetailModel? saved;
  @override
  Future<TaskDetailsPayload> getTask(String taskId) async =>
      payload.copyWith(detail: payload.detail.copyWith(description: html));
  @override
  Future<TaskDetailsPayload> updateDetail(
    String taskId,
    TaskDetailModel detail,
  ) async {
    saved = detail;
    return payload.copyWith(detail: detail);
  }
}

class _TitleRepository extends _DetailsRepository
    implements TaskTitleRepository {
  int calls = 0;
  bool fail = false;
  @override
  Future<TaskDetailsPayload> updateTitle(String taskId, String title) async {
    calls++;
    if (fail) throw const TaskDetailsException('Ошибка сервера');
    return payload.copyWith(task: payload.task.copyWith(title: title));
  }
}

class _ChecklistPlanner extends Fake
    implements PlannerRepository, PlannerChecklistRepository {
  PlannerChecklistSource? source;
  String? text;

  @override
  Future<void> addChecklistItem({
    required PlannerChecklistSource source,
    required String text,
    required DateTime scheduledAt,
  }) async {
    this.source = source;
    this.text = text;
  }
}
