# AnimeKit 작업 규칙

## 공통

- 사용자의 명시적 지시가 없으면 UI에 설명 텍스트, 안내 문구, 부연 문구를 추가하지 않는다.
- `ios/`와 `android/`는 공유 모듈이 없는 독립 네이티브 앱이다. 플랫폼 간 추상화나 소스 공유 계층을 새로 만들지 않는다.
- 플랫폼 작업 전에 해당 디렉터리의 `AGENTS.md`를 읽는다. iOS와 Android의 UI 원칙 및 테스트 실행 제한이 서로 다르다.

## Android

- Gradle 루트는 `android/`이다. 전체 검증은 그 디렉터리에서 `./gradlew assembleDebug testDebugUnitTest lintDebug assembleDebugAndroidTest`로 실행한다. instrumentation은 APK 조립까지만 하고 에뮬레이터나 실기기에서 임의 실행하지 않는다.
- 집중 검증은 모듈 task를 사용한다. 예: `./gradlew :core:ml:testDebugUnitTest` 또는 `./gradlew :core:ml:testDebugUnitTest --tests 'com.stratocanvas.animekit.core.ml.VectorMathTest'`.
- `:app`이 단일 Activity, Navigation 3 route 연결, `AppContainer` 조립을 소유한다. 계약은 `:core:domain`, 구현은 `:core:{database,media,ml,analysis}`, 화면과 callback은 `:feature:*`에 둔다. Hilt 대신 생성자 주입과 `AppContainer`를 사용한다.
- 포팅 작업은 `android/plan.md`의 고정 계약과 `android/todo.md`의 현재 Phase를 먼저 확인한다. iOS와 경험 또는 동작이 달라질 판단은 임의로 확정하지 않는다.
- Android ML 모델의 원본도 `ios/AnimeAlbum/Resources/Models/*.onnx`이다. 별도 복사본을 추가하지 않는다. `:core:ml`의 `preBuild`가 `android/phase0/model-contract.json` 기준으로 파일 크기와 SHA-256을 검증한다.
- `android/core/database/objectbox-models/default.json`은 ObjectBox schema ID 이력이다. entity 변경 시 함께 갱신하고 기존 ID를 재사용하거나 파일을 초기화하지 않는다.
- Kotlin/Java 경고와 lint 경고는 오류다. JDK 17+, SDK 37, NDK `29.0.14206865`, CMake `3.31.6`이 필요하며 ML/native 산출물은 `arm64-v8a` 전용이다.

## iOS

- 설정과 제한은 `ios/AGENTS.md`를 따른다. Xcode 26+ Beta 프로젝트이며 Simulator 대상은 build만 허용되고 test는 실행하지 않는다. Photos, 성능, ONNX backend 검증은 물리 iOS 18+ 기기가 필요하다.
- `ios/project.yml`이 XcodeGen 원본이다. target 또는 build 설정은 생성된 `project.pbxproj`가 아니라 이 파일에서 변경한다. `ios/Scripts/bootstrap.sh`는 모델 다운로드/변환, `xcodegen generate`, `pod install --repo-update`, ObjectBox 설정을 순서대로 수행한다.
- iOS와 Android가 함께 쓰는 ONNX 파일은 gitignored 산출물이며 `ios/Scripts/download-models.sh`가 고정 checksum으로 복원한다. 모델 계약을 바꿀 때 해당 스크립트와 `android/phase0/model-contract.json`을 함께 검토한다.
- ObjectBox entity 변경 시 `ios/model-AnimeAlbum.json`과 `ios/generated/EntityInfo-AnimeAlbum.generated.swift`를 생성 흐름으로 갱신한다. schema ID 이력을 수동으로 초기화하지 않는다.
