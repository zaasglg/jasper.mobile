# AGENTS.md — Jospar Me (Flutter Project)

This document provides instructions and guidelines for AI Agents (and developers) working on the **Jospar Me** Flutter project.

---

## 🎯 Project Overview & Tech Stack

**Jospar Me** (`josparbee`, package `jospar`) is the iOS/Android Flutter client of the Jospar work platform. It talks to one REST API at `https://josparbee.kz/api/` (`lib/core/network/api_constants.dart`) and deliberately mirrors the public web client's contracts: endpoint shapes, payload fields and feature behaviour are verified against the web implementation and recorded in `.agents/knowledge/lessons.md` and `docs/`.

- Flutter 3.47 / Dart SDK `^3.10.4`, platforms: **android**, **ios** only.
- UI languages: **ru**, **kk** (custom localization, see below).

### Core Stack & Packages (actual `pubspec.yaml`)

- **Architecture & State:** `flutter_bloc ^9.1.1`, `equatable ^2.0.7`
- **Dependency Injection:** `get_it ^9.2.1`
- **Networking:** `dio ^5.11.0`
- **Navigation:** `go_router ^17.5.0`
- **Local storage:** `shared_preferences ^2.2.3`, `flutter_secure_storage ^11.0.0`
- **Design system & UI:** `forui ^0.27.7`, `google_fonts ^8.2.1`, `lucide_icons_flutter ^3.1.15`, `flutter_svg ^2.3.0`, `cached_network_image ^3.4.1`, local patched package `liquid_glass_fx` (`third_party/liquid_glass_fx` + `shaders/`)
- **Calls & media:** `livekit_client 2.13.2`, `flutter_webrtc ^1.6.3`, `record ^6.2.1`, `just_audio ^0.10.6`, `camera ^0.12.0+2`, `video_player ^2.11.1`, `video_player_media_kit ^2.0.0`, `media_kit_libs_ios_video ^1.1.4`, `pdfx ^2.9.2`, `webview_flutter ^4.14.1`, `flutter_markdown ^0.7.7+1`
- **Platform features:** `home_widget ^0.9.4` (iOS/Android home-screen widgets, `inboxWidgetMain` entrypoint), `sign_in_with_apple ^8.2.0`, `flutter_web_auth_2 ^5.1.0` (Google), `mobile_scanner ^7.5.0` (QR login), `speech_to_text ^7.4.0` + `flutter_tts ^4.2.5` (voice assistant), `share_plus ^13.3.1`, `file_picker ^13.1.0`, `image_picker 1.2.4`, `open_filex ^4.7.0`, `url_launcher ^6.3.2`
- **Tooling:** `intl ^0.20.3`, `crypto ^3.0.6`, `html ^0.15.7`, `mime ^2.1.0`, `path_provider ^2.1.6`, `flutter_cache_manager ^3.4.2`

`dev_dependencies`: `flutter_test`, `integration_test`, `flutter_lints ^6.0.0`, `image_picker_platform_interface 2.11.2`.

`dependency_overrides` pin `path_provider_foundation 2.5.1` and `shared_preferences_foundation 2.5.6` on purpose: the newer FFI-based releases crash on the iOS Simulator / lose `LegacyUserDefaultsApi` registration. Do not bump them without a full rebuild on a real device and a preferences smoke test.

> ⚠️ **CRITICAL REQUIREMENT:** **NO `build_runner` or code generators allowed.**
> All models, serialization/deserialization, BLoC states, and dependency registrations must be written explicitly in pure Dart using `Equatable`. There are no `.g.dart` or `.freezed.dart` files, and none may be added.

---

## 🏗 Architecture & Code Patterns

### 1. Folder Structure (`lib/`)

