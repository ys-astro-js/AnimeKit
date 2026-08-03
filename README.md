# AnimeKit

AnimeKit is organized as two independent native applications. Platform code and build systems are intentionally kept separate; there is no shared module or cross-platform abstraction.

## Platforms

- [`ios/`](ios/README.md): SwiftUI proof of concept with the existing on-device photo analysis flow.
- [`android/`](android/README.md): Buildable Jetpack Compose application shell for future Android feature work.

## Quick verification

```sh
cd android
./gradlew assembleDebug testDebugUnitTest lintDebug assembleDebugAndroidTest
```

For iOS setup and verification, follow [`ios/README.md`](ios/README.md). iOS and Android dependencies are managed inside their respective directories.
