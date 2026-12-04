import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/core/widgets/app_keyboard_dismiss.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'blank taps dismiss keyboard and field switching and buttons work on $platform',
      (tester) async {
        final first = FocusNode(), second = FocusNode();
        addTearDown(first.dispose);
        addTearDown(second.dispose);
        var pressed = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: platform),
            builder: (_, child) => AppKeyboardDismiss(child: child!),
            home: Scaffold(
              body: Column(
                children: [
                  TextField(key: const Key('first'), focusNode: first),
                  TextField(key: const Key('second'), focusNode: second),
                  TextButton(
                    onPressed: () => pressed++,
                    child: const Text('Кнопка'),
                  ),
                  const Expanded(child: SizedBox.expand(key: Key('blank'))),
                ],
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('first')));
        await tester.pump();
        expect(first.hasFocus, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        await tester.tap(find.byKey(const Key('second')));
        await tester.pump();
        expect(second.hasFocus, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        await tester.tapAt(tester.getCenter(find.byKey(const Key('blank'))));
        await tester.pump();
        expect(second.hasFocus, isFalse);
        expect(tester.testTextInput.isVisible, isFalse);
        await tester.tap(find.byKey(const Key('first')));
        await tester.pump();
        await tester.tap(find.text('Кнопка'));
        await tester.pump();
        expect(pressed, 1);
        expect(first.hasFocus, isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets('dismissal also applies to fields inside modal sheets', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => AppKeyboardDismiss(child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              child: const Text('Открыть'),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => Column(
                  children: [
                    TextField(focusNode: focus),
                    const Expanded(
                      child: SizedBox.expand(key: Key('sheet-blank')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
    await tester.tapAt(tester.getCenter(find.byKey(const Key('sheet-blank'))));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
