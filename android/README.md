# AnimeKit for Android

This directory contains the native Android application shell. It intentionally has no shared module or ported iOS feature code yet.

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

The instrumentation artifact includes a Compose UI test for the `AnimeKit` root label. Project policy excludes running it on an emulator.

Phase 0 contracts, build locks, and completion scope are documented in [`phase0/README.md`](phase0/README.md).
