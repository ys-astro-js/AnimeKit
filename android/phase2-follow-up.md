# Phase 2 후속 수정

Phase 2 구현은 빌드와 현재 자동 테스트를 통과했지만, 완료 판정 전에 아래 항목을 수정하고 회귀 테스트를 추가해야 한다.

## 완료 차단 결함

### Photo Picker와 MediaStore 항목 중복

- `AndroidMediaSourceRepository.resolvePickerUri()`는 Picker URI에서 `_id`와 `volume_name`을 읽어 MediaStore identity를 만들려고 한다.
- Android Photo Picker URI가 조회할 수 있는 열은 `MediaStore.PickerMediaColumns`로 제한되므로 이 identity는 실제 Picker 경로에서 만들어지지 않는다.
- 이미 MediaStore로 발견된 사진을 Picker에서 다시 선택하면 `media:*` 행과 `picker:*` 행이 함께 남아 중복 표시, 중복 분석, Gallery 사본 중복으로 이어질 수 있다.
- Picker URI와 MediaStore URI가 달라도 동일 로컬 사진을 하나의 `PhotoAsset`으로 합칠 수 있는 명시적 identity 전략이 필요하다. CloudMediaProvider 항목은 MediaStore 항목으로 임의 병합하지 않는다.

검증 조건:

- 기준선 이후 자동 발견된 로컬 사진을 Picker에서 다시 선택해도 DB 행이 하나만 남는다.
- 부분 접근으로 발견된 로컬 사진을 Picker에서 다시 선택해도 DB 행이 하나만 남는다.
- 서로 다른 cloud URI는 별개 항목으로 유지된다.
- 테스트가 fake `PhotoAsset`에 identity를 직접 주입하지 않고 실제 Picker column 제약을 재현한다.

참고: [Android MediaStore Photo Picker 계약](https://developer.android.com/reference/android/provider/MediaStore.html)

### 캐시된 thumbnail 성공의 availability 오판

- `PhotoThumbnail`은 Coil `onSuccess`가 호출되면 `Missing` 또는 `PermissionRevoked`를 `Available`로 변경한다.
- Coil 성공은 메모리나 디스크 캐시에서도 발생할 수 있으므로 thumbnail 표시 성공만으로 원본 URI 접근 가능성을 증명할 수 없다.
- 원본 availability 복구는 실제 `ContentResolver` 접근이 성공한 경우에만 저장해야 한다.

검증 조건:

- 원본 삭제 후 캐시된 thumbnail을 표시해도 `Missing`이 유지된다.
- 권한 취소 후 캐시된 thumbnail을 표시해도 `PermissionRevoked`가 유지된다.
- 실제 원본 접근이 다시 가능해진 경우에만 `Available`로 복구된다.

참고: [Coil `SuccessResult`](https://coil-kt.github.io/coil/api/coil-core/coil3.request/-success-result/index.html)

## 변경 친화성 보완

### Picker grant 실패 상태 보존

- Picker URI와 origin을 보존하는 병합에서 `PersistGrantFailed`도 함께 보존한다.
- `PersistGrantFailed` 항목과 동일한 MediaStore 항목을 full refresh가 발견하는 전이를 회귀 테스트로 추가한다.

### Refresh 요청 합치기

- 앱 시작, `onResume`, `ContentObserver`에서 들어오는 refresh 요청을 active 작업 하나와 pending 재실행 한 번으로 합친다.
- 이벤트 burst가 발생해도 사진 수와 이벤트 수를 곱한 횟수만큼 전체 availability 검사가 반복되지 않도록 한다.

### Thumbnail의 저장소 결합 제거

- `PhotoThumbnail`은 availability callback만 받고, repository 변경은 소비자 또는 상태 소유 계층에서 수행한다.
- repository mutation을 유지해야 한다면 별도 이름과 최소 전용 interface로 책임을 드러낸다.

### Photo Picker 연결 테스트 강화

- 사진 추가 버튼의 click action 존재만 확인하지 않고, 클릭 후 주입된 `onAddPhotos` callback 실행을 검증한다.
- 시스템 Photo Picker와 runtime permission dialog는 프로젝트 정책에 따라 실기기에서 별도로 검증한다.

## 완료 검증

후속 수정 후 다음 명령이 모두 통과해야 한다.

```sh
./gradlew assembleDebug
./gradlew testDebugUnitTest
./gradlew lintDebug
./gradlew assembleDebugAndroidTest
```

Phase 2 종료 조건인 전체·부분·거부·Picker-only 상태의 재시작 복원은 실제 파일 DB와 coordinator를 결합한 테스트로 확인한다.
