import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:jospar/features/planner/data/models/planner_item_model.dart';
import 'package:jospar/features/planner/presentation/widgets/planner_task_symbol.dart';

void main() {
  test('explicit API icon survives parsing, copying and JSON round trip', () {
    final item = PlannerItemModel.fromJson(const {
      'id': 'one',
      'title': 'Код',
      'icon': ' document ',
      'iconColor': '#123456',
    });
    expect(item.icon, 'document');
    expect(PlannerItemModel.fromJson(item.toJson()).icon, 'document');
    expect(item.copyWith(title: 'Новое').icon, 'document');
    expect(item.copyWith(icon: null).icon, isNull);
    expect(PlannerItemModel.fromJson(item.toJson()).iconColor, '#123456');
    expect(item.copyWith(title: 'Новое').iconColor, '#123456');
    expect(item.copyWith(icon: 'coffee').iconColor, isNull);
    expect(item.copyWith(icon: null).iconColor, isNull);
  });

  testWidgets('server icons and default symbols render correctly', (
    tester,
  ) async {
    Future<void> show(PlannerItemModel item) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlannerTaskSymbol(item: item, busy: false)),
      ),
    );
    await show(const PlannerItemModel(id: 'one', title: 'Код'));
    expect(find.byIcon(LucideIcons.circleDot), findsOneWidget);
    await show(const PlannerItemModel(id: 'one', title: 'Код', icon: 'home'));
    expect(
      tester.widget<Icon>(find.byIcon(LucideIcons.house)).color,
      const Color(0xFF8E9B72),
    );
    await show(
      const PlannerItemModel(
        id: 'one',
        title: 'Код',
        icon: 'home',
        iconColor: '#123456',
      ),
    );
    expect(
      tester.widget<Icon>(find.byIcon(LucideIcons.house)).color,
      const Color(0xFF123456),
    );
    await show(
      const PlannerItemModel(
        id: 'one',
        title: 'Код',
        icon: 'home',
        iconColor: 'invalid',
      ),
    );
    expect(
      tester.widget<Icon>(find.byIcon(LucideIcons.house)).color,
      const Color(0xFF8E9B72),
    );
    await show(
      const PlannerItemModel(id: 'one', title: 'Код', icon: 'unknown'),
    );
    expect(find.byType(Icon), findsNothing);
    for (final (key, icon) in [
      ('board-task', LucideIcons.listChecks),
      ('inbox', LucideIcons.inbox),
      ('checklist', LucideIcons.squareCheckBig),
    ]) {
      await show(PlannerItemModel(id: 'one', title: 'Код', icon: key));
      expect(find.byIcon(icon), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
