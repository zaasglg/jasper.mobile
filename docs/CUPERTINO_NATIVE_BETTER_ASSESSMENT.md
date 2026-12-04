# Оценка `cupertino_native_better`

Дата проверки: 3 декабря 2026 года. Источники — только pub.dev, исходный
репозиторий пакета и официальная документация Flutter. Код приложения и
зависимости не изменялись.

## Вывод

`cupertino_native_better` подходит Jospar только как ограниченный,
экспериментальный слой для отдельных нативных элементов на iOS 26+. Он не
выглядит достаточно низкорисковой заменой существующих `forui`,
`liquid_glass_fx`, `liquid_glass_ios_widgets` или нижней навигации целиком.

Перед внедрением нужен небольшой прототип на зафиксированной версии пакета и
матрица сборок/устройств. Первый критерий допуска — наличие Xcode 26 в локальной
среде и CI. Затем нужно проверить iOS 15/18 (fallback), iOS 26 (native), Android,
модальные окна, поля ввода, жест «назад» и пять веток `StatefulShellRoute`.

## Подтверждённые факты

### Версия, ограничения и pub.dev

- Актуальная версия — `2.16.2`, опубликована 2 декабря 2026 года. В manifest
  указаны Dart `^3.9.0`, Flutter `>=3.3.0`, `cupertino_ui >=0.0.1 <2.0.0` и
  `plugin_platform_interface ^2.0.2`. Flutter 3.47 и Dart 3.10.4 Jospar входят в
  эти объявленные диапазоны. ([pub.dev API](https://pub.dev/api/packages/cupertino_native_better),
  [pubspec upstream](https://github.com/gunumdogdu/cupertino_native_better/blob/main/pubspec.yaml))
- На момент проверки pub.dev показывает 160/160 баллов, 101 like и 22 744
  загрузки за 30 дней; publisher подтверждён, лицензия распознана как MIT,
  пакет отмечен как Dart 3/null-safe и SwiftPM plugin.
  ([score API](https://pub.dev/api/packages/cupertino_native_better/score))
- Лицензия MIT разрешает коммерческое использование, изменение и
  распространение при сохранении copyright/license notice; гарантий авторы не
  дают. ([LICENSE](https://github.com/gunumdogdu/cupertino_native_better/blob/main/LICENSE))

### Платформы и native-реализация

- Нативный Flutter plugin зарегистрирован только для iOS и macOS. Android
  plugin в manifest отсутствует; на Android и web пакет заявляет Flutter
  Cupertino fallback. Поэтому Android получает не нативный Liquid Glass, а
  запасное Flutter-представление.
  ([pubspec](https://github.com/gunumdogdu/cupertino_native_better/blob/main/pubspec.yaml),
  [README: platform fallbacks](https://github.com/gunumdogdu/cupertino_native_better#platform-fallbacks))
- Минимальная версия iOS пакета — 15.0, что совпадает с текущим target Jospar.
  Liquid Glass включается на iOS 26+, а новые Swift API защищены проверками
  доступности. Документация требует Xcode 26 / iOS 26 SDK для нативного набора
  возможностей. ([requirements](https://github.com/gunumdogdu/cupertino_native_better#requirements),
  [Swift Package](https://github.com/gunumdogdu/cupertino_native_better/blob/main/ios/cupertino_native_better/Package.swift))
- Пакет поставляет CocoaPods и Swift Package Manager конфигурации. Обе добавляют
  SVGKit; SwiftPM также ограничивает CocoaLumberjack диапазоном `>=3.7,<3.10`
  из-за ранее обнаруженного конфликта deployment target. Это дополнительный
  нативный dependency graph, который должен разрешиться вместе с уже
  чувствительными iOS-зависимостями Jospar.
  ([Package.swift](https://github.com/gunumdogdu/cupertino_native_better/blob/main/ios/cupertino_native_better/Package.swift),
  [podspec](https://github.com/gunumdogdu/cupertino_native_better/blob/main/ios/cupertino_native_better.podspec))
- Виджеты используют iOS platform views/hybrid composition. Официальная
  документация Flutter отмечает, что `UiKitView` встраивает UIKit view в
  иерархию Flutter, а её создание асинхронно.
  ([Flutter `UiKitView`](https://api.flutter.dev/flutter/widgets/UiKitView-class.html),
  [README: modal coordination](https://github.com/gunumdogdu/cupertino_native_better#required-setup-register-cntabbarrouteobserver))

### Поддержка и зрелость API

- Репозиторий не архивирован и обновлялся непосредственно перед проверкой.
  GitHub показывает 57 stars, 53 forks и небольшое число открытых issues; при
  этом GitHub Releases не используются — версии публикуются через pub.dev и
  changelog. ([repository](https://github.com/gunumdogdu/cupertino_native_better),
  [releases](https://github.com/gunumdogdu/cupertino_native_better/releases))
- Темп выпусков высокий: версии `2.11.0`–`2.16.2` вышли между 20 ноября и
  2 декабря 2026 года. Changelog содержит последовательные исправления
  clipping, modal touch/z-order, route transitions, зависших Flutter surfaces и
  совместимости тем. ([pub.dev changelog](https://pub.dev/packages/cupertino_native_better/changelog))
- API уже переживал несовместимые изменения: версия 2.0 удалила deprecated API
  и добавила enum values, влияющие на exhaustive switch; в 2.14 тип одного поля
  изменился с `double` на `double?`.
  ([upstream changelog](https://github.com/gunumdogdu/cupertino_native_better/blob/main/CHANGELOG.md))
- Для приложений с навигацией документация требует один
  `CNTabBarRouteObserver`; его можно добавить в `GoRouter`. Для overlay, не
  являющихся route, например `Scaffold.showBottomSheet`, нужны probe и ручные
  `markAnyModalActive/Inactive`. Причина — возможное перекрытие modal content
  halo/z-order нативных views.
  ([required setup](https://github.com/gunumdogdu/cupertino_native_better#required-setup-register-cntabbarrouteobserver))
- Upstream сообщает о CI с анализом, форматированием и тестами и проверяет
  библиотеку на нескольких версиях Flutter. Это заявление сопровождается
  workflow/source tests, но в рамках этой оценки upstream test suite и нативная
  сборка независимо не запускались.
  ([contributing/CI](https://github.com/gunumdogdu/cupertino_native_better#contributing),
  [test directory](https://github.com/gunumdogdu/cupertino_native_better/tree/main/test))

## Оценочные суждения для Jospar

- **Совместимость зависимостей: хорошая.** Объявленные Dart/Flutter/iOS
  ограничения подходят проекту. Это не подтверждает сборку: Xcode 26 и
  разрешение SVGKit/CocoaLumberjack остаются отдельными условиями.
- **Поддержка: активная; зрелость: средняя.** Частые исправления показывают
  отзывчивость maintainer, но недавние изменения базовой compositing/lifecycle
  логики и breaking changes делают широкий caret-upgrade рискованным. Для
  production-прототипа разумно зафиксировать точную проверенную версию.
- **Риск iOS: существенный.** Пакет добавляет Swift/UIKit/SwiftUI, platform
  views, route observer и особую обработку overlay. Это пересекается с
  существующими в Jospar glass-навигацией, sheets/dialogs и полями ввода.
- **Риск Android build: низкий; риск UX-паритета: средний.** Нативного Android
  plugin нет, но fallback может отличаться по геометрии, жестам и визуальному
  языку от iOS и от текущего `forui`-интерфейса.
- **Дублирование дизайн-систем: высокое.** Добавление четвёртого набора
  glass/native controls без заранее ограниченной области увеличит расхождения
  тем, локализации, accessibility и поведения компонентов.

## Рекомендуемый эксперимент

1. Проверить Xcode 26 в developer/CI окружениях и собрать неизменённый Jospar.
2. Добавить пакет на отдельной ветке с точной версией, не заменяя shell/navigation.
3. Прототипировать один изолированный control, где iOS 26 даёт измеримую пользу;
   сохранить текущий виджет как Android и старый-iOS fallback.
4. Выполнить full-stop clean builds и smoke tests на реальных iOS-устройствах,
   особенно из-за уже зафиксированных в проекте проблем нативных foundation
   plugins. Проверить iOS 15/18/26 и Android, светлую/тёмную темы, accessibility,
   sheets/dialogs и keyboard/input.
5. Принимать решение о расширении только после сравнения с текущими
   `liquid_glass_fx`/`liquid_glass_ios_widgets` по размеру сборки, стабильности,
   сложности поддержки и визуальному результату.
