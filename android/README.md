# AnimeKit for Android

This directory contains the native Android application. Phase 2 adds the persistent photo library and Android media access layer to the Phase 1 module, navigation, and Material 3 foundation.

## Modules

- `app`: single Activity, `AppContainer`, system Photo Picker integration, route keys, a saveable back stack, and Navigation 3 bottom-sheet scenes
- `core:domain`: public photo-library and repository contracts
- `core:database`: Room 3 schema v1, internal DAO, transactional repository, bundled SQLite driver, and exported schemas
- `core:media`: permission policy, MediaStore and persisted Picker URI access, serialized reconciliation, ContentObserver events, and the shared Coil thumbnail entry point
- remaining `core` modules: ML, analysis, design system, and testing boundaries
- `feature`: albums, analysis, review, duplicates, viewer, and settings screen shells

Feature modules expose screens and event callbacks. The app module owns route mapping and launches `PickMultipleVisualMedia(ImageOnly)`. It does not request photo permissions automatically; the permission request contract is available for the Phase 5 UI. Picker-only imports remain available when library permission is denied.

The media coordinator establishes a first-run timestamp baseline, discovers only newer MediaStore images under full access, and imports every system-selected item under Android 14+ partial access. MediaStore queries are limited only by the current access scope and sync cursor. App start, resume, and MediaStore observer events use the same serialized reconciliation path. Missing or revoked originals remain in Room with an availability state and can recover after access is restored.

AnimeKit keeps one `PhotoAsset` per original and classifies it internally through each detected head's character relationship. A photo can belong to multiple characters, while character photo lists must de-duplicate by photo ID. Classification never copies or moves media files; only an explicit original-delete action uses the system approval flow.

## Requirements

- Android Studio with its bundled JDK 17 or newer
- Android SDK Platform 37

The app compiles against API 37 while targeting the stable Android 16 behavior level (API 36). Its minimum supported version is API 28.

## Build and verify

From the `android/` directory:

```sh
./gradlew assembleDebug
./gradlew testDebugUnitTest
./gradlew lintDebug
./gradlew assembleDebugAndroidTest
```

Kotlin and Java warnings, including deprecated API warnings, fail compilation. Lint warnings also fail the build; checks for intentionally pinned SDK and dependency versions are excluded.

The unit suite verifies route serialization, schema converters, DAO Flow behavior, transaction rollback, file-database restoration, permission combinations, cursor boundaries, partial selection, Picker idempotency, grant failure, and availability recovery. The instrumentation artifact includes the Room v1 `MigrationTestHelper` harness plus navigation restoration, back-navigation, and the enabled Albums photo-add action. Project policy excludes running it on an emulator.

Phase 2 was verified with all four commands above on August 3, 2026. The system Photo Picker and runtime permission dialogs still require the planned user device verification.

Phase 0 contracts, build locks, and completion scope are documented in [`phase0/README.md`](phase0/README.md).
