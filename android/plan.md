# AnimeKit Android 포팅 계획

## 주의사항

- 단계별 작업은 `todo.md` 확인
- Plan의 각 단계를 작업할 때 그에 대응되는 iOS 구현을 반드시 확인할 것.
- 시뮬레이터 및 실기기 검증은 사용자가 직접 수행할 예정이므로, 임의 판단하여 시뮬레이터 및 실기기 검증을 시도하거나 plan에 완료 조건으로 집어넣지 않는다.

## 요약

iOS의 데이터·분석 동작과 화면 계층은 유지하되, Android 구현은 단일 Activity, Jetpack Compose, Navigation 3, Material 3 Expressive, UDF/StateFlow 구조로 새로 구성한다. 현재 Android 골격의 `assembleDebug`, 단위 테스트, lint, AndroidTest APK 빌드는 통과한 상태를 기준선으로 삼는다.

핵심 결정은 다음과 같다.

- iOS의 ONNX 세 모델을 변환·양자화 없이 그대로 사용한다.
- Snapdragon에서는 ONNX Runtime QNN GPU를 우선하고, 초기화 또는 그래프 할당 실패 시 CPU로 명시적으로 폴백한다.
- QNN HTP/NPU 최적화는 별도 TODO/ADR로 남기며 v1 코드 경로에는 넣지 않는다.
- Samsung Gallery 연동은 비공개 API가 아니라 MediaStore의 `Pictures/AnimeKit/<캐릭터명>` 관리 사본으로 구현한다. Galaxy Gallery도 앨범 추가 시 Copy/Move 방식을 사용한다. [Samsung Gallery 안내](https://www.samsung.com/in/support/mobile-devices/how-to-create-albums-in-gallery-app-on-galaxy-device/), [Android 공유 미디어 저장소](https://developer.android.com/training/data-storage/shared/media)
- 분석은 장시간 WorkManager와 `mediaProcessing` 포그라운드 서비스 알림으로 앱이 백그라운드에 가도 이어가고, 사진 단위 체크포인트로 재개한다. [장기 실행 Worker](https://developer.android.com/develop/background-work/background-tasks/persistent/how-to/long-running), [Android 15 FGS 제한](https://developer.android.com/about/versions/15/changes/foreground-service-types)
- 커스텀 전환·매치드 지오메트리·스크러버 애니메이션은 이식하지 않는다. Material motion을 기본으로 하고 빈 부분만 One UI의 100–500ms 기본 모션 원칙을 적용한다. [One UI Motion](https://developer.samsung.com/one-ui/motion/basic.html)

## 아키텍처와 인터페이스

### 모듈 및 상태 관리

- `:app`, `:core:{domain,database,media,ml,analysis,designsystem,testing}`, `:feature:{albums,analysis,review,duplicates,viewer,settings}`로 분리한다.
- 단일 Activity와 Navigation 3 안정 버전, 화면별 ViewModel, `StateFlow` 기반 단방향 데이터 흐름, `collectAsStateWithLifecycle`을 사용한다. [Android 권장 아키텍처](https://developer.android.com/topic/architecture/recommendations), [Navigation 3 릴리스](https://developer.android.com/jetpack/androidx/releases/navigation3)
- 초기에는 Hilt 없이 `AppContainer`와 생성자 주입을 사용한다. 비동기 작업과 저장소 경계를 인터페이스로 분리해 테스트 대체가 가능하도록 한다.
- 버전은 Phase 1에서 고정한다: Material3 `1.5.0-alpha24`, Navigation3 `1.1.4`, Lifecycle `2.11.0`, WorkManager `2.11.2`, Room3 `3.0.0`, Coil3 `3.5.0`, Telephoto `0.19.0`. Expressive API 외 실험 API 사용은 피하고 필요한 opt-in은 디자인 시스템 모듈에 격리한다. [Material3 릴리스](https://developer.android.com/jetpack/androidx/releases/compose-material3), [Room3 릴리스](https://developer.android.com/jetpack/androidx/releases/room3)

### 주요 내부 인터페이스

- `InferenceEngine`
  - `prepare()`, `detectHeads()`, `extractEmbedding()`, `pairwiseDistances()`, `backendStatus()`
  - 실제 EP, 폴백 원인, 모델 해시와 버전을 진단 상태로 제공한다.
- `MediaSourceRepository`
  - 전체·부분·거부 접근 상태, MediaStore 검색, Photo Picker URI, 원본 스트림, 시스템 삭제 승인 요청을 캡슐화한다.
- `GalleryAlbumRepository`
  - 캐릭터 구성원 사본 동기화, 이름 변경, 구성원 제거, 전체 초기화를 담당한다.
- `AnimeKitRepository`
  - 캐릭터·사진·머리·중복·분석 상태를 Room 트랜잭션과 Flow로 제공한다.
- `AnalysisCoordinator`
  - 고유 분석 작업 enqueue/cancel, 체크포인트 재개와 진행률을 담당한다.
- 오류는 권한, 모델, 추론 백엔드, 원본 접근, Gallery 동기화, 사용자 승인 필요 상태로 구분한다. 분류 저장 성공과 Gallery 사본 동기화 성공을 동일한 완료 상태로 취급하지 않는다.

### 데이터와 모델

- Room3에 `PhotoAsset`, `DetectedHead`, `Character`, `SyncCursor`, `DuplicateHash`, `DuplicateGroup`, `ManagedAlbumCopy`, `AnalysisRun`, `GallerySyncOutbox`를 저장한다.
- 768차원 임베딩은 BLOB으로 저장한다. 캐릭터 후보는 전체 임베딩의 정확한 cosine 거리로 상위 5개를 구한 뒤 metrics ONNX로 재정렬한다. 별도 벡터 인덱스는 실제 병목이 확인될 때만 추가한다.
- iOS의 임계값, letterbox, 정규화, NMS, OPTICS Xi, medoid, mergeCCIP, PDQ 품질·해밍 기준을 그대로 포팅한다.
- PDQ는 현재 고정된 Meta C++ 소스를 JNI/CMake로 재사용한다.
- `.animecharacters` JSON의 type identifier, format version 1, embedding model version, merge/replace 의미를 그대로 유지한다.

### 모델 및 GPU 정책

- `ios/AnimeAlbum/Resources/Models`를 Android 패키징의 단일 원본으로 사용하고 별도 모델 복사본을 저장소에 만들지 않는다.
- 세 파일의 이름과 SHA-256을 빌드에서 검증하고 `.onnx` 압축을 비활성화한다. 런타임에서 직접 파일 접근이 불가능하면 해시 기반 버전 디렉터리에 한 번만 복사한다.
- ORT `1.27.0`과 호환 Qualcomm AI Runtime SDK 버전을 잠근 재현 가능한 custom AAR 빌드를 마련한다. Android의 QNN은 SDK와 소스 빌드가 필요하다. [ORT Android 빌드](https://onnxruntime.ai/docs/build/android.html)
- arm64 Snapdragon에서는 QNN GPU EP를 먼저 등록하고 CPU EP를 폴백으로 둔다. detector와 feature 모델은 실제 QNN GPU 그래프 할당을 프로파일로 확인한다. metrics 모델은 QNN 호환 시 GPU, 그렇지 않으면 CPU를 허용한다. [QNN EP](https://onnxruntime.ai/docs/execution-providers/QNN-ExecutionProvider.html)
- NNAPI는 GPU와 NPU 선택을 보장하지 않으므로 이번 우선 경로에 넣지 않는다. QNN HTP/NPU는 측정 자료와 별도 ADR만 남긴다.

### 미디어 및 Samsung Gallery

- Android 14 이상은 전체·선택 사진·거부를 구분하고 `READ_MEDIA_VISUAL_USER_SELECTED`을 처리한다. 권한 상태 자체는 저장하지 않고 매번 시스템에서 확인한다. [부분 사진 접근](https://developer.android.com/about/versions/14/changes/partial-photo-video-access)
- 기존 사진 선택은 Photo Picker와 persistable URI를 사용하며 로컬·클라우드 항목을 지원한다. 클라우드 라이브러리의 자동 전체 열거는 지원하지 않는다. [Photo Picker](https://developer.android.com/training/data-storage/shared/photo-picker)
- iOS와 동일하게 최초 실행 시점을 기준선으로 기록하고 이후 새 사진만 자동 발견한다. 기존 사진은 사용자가 Photo Picker로 추가한다.
- 관리 사본은 `Pictures/AnimeKit/<정규화된 캐릭터명>`에 `IS_PENDING` 절차로 생성한다. 같은 원본이 여러 캐릭터에 속하면 캐릭터마다 한 사본을 만든다.
- 이름 충돌 시 `이름 (2)` 형식의 안정된 경로를 할당하고 DB에 보존한다. 캐릭터 이름 변경 시 앱 소유 사본만 새 경로로 이동한다.
- 관리 사본 URI와 AnimeKit 경로는 분석·중복 검색에서 항상 제외한다.
- 구성원 변경은 outbox를 통해 멱등하게 반영한다. 실패한 복사·삭제·이동은 상태 화면에 표시하고 재시도한다.
- 캐릭터 삭제, 구성원 제거, 초기화는 관리 사본만 삭제한다. 원본 사진은 보존하며 원본 삭제 기능은 `MediaStore.createDeleteRequest` 사용자 승인을 거친다. [MediaStore API](https://developer.android.com/reference/android/provider/MediaStore.html)

### Compose UI

- Albums의 큰 상단 앱바, 왼쪽 설정, 오른쪽 사진 추가, 검토 행, 캐릭터 그리드, 하단 분석 상태 도구 모음 구성을 유지한다.
- `LargeFlexibleTopAppBar`, `HorizontalFloatingToolbar`, `ModalBottomSheet`, `FlexibleBottomAppBar`, 표준 dialog/menu/button/progress 구성요소를 우선한다.
- 캐릭터 상세는 hero와 사진 grid 구조를 유지하고, 검토·중복·배정·설정 화면의 정보 구조와 toolbar action 위치를 iOS와 동일하게 배치한다.
- 사진 브라우저는 `HorizontalPager`, Telephoto `ZoomableAsyncImage`, Coil3를 사용한다. 커스텀 zoom transition, matched geometry, 자동 스크러버 애니메이션은 제외한다.
- 확장 화면과 폴더블은 `ListDetailPaneScaffold`를 사용하되 compact 화면의 탐색 계층은 iOS와 동일하게 유지한다. [Adaptive canonical layouts](https://developer.android.com/develop/adaptive-apps/guides/canonical-layouts)
- 사용자 지시 없이 신규 안내 문구나 부연 설명을 추가하지 않는다. 기존 권한·오류·확인 문구만 Android 동작에 맞춰 옮긴다..

## 확정 가정

- 현재 `minSdk 28`, `compileSdk 37`, `targetSdk 36`, JDK 17을 유지한다.
- 분석·임베딩·클러스터링은 전부 온디바이스이며 외부 업로드를 추가하지 않는다.
- 관리 사본으로 발생하는 저장 공간 증가는 Samsung Gallery 호환성을 위한 의도된 비용이다.
- 지원되지 않는 SoC와 QNN 실패 기기는 CPU로 동작하며, 사용자에게 GPU 사용을 허위 표시하지 않는다.
- 모델 변환·양자화·HTP/NPU·별도 벡터 DB·커스텀 iOS 애니메이션은 이번 포팅 범위 밖이다.
- 배포 라이선스 검토가 해결되지 않으면 내부 빌드 검증까지만 진행하고 공개 배포를 차단한다.