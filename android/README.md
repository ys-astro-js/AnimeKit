# AnimeKit for Android

This directory contains the native Android application foundation. Phase 1 provides the module boundaries, manual dependency container, saveable Navigation 3 routes, Material 3 Expressive design system, and the empty toolbar shells that mirror the iOS screen hierarchy.

## Modules

- `app`: single Activity, `AppContainer`, route keys, a saveable back stack, and Navigation 3 bottom-sheet scenes
- `core`: domain, database, media, ML, analysis, design system, and testing boundaries
- `feature`: albums, analysis, review, duplicates, viewer, and settings screen shells

Feature modules expose screens and event callbacks. The app module owns route mapping, while the design system module contains the shared Expressive theme and app-bar shell.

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

The unit suite verifies every route's serialization contract. The instrumentation artifact includes restoration and back-navigation coverage for regular destinations and bottom-sheet destinations. Project policy excludes running it on an emulator.

Phase 0 contracts, build locks, and completion scope are documented in [`phase0/README.md`](phase0/README.md).