```
lib/
├── core/
│   ├── auth/             # AuthSession (401 → router redirect)
│   ├── constants/        # Shared demo/placeholder values
│   ├── di/               # GetIt setup (`service_locator.dart`)
│   ├── localization/     # AppTranslations, LocaleCubit, tr(), LocaleSync
│   ├── network/          # Dio factory, AuthInterceptor, ApiConstants, avatar repo
│   ├── router/           # GoRouter configuration (`app_router.dart`)
│   ├── storage/          # SharedPreferences & secure-storage wrappers
│   ├── theme/            # AppTheme, AppColors, AppUiTokens, ThemeCubit
│   ├── utils/            # Small pure helpers (HTML text, etc.)
│   ├── voice/            # Assistant launch service (Siri/Widget entry)
│   └── widgets/          # Shared UI: dialogs, sheets, buttons, avatars, snack bars
├── features/             # Feature packages, each with data/domain/presentation
│   └── <feature_name>/
│       ├── data/         # DTOs (`*_dto.dart`), repository implementations, services
│       ├── domain/       # Entities, repository interfaces, pure utils, exceptions
│       └── presentation/ # Cubits/states, screens, widgets, feature strings
└── main.dart
```

Existing features: `activity, assistant, auth, calls, chat, collaboration, dashboard, inbox, kanban, notifications, planner, profile, projects, qr_login, search, shell, splash, storage, tasks, workspaces`.

`docs/architecture-debt.md` lists every remaining `presentation → data` dependency, dynamic-map exception and known test failure. Do not fix that debt opportunistically inside an unrelated task: each item has its own planned task.

### 2. Data Models (No CodeGen)

Keep transport and domain apart: DTOs live in `data/models`, domain entities in `domain/entities`, and the DTO performs the explicit mapping. Both extend `Equatable`.

```dart
// domain/entities/task_model.dart
class TaskModel extends Equatable {
  final String id;
  final String title;
  final bool isCompleted;

  const TaskModel({
    required this.id,
    required this.title,
    this.isCompleted = false,
  });

  TaskModel copyWith({
    String? id,
    String? title,
    bool? isCompleted,
  }) {
    return TaskModel(
      id: id ?? this.id,
      title: title ?? this.title,
      isCompleted: isCompleted ?? this.isCompleted,
    );
  }

  @override
  List<Object?> get props => [id, title, isCompleted];
}
```

```dart
// data/models/task_dto.dart
class TaskDto {
  static TaskModel fromJson(Map<String, dynamic> json) => TaskModel(
    id: json['id'] as String,
    title: json['title'] as String? ?? '',
    isCompleted: json['isCompleted'] as bool? ?? false,
  );
}
```

Parse defensively (`as String?`, defaults, `num`/`toString` for legacy values) and preserve unknown server fields where the API requires round-tripping them; existing exceptions are documented in `docs/architecture-debt.md`.

### 3. Dependency Injection (`get_it`)

Register everything manually in `lib/core/di/service_locator.dart` inside the async `initServiceLocator()`:

```dart
final sl = GetIt.instance;

Future<void> initServiceLocator() async {
  final preferences = await SharedPreferences.getInstance();
  sl.registerSingleton<SharedPreferences>(preferences);

  sl.registerLazySingleton<Dio>(() => createDio(sl(), workspaceStorage: sl()));
  sl.registerLazySingleton<TaskRepository>(() => TaskRepositoryImpl(sl()));

  // Cubits are factories; app-wide singletons get a dispose callback.
  sl.registerFactory<TaskCubit>(() => TaskCubit(sl()));
}
```

App-wide Cubits (`CallCubit`, `ThemeCubit`, `LocaleCubit`, `PushCubit`, `NotificationPreferencesCubit`) are singletons with `dispose: (cubit) => cubit.close()`.

### 4. State Management (`flutter_bloc`)

- Prefer `Cubit` with an immutable `Equatable` state that exposes explicit `loading / success / failure` information.
- Always handle loading, empty, success and failure paths; keep the previous data on refresh where the screen needs it.
- Scope state to the active account/workspace and ignore late replies after the scope changes.

### 5. Networking

- Always use the shared `Dio` from DI (`createDio`); never construct a new client for a feature.
- `AuthInterceptor` adds the bearer token and the active workspace header; a 401 marks `AuthSession` unauthenticated and the router redirects to `/login`.
- Wrap calls so failures surface as feature exceptions (`PlannerException`, `ChatException`, …) with user-readable messages.

### 6. Navigation (`go_router`)

