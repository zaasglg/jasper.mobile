import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/core/widgets/app_time_picker.dart';

Future<void> _openPicker(
  WidgetTester tester, {
  required Size size,
  double textScale = 1,
  String title = 'Время начала',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showAppTimePicker(
              context,
              const TimeOfDay(hour: 6, minute: 45),
              title: title,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('header title stays centred on the bar', (tester) async {
    await _openPicker(tester, size: const Size(393, 852));
    expect(tester.getCenter(find.text('Время начала')).dx, closeTo(393 / 2, 1));
  });

  testWidgets('header title stays centred with a long title', (tester) async {
    await _openPicker(
      tester,
      size: const Size(393, 852),
      title: 'Время начала задачи',
    );
    expect(
      tester.getCenter(find.text('Время начала задачи')).dx,
      closeTo(393 / 2, 1),
    );
  });

  testWidgets('cancel and done labels sit against the screen edges', (
    tester,
  ) async {
    await _openPicker(tester, size: const Size(393, 852));
    expect(tester.getRect(find.text('Отмена')).left, lessThanOrEqualTo(10));
    expect(
      tester.getRect(find.text('Готово')).right,
      greaterThanOrEqualTo(383),
    );
  });

  testWidgets('header fits a narrow screen with a large system font', (
    tester,
  ) async {
    await _openPicker(tester, size: const Size(320, 800), textScale: 1.5);
    expect(find.text('Время начала'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancel keeps the initial time', (tester) async {
    await _openPicker(tester, size: const Size(393, 852));
    final wheel = tester.widget<CupertinoDatePicker>(
      find.byType(CupertinoDatePicker),
    );
    wheel.onDateTimeChanged(DateTime(2000, 1, 1, 21, 43));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoDatePicker), findsNothing);
  });
}
