# AnimeKit Android 포팅 계획

## 주의사항

- 단계별 작업은 `todo.md` 확인
- Plan의 각 단계를 작업할 때 그에 대응되는 iOS 구현을 반드시 확인할 것.
- 실기기 검증은 사용자가 직접 수행할 예정이므로, 임의 판단하여 실기기 검증을 시도하거나 plan에 완료 조건으로 집어넣지 않는다. 시뮬레이터는 허용.

## 요약

iOS의 데이터·분석 동작과 화면 계층은 유지하되, Android 구현은 단일 Activity, Jetpack Compose, Navigation 3, Material 3 Expressive, UDF/StateFlow 구조로 새로 구성한다. 현재 Android 골격의 `assembleDebug`, 단위 테스트, lint, AndroidTest APK 빌드는 통과한 상태를 기준선으로 삼는다.

핵심 결정은 다음과 같다.

- iOS의 ONNX 세 모델을 변환·양자화 없이 그대로 사용한다.
- Snapdragon에서는 ONNX Runtime QNN GPU를 우선하고, 초기화 또는 그래프 할당 실패 시 CPU로 명시적으로 폴백한다.
- QNN HTP/NPU 최적화는 별도 TODO/ADR로 남기며 v1 코드 경로에는 넣지 않는다.
- 사진 원본은 하나의 `PhotoAsset`으로 유지하고, 각 `DetectedHead.characterId` 관계로 앱 내부에서 여러 캐릭터에 분류한다.
- 분석은 장시간 WorkManager와 `mediaProcessing` 포그라운드 서비스 알림으로 앱이 백그라운드에 가도 이어가고, 사진 단위 체크포인트로 재개한다. [장기 실행 Worker](https://developer.android.com/develop/background-work/background-tasks/persistent/how-to/long-running), [Android 15 FGS 제한](https://developer.android.com/about/versions/15/changes/foreground-service-types)
- 임의 전환·스크러버 애니메이션은 이식하지 않는다. 앨범·클러스터 타일과 상세 화면 사이에는 Compose `SharedTransitionLayout`과 `sharedBounds` 기반 container transform을 사용한다. 그 밖의 계층형 화면 이동은 M3 forward/backward 패턴인 Shared Axis X(짧은 수평 이동 + fade-through)를 사용하고, lateral은 pager/tab 기본 이동, top-level은 fade-through, modal destination은 M3 `ModalBottomSheet` enter/exit을 사용한다. [M3 transition patterns](https://m3.material.io/styles/motion/transitions/transition-patterns), [Compose shared elements](https://developer.android.com/develop/ui/compose/animation/shared-elements)

## 아키텍처와 인터페이스

### 모듈 및 상태 관리

- `:app`, `:core:{domain,database,media,ml,analysis,designsystem,testing}`, `:feature:{albums,analysis,review,duplicates,viewer,settings}`로 분리한다.
- 단일 Activity와 Navigation 3 안정 버전, 화면별 ViewModel, `StateFlow` 기반 단방향 데이터 흐름, `collectAsStateWithLifecycle`을 사용한다. [Android 권장 아키텍처](https://developer.android.com/topic/architecture/recommendations), [Navigation 3 릴리스](https://developer.android.com/jetpack/androidx/releases/navigation3)
- 초기에는 Hilt 없이 `AppContainer`와 생성자 주입을 사용한다. 비동기 작업과 저장소 경계를 인터페이스로 분리해 테스트 대체가 가능하도록 한다.
- 버전은 Phase 1에서 고정한다: Material3 `1.5.0-alpha24`, Navigation3 `1.1.4`, Lifecycle `2.11.0`, WorkManager `2.11.2`, ObjectBox `5.4.0`, Coil3 `3.5.0`, Telephoto `0.19.0`. Expressive API 외 실험 API 사용은 피하고 필요한 opt-in은 디자인 시스템 모듈에 격리한다. [Material3 릴리스](https://developer.android.com/jetpack/androidx/releases/compose-material3), [ObjectBox Java API](https://objectbox.io/docfiles/java/current/)

### 주요 내부 인터페이스

- `InferenceEngine`
  - `prepare()`, `detectHeads()`, `extractEmbedding()`, `pairwiseDistances()`, `backendStatus()`
  - 실제 EP, 폴백 원인, 모델 해시와 버전을 진단 상태로 제공한다.
- `MediaSourceRepository`
  - 전체·부분·거부 접근 상태, MediaStore 검색, Photo Picker URI, 원본 스트림, 시스템 삭제 승인 요청을 캡슐화한다.
- `AnimeKitRepository`
  - 캐릭터·사진·머리·중복·분석 상태를 ObjectBox 트랜잭션과 Flow로 제공한다.
- `AnalysisCoordinator`
  - 고유 분석 작업 enqueue/cancel, 체크포인트 재개와 진행률을 담당한다.
- 오류는 권한, 모델, 추론 백엔드, 원본 접근, 사용자 승인 필요 상태로 구분한다.

### 데이터와 모델

- ObjectBox에 `PhotoAsset`, `DetectedHead`, `Character`, `SyncCursor`, `DuplicateHash`, `DuplicateGroup`, `AnalysisRun`을 저장한다.
- 캐릭터별 사진은 `DetectedHead.photoId`와 `DetectedHead.characterId` 관계로 계산한다. 한 사진의 여러 머리가 같은 캐릭터에 배정되더라도 repository와 UI에는 사진 ID 기준으로 한 번만 노출한다.
- iOS와 동일하게 `Character.mergedEmbedding`을 768차원 cosine HNSW 인덱스로 저장한다. `neighborsPerNode=30`, `indexingSearchCount=200`, `vectorCacheHintSizeKB=16384`를 사용하고 상위 5개 후보를 metrics ONNX로 재정렬한다. `DetectedHead.embedding`은 `FloatArray`로 저장한다.
- iOS의 임계값, letterbox, 정규화, NMS, OPTICS Xi, medoid, mergeCCIP, PDQ 품질·해밍 기준을 그대로 포팅한다.
- PDQ는 현재 고정된 Meta C++ 소스를 JNI/CMake로 재사용한다.
- `.animecharacters` JSON의 type identifier, format version 1, embedding model version, merge/replace 의미를 그대로 유지한다.

### 모델 및 GPU 정책

- `ios/AnimeAlbum/Resources/Models`를 Android 패키징의 단일 원본으로 사용하고 별도 모델 복사본을 저장소에 만들지 않는다.
- 세 파일의 이름과 SHA-256을 빌드에서 검증하고 `.onnx` 압축을 비활성화한다. 런타임에서 직접 파일 접근이 불가능하면 해시 기반 버전 디렉터리에 한 번만 복사한다.
- 공식 `onnxruntime-android-qnn:1.26.0`과 전이 의존성인 QNN Runtime `2.42.0`을 사용한다. custom AAR 빌드 경로는 사용하지 않는다. [공식 Maven artifact](https://central.sonatype.com/artifact/com.microsoft.onnxruntime/onnxruntime-android-qnn/1.26.0)
- arm64 Snapdragon에서는 QNN GPU EP를 CPU fallback 비활성 상태로 먼저 등록한다. 전체 그래프 할당이나 워밍업이 실패한 모델만 별도 CPU session으로 교체하고 typed 원인을 보존한다. metrics 모델의 QNN 실패는 detector와 feature 상태에 영향을 주지 않는다. [QNN EP](https://onnxruntime.ai/docs/execution-providers/QNN-ExecutionProvider.html)
- NNAPI는 GPU와 NPU 선택을 보장하지 않으므로 이번 우선 경로에 넣지 않는다. QNN HTP/NPU는 측정 자료와 별도 ADR만 남긴다.

### 미디어 및 내부 분류

- Android 14 이상은 전체·선택 사진·거부를 구분하고 `READ_MEDIA_VISUAL_USER_SELECTED`을 처리한다. 권한 상태 자체는 저장하지 않고 매번 시스템에서 확인한다. [부분 사진 접근](https://developer.android.com/about/versions/14/changes/partial-photo-video-access)
- 기존 사진 선택은 Photo Picker와 persistable URI를 사용하며 로컬·클라우드 항목을 지원한다. 클라우드 라이브러리의 자동 전체 열거는 지원하지 않는다. [Photo Picker](https://developer.android.com/training/data-storage/shared/photo-picker)
- iOS와 동일하게 최초 실행 시점을 기준선으로 기록하고 이후 새 사진만 자동 발견한다. 기존 사진은 사용자가 Photo Picker로 추가한다.
- 캐릭터 배정과 해제는 `DetectedHead.characterId`만 변경하며 원본 URI나 파일을 이동·복사하지 않는다. 한 사진은 서로 다른 머리 배정을 통해 여러 캐릭터에 속할 수 있다.
- MediaStore 검색은 현재 접근 범위와 sync cursor만 적용한다. 특정 경로를 앱 생성물로 간주해 제외하지 않는다.
- 캐릭터 삭제, 구성원 제거, 초기화는 내부 DB 관계만 변경하고 원본 사진은 보존한다. 명시적인 원본 삭제 기능만 `MediaStore.createDeleteRequest` 사용자 승인을 거친다. [MediaStore API](https://developer.android.com/reference/android/provider/MediaStore.html)

### Compose UI

- Albums의 큰 상단 앱바, trailing 설정·사진 추가 action, 검토 행, 캐릭터 그리드, 하단 분석 상태 도구 모음 구성을 유지한다. iOS의 leading 설정 버튼은 M3 navigation slot 의미와 충돌하므로 그대로 이식하지 않는다.
- `LargeFlexibleTopAppBar`, `HorizontalFloatingToolbar`, `ModalBottomSheet`, `FlexibleBottomAppBar`, 표준 dialog/menu/button/progress 구성요소를 우선한다.
- M3 component의 기본 color·shape·motion을 override하지 않는다. 사진처럼 component가 아닌 media content의 표시를 제외하고 control에 고정 색상이나 수동 clickable surface를 사용하지 않는다.
- 캐릭터 상세는 hero와 사진 grid 구조를 유지하고, 검토·중복·배정·설정 화면의 정보 구조와 toolbar action 위치를 iOS와 동일하게 배치한다.
- 앨범·클러스터 grid의 간격, 모서리와 metadata overlay는 iOS 값을 유지한다. 사진 grid는 3열, 2dp 간격, 사각 thumbnail을 사용한다.
- 수평 사진·결과 탐색은 Material 3 Carousel 컴포넌트를 사용하며 `LazyRow` 기반 carousel을 만들지 않는다.
- Compose container transform은 관련 있는 접힌 media container와 펼친 상세 container에만 적용한다. bounds·shape와 content fade는 현재 `MaterialTheme.motionScheme`에서 각각 spatial/effects spec을 사용하되, full-screen 전환은 slow, bottom sheet 내부 전환은 default 속도를 선택한다. 텍스트가 포함된 상세 화면은 매 frame 재배치하지 않도록 `ScaleToBounds`를 사용한다. 전환 중 원래 scene은 유지하며 별도의 전체 화면 cross-fade를 겹치지 않는다.
- Navigation 3 `OverlayScene`은 바깥 `SharedTransitionLayout`과 다른 window에서 그려지므로 bottom sheet와 그 내부 상세 화면은 같은 sheet scene에 유지하고, sheet 내부 `AnimatedContent`와 `SharedTransitionLayout`에서 container transform을 수행한다. [Navigation 3 overlay limitation](https://developer.android.com/jetpack/androidx/releases/navigation3#1.1.0-alpha04)
- 사진 브라우저는 `HorizontalPager`, Telephoto `ZoomableAsyncImage`, Coil3를 사용한다. 커스텀 zoom transition, matched geometry, 자동 스크러버 애니메이션은 제외한다.
- 모바일 portrait 레이아웃만 지원한다. landscape·tablet·foldable·expanded layout은 구현 및 Phase 완료 검증 범위에서 제외한다.
- 사용자 지시 없이 신규 안내 문구나 부연 설명을 추가하지 않는다. 기존 권한·오류·확인 문구만 Android 동작에 맞춰 옮긴다.

### M3/Compose 준수 보정 계획

- Phase 5: Navigation3 기본 700ms cross-fade는 M3 forward/backward 패턴과 다르므로 사용하지 않고, 일반 계층 이동에는 공식 Material Shared Axis X 구성을 Compose 표준 animation API에 중앙 적용한다. 앨범·클러스터 타일과 상세 화면은 이 일반 규칙의 예외로 Compose `sharedBounds` container transform을 사용한다. Material Components의 View 전용 transition 클래스는 Compose 화면에 직접 혼용하지 않는다. project 전용 bottom-sheet detent/state, top app bar navigation slot의 설정 action, 수동 clickable album surface, control color override는 제거한다. 사진 추가는 prominent hierarchy의 `FilledIconButton`, 분석 중 진행 표시는 기본 token의 `CircularWavyProgressIndicator`를 사용하고 iOS에 없는 취소 action은 제거한다. [Material Components motion patterns](https://github.com/material-components/material-components-android/blob/master/docs/theming/Motion.md)
- Phase 6: 상세·검토·배정 화면을 `TopAppBar`, `Card`/`ListItem`, `DropdownMenu`, `AlertDialog`, button 계열의 기본 color·shape·motion으로 완성하고 iOS toolbar 배치를 그대로 복제하지 않는다. 미분류 cluster의 선택 진입은 `선택` `TextButton`, 사진 상태는 표준 `Checkbox` semantics로 구현한다. `CharacterDetailScreen.kt`의 disabled placeholder action은 실제 동작과 표준 menu/selection mode로 교체하고, `ReviewScreens.kt`의 사진 위 고정 white count는 M3 `Badge`로 교체한다. `AnalysisScreens.kt`의 `clip + clickable` tile은 clickable `Card`로 교체한다.
- Phase 7: 현재 빈 `PhotoViewerScreen` bottom sheet stub은 구현 완료로 간주하지 않는다. viewer는 full-screen Navigation 3 destination으로 두고, `HorizontalPager`와 Telephoto가 제공하는 pager·zoom gesture만 사용한다. 자체 gesture/transition/chrome animation은 만들지 않는다.
- Phase 8: 중복 목록·비교·확인은 M3 `Card`/`ListItem`과 `AlertDialog`를 사용하고, `DuplicateImagesScreen.kt`의 고정 white keeper label은 기본 color를 사용하는 `Badge`/`AssistChip`으로 교체한다. 삭제 승인은 Android `MediaStore.createDeleteRequest` 시스템 UI에 맡긴다. PDQ threshold, complete-link grouping, keeper 순서(해상도 → 오래된 생성일 → ID)는 iOS와 동일함을 golden set으로 검증한다.
- Expressive API opt-in은 디자인 시스템 경계로 이동한다. feature는 디자인 시스템이 노출하는 표준 component wrapper만 사용하고 foundation primitive로 control을 재구현하지 않는다.

## 확정 가정

- 현재 `minSdk 30`, `compileSdk 37`, `targetSdk 36`, JDK 17을 유지한다.
- 분석·임베딩·클러스터링은 전부 온디바이스이며 외부 업로드를 추가하지 않는다.
- Android 사진 앱에 AnimeKit 캐릭터 앨범을 노출하는 기능은 포팅 범위 밖이다.
- 지원되지 않는 SoC와 QNN 실패 기기는 CPU로 동작하며, 사용자에게 GPU 사용을 허위 표시하지 않는다.
- 모델 변환·양자화·HTP/NPU·별도 벡터 DB·커스텀 iOS 애니메이션은 이번 포팅 범위 밖이다.
- 배포 라이선스 검토가 해결되지 않으면 내부 빌드 검증까지만 진행하고 공개 배포를 차단한다.
