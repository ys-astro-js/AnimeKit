# Phase 2 후속 수정 — 해결됨

- 상태: 해결됨
- 결함 및 회귀 테스트 반영: `92bef8e`
- 내부 캐릭터 분류 전환 반영: `e6d2cc8`
- 영속성 backend: iOS와 동일한 ObjectBox

Phase 2 최초 구현 이후 발견된 아래 결함과 변경 친화성 보완 사항은 모두 구현 및 회귀 테스트에 반영되었다. 이 문서는 활성 작업 목록이 아니라 해결 배경과 회귀 조건을 기록한다.

## 해결된 완료 차단 결함

### Photo Picker와 MediaStore 항목 중복

- 최초 구현은 Picker URI에서 `_id`와 `volume_name`을 조회하려 했지만, 해당 열은 `MediaStore.PickerMediaColumns` 계약에 포함되지 않아 실제 Picker 경로에서 MediaStore identity를 만들 수 없었다.
- 수정 후에는 Picker가 제공하는 로컬 `DATA`를 MediaStore 항목과 대조해 동일 로컬 사진을 하나의 `PhotoAsset`으로 병합한다.
- CloudMediaProvider 항목은 로컬 경로 identity를 사용하지 않고 URI 기반 identity를 유지한다.

검증 조건:

- [x] 기준선 이후 자동 발견된 로컬 사진을 Picker에서 다시 선택해도 DB 행이 하나만 남는다.
- [x] 부분 접근으로 발견된 로컬 사진을 Picker에서 다시 선택해도 DB 행이 하나만 남는다.
- [x] 서로 다른 cloud URI는 별개 항목으로 유지된다.
- [x] 테스트가 fake `PhotoAsset`에 identity를 직접 주입하지 않고 실제 Picker column 제약을 재현한다.

참고: [Android `MediaStore.PickerMediaColumns` 계약](https://developer.android.com/reference/android/provider/MediaStore.PickerMediaColumns)

### 캐시된 thumbnail 성공의 availability 오판

- 최초 구현은 Coil `onSuccess`가 호출되면 `Missing` 또는 `PermissionRevoked`를 `Available`로 변경했다. Coil 성공은 메모리나 디스크 캐시에서도 발생할 수 있어 원본 URI 접근 가능성을 증명하지 못했다.
- 수정 후 `PhotoThumbnail`은 thumbnail 실패만 callback으로 전달하며 성공 시 availability를 변경하지 않는다.
- 원본 availability 복구는 coordinator가 실제 `ContentResolver` 접근 결과를 확인한 경우에만 저장한다.

검증 조건:

- [x] 원본 삭제 후 캐시된 thumbnail을 표시해도 `Missing`이 유지된다.
- [x] 권한 취소 후 캐시된 thumbnail을 표시해도 `PermissionRevoked`가 유지된다.
- [x] 실제 원본 접근이 다시 가능해진 경우에만 `Available`로 복구된다.

참고: [Coil `SuccessResult`](https://coil-kt.github.io/coil/api/coil-core/coil3.request/-success-result/index.html)

## 반영된 변경 친화성 보완

### Picker grant 실패 상태 보존

- [x] Picker URI와 origin을 보존하는 병합에서 `PersistGrantFailed`도 함께 보존한다.
- [x] `PersistGrantFailed` 항목과 동일한 MediaStore 항목을 full refresh가 발견하는 전이를 회귀 테스트로 추가한다.

### Refresh 요청 합치기

- [x] 앱 시작, `onResume`, `ContentObserver`에서 들어오는 refresh 요청을 active 작업 하나와 pending 재실행 한 번으로 합친다.
- [x] 이벤트 burst가 발생해도 사진 수와 이벤트 수를 곱한 횟수만큼 전체 availability 검사가 반복되지 않도록 한다.

### Thumbnail의 저장소 결합 제거

- [x] `PhotoThumbnail`은 availability callback만 받고, repository 변경은 소비자 또는 상태 소유 계층에서 수행한다.

### Photo Picker 연결 테스트 강화

- [x] 사진 추가 버튼의 click action 존재만 확인하지 않고, 클릭 후 주입된 `onAddPhotos` callback 실행을 검증한다.
- 시스템 Photo Picker와 runtime permission dialog는 프로젝트 정책에 따라 실기기에서 별도로 검증한다.

## 완료 검증

다음 명령은 이후 변경의 회귀 검증 기준으로 유지한다.

```sh
./gradlew assembleDebug
./gradlew testDebugUnitTest
./gradlew lintDebug
./gradlew assembleDebugAndroidTest
```

Phase 2 종료 조건인 전체·부분·거부·Picker-only 상태의 재시작 복원은 디스크 기반 ObjectBox store와 coordinator를 결합한 테스트로 확인한다.