- All transitions go through `lib/core/router/app_router.dart`.
- The authenticated shell is a `StatefulShellRoute.indexedStack` with five branches: `/dashboard`, `/projects`, `/messenger`, `/inbox`, `/planner`.
- `MainShell.extendBody` stays `false`, and branch-owned modal routes open with the nearest navigator, so sheets and nested scaffolds end above the glass navigation bar.
- Pass non-URL state through `extra` (records such as `(StorageScope, StorageItem)`), and guard routes with `redirect` when `extra` is missing.

### 7. UI, theme and localization

- Use `AppTheme`, `AppColors`/`AppColors.of(context)` and `AppUiTokens`; do not hardcode component colours.
- Reuse `core/widgets` (dialogs, sheets, snack bars, avatars, headings) before creating a new widget.
- Icons come from `lucide_icons_flutter`; fonts from `google_fonts` via the theme; images via `cached_network_image` / `flutter_svg`.
- Text goes through `tr(context, 'русский текст')` or an explicit template `tr(context, '{p0} мин', {'p0': value})`. Only exact static labels and explicit templates are translated — never interpolate user content into translated patterns.
- Keep `AppFormSurface` on the active `inputDecorationTheme`; never force the light input theme inside it.

### 8. Build-time configuration and secrets

- Yandex Maps key is injected at build time: `flutter run --dart-define-from-file=.config/yandex_maps.local.json` (see `docs/YANDEX_MAPS.md`). CI can pass `--dart-define=YANDEX_MAPS_API_KEY=...`.
- Local credentials live in the git-ignored `.config/` directory (`firebase-admin*.local.json`, `firebase-test-device.local.json`, `yandex_maps.local.json`). Never commit keys, never move them into `lib/` or `assets/`. The whole directory is ignored, so extra local files there cannot leak.

---

## 🚀 Workflow Checklist for Agents

When generating or modifying code in **Jospar Me**:

1. Read `.agents/knowledge/lessons.md` first and apply the relevant lessons.
2. Do **NOT** introduce packages that require `build_runner` (e.g., `freezed`, `json_serializable`, `injectable`, `hive_generator`).
3. Do **NOT** reference `.g.dart` or `.freezed.dart` files.
4. Use `Dio` for API calls and wrap responses in explicit model parsers.
5. Use `GoRouter` for all screen transitions.
6. Keep dependencies pointing inward: presentation → domain; data implements domain contracts. Do not add new `presentation → data` imports (see `docs/architecture-debt.md`).
7. Reuse existing core widgets, error mapping, storage and routing patterns instead of duplicating them.
8. Format and verify the touched code:
   ```sh
   dart format lib test
   flutter analyze
   flutter test test/features/<feature>            # narrowest relevant tests
   flutter test integration_test/planner_week_drag_test.dart -d <device-id>   # when device behaviour is involved
   ```
9. Report checks that could not run, and never present a failing baseline as a new regression (or vice versa).

---

## 🤖 Project Agent Routing

Project-specific agents are implemented as Codex skills under `.agents/skills/`:

- Use `jospar-feature` for end-to-end product functionality, repositories, DTOs, Cubits/BLoCs, DI, and routing.
- Use `jospar-ui` for screens, widgets, responsive layout, accessibility, and visual polish.
- Use `jospar-testing` when the requested outcome is test coverage, regression reproduction, or test repair.
- Use `jospar-review` for code-review and audit requests. Review is read-only unless the user also requests fixes.
- Use `jospar-idea-council` when the user wants multiple independent opinions, structured debate, voting, or a shared decision about an idea.

When a task clearly matches one of these skills, read its complete `SKILL.md` before acting. If multiple skills apply, use the smallest set that covers the request and state their order. Explicit invocations such as `$jospar-feature` or `$jospar-review` take precedence.

Full agent documentation is maintained in `docs/AI_AGENTS.md`.

### Continuous Agent Improvement

Before project work, selected agents must read `.agents/knowledge/lessons.md` and apply relevant verified lessons. At the end of a completed task, evaluate whether the work produced a reusable project-specific lesson. Record it only when it satisfies the acceptance rules in `docs/AI_AGENTS.md`; do not add generic advice, speculation, secrets, personal data, or duplicate entries.

If a verified lesson changes an agent workflow, update the relevant `SKILL.md` and run the skill validator. Continuous improvement changes repository guidance only; it does not retrain the underlying model.
