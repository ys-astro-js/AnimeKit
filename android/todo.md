# 단계별 구현 계획

### Phase 0 — 기술 검증 및 계약 고정

- [x] 세 ONNX 모델의 해시, 입출력 이름·shape·dtype을 모델 계약으로 고정하고 자동 검증한다.
- [x] iOS 단위 테스트에 고정된 전처리·후처리·클러스터링 경계값을 플랫폼 중립 계약으로 기록한다.
- [x] Android ML 구현에서 사용할 ORT·QAIRT·NDK·ABI와 custom QNN AAR 빌드 옵션을 잠근다.
- [x] CPU/QNN 결과 비교에 적용할 수치·판정 허용 기준을 모델 계약에 기록한다.
- [x] 단일 원본과 `DetectedHead` 기반 내부 캐릭터 분류 정책을 ADR로 고정한다.
- [x] ONNX detector의 AGPL 가능성과 CCIP OpenRAIL, PDQ BSD 배포 조건을 검토한다.
- [x] 산출물: 모델 계약서, QNN 빌드 lock, 내부 분류 ADR, 라이선스 배포 판정.
- [x] 종료 조건: 모델 정적 계약 검증과 Android 기준선 빌드가 통과하고, 이후 구현이 따라야 할 ML·내부 분류 계약이 문서로 고정된다.

### Phase 1 — Android 기반 구조

- [x] 모듈, 버전 카탈로그, AppContainer, Navigation 3 route, Expressive theme와 디자인 시스템을 구성한다.
- [x] deprecated API를 경고가 아닌 빌드 실패 대상으로 검사하고 lint·unit·APK 빌드를 CI 기준선으로 만든다.
- [x] iOS 화면 계층을 빈 route와 toolbar shell로 재현한다.
- [x] 종료 조건: 모든 route의 복원·뒤로 가기·딥 상태 복구가 되고 전체 빌드와 lint가 통과한다.

### Phase 2 — 데이터 및 사진 접근

- [x] ObjectBox entity, repository, 트랜잭션, 생성 schema와 store 재시작 테스트를 구현한다.
- [x] API 수준별 사진 권한, 선택 접근, Photo Picker, MediaStore cursor와 ContentObserver를 구현한다.
- [x] Coil 기반 thumbnail 로딩과 원본 URI 유실·권한 취소 처리를 추가한다.
- [x] 기존 Gallery 전용 저장 모델과 MediaStore 경로 제외 필터를 제거한다.
- [x] [`phase2-follow-up.md`](phase2-follow-up.md)의 결함을 수정하고 회귀 테스트를 추가한다.
- [x] 종료 조건: 전체·부분·거부·Picker-only 상태에서 재시작 후 동일한 라이브러리 상태가 복원된다.

### Phase 3 — ML 및 알고리즘 포팅

- [x] 전처리, YOLO 후처리/NMS, CCIP 임베딩·metrics, OPTICS Xi, medoid/mergeCCIP를 포팅한다.
- [x] PDQ JNI와 중복 판정을 추가한다.
- [x] 백엔드 선택과 진단 상태를 구현하되 NPU/HTP는 TODO 문서만 둔다.
- [ ] 종료 조건: iOS golden fixture에 대한 Android CPU 결과와 순수 알고리즘 단위 테스트가 Phase 0 허용 오차를 통과하고, QNN 등록 실패가 명시적 CPU fallback 및 진단 상태로 노출된다.

### Phase 4 — 분석 파이프라인과 내부 분류 저장

- [x] 사진 단위 트랜잭션, 분석 진행 상태, 실패 재시도, ContentObserver·앱 재개·주기 작업 enqueue를 구현한다.
- [x] 고유 long-running WorkManager 작업과 진행·취소 알림, process death 체크포인트 재개를 구현한다.
- [x] 분석 결과의 머리·사진·캐릭터 관계를 사진 단위 ObjectBox 트랜잭션으로 저장한다.
- [ ] processor 전체 경우의 수, WorkManager 직렬화·취소, 이미지 디코딩 fixture와 재시작 복구 테스트를 완료한다.
- [ ] 종료 조건: 중단·재부팅·권한 변경 뒤에도 중복 분석 없이 재개되고 원본 파일은 변경되지 않는다.

### Phase 5 — Albums 및 상태 UI

- [x] 권한, 초기 로딩, 오류, 캐릭터 grid, 검토 행, 분석 상태 toolbar와 status/settings sheet 진입을 구현한다.
- [x] 모바일 portrait 레이아웃에서 dynamic color와 dark mode를 검증한다. landscape·tablet·foldable·expanded layout은 지원 범위에서 제외한다.
- [x] M3 표준에 맞게 root top app bar의 navigation slot을 비우고 설정·사진 추가를 trailing action으로 배치한다.
- [x] 사진 접근 action과 캐릭터 앨범 tile을 각각 기본 color·shape를 사용하는 표준 `Button`, clickable `Card`로 구현한다.
- [x] 사진 추가 action은 prominent hierarchy에 맞는 기본 `FilledIconButton`을 사용하고, 분석 중 상태는 기본 token의 `CircularWavyProgressIndicator`로 표시하며 iOS에 없는 취소 action은 노출하지 않는다.
- [x] Navigation3의 단순 700ms cross-fade 대신 일반 계층 이동에는 M3 Shared Axis X를 적용한다. 앨범·클러스터 상세 진입/복귀는 M3 Expressive motion scheme과 shape morph를 사용하는 Compose container transform으로 구성하고, OverlayScene인 사진 정리 sheet는 내부 shared-transition scope에서 전환한다.
- [x] 앨범·클러스터 grid의 간격·모서리·metadata overlay를 iOS와 맞추고 사진 grid를 3열·2dp 간격의 사각 thumbnail로 구성한다.
- [x] 사진 정리와 중복 사진의 수평 결과 탐색을 Material 3 Carousel 컴포넌트로 구성한다.
- [x] 종료 조건: Phase 5의 모바일 portrait UI 상태와 callback/navigation 계약 테스트가 통과한다. 전체 분석 E2E는 이번 Phase 완료 조건에서 제외한다.

### Phase 6 — 캐릭터·미분류 검토 흐름

- [x] 미분류 cluster의 `선택` 진입 action을 `TextButton`으로 구현하고 표준 `Checkbox` semantics로 사진 선택 상태를 전환한다.
- [x] 캐릭터 상세, 이름 변경, 삭제, 선택 모드, 미분류 cluster 목록·상세, 병합·분할·새 캐릭터·추천 수락을 구현한다.
- [x] 배정 sheet의 유사도/가나다순, 미등록, 새 캐릭터 생성 동작을 구현한다.
- [x] 모든 구성원 변경을 `DetectedHead.characterId` 관계에 반영하고 캐릭터별 목록은 사진 ID 기준으로 중복 제거한다.
- [ ] 종료 조건: iOS의 분류·검토 시나리오가 동일한 결과와 toolbar 구조로 완료되며 한 사진의 여러 머리 배정도 캐릭터별 목록에 중복 표시되지 않는다.

### Phase 7 — 사진 브라우저와 원본 작업

- 구현 계획: [`phase7/README.md`](phase7/README.md)
- [x] pager, zoom, chrome, annotation, 재분석, 배정, 선택 작업을 구현한다.
- [x] 원본 삭제는 시스템 승인 흐름으로 처리하고 취소·부분 성공을 복구한다.
- [x] 종료 조건: 대형 이미지에서 OOM 없이 탐색되며 승인 취소 후 데이터가 손상되지 않는다.

### Phase 8 — 중복 사진

- [ ] PDQ 스캔, group 생성, 해상도·날짜·ID 기반 keeper 추천과 확인 삭제를 구현한다.
- [ ] 각 원본 `PhotoAsset`이 중복 후보에 한 번만 포함됨을 보장한다.
- [ ] 종료 조건: golden duplicate set의 group과 keeper가 iOS와 일치한다.

### Phase 9 — 가져오기·내보내기·초기화

- [ ] Android Storage Access Framework 공유/열기로 `.animecharacters` merge·replace를 구현한다.
- [ ] 모델 버전 불일치와 손상 archive를 원자적으로 거부한다.
- [ ] 초기화는 내부 분류·분석 DB를 비우되 원본 URI와 파일은 수정하거나 삭제하지 않는다.
- [ ] 종료 조건: iOS↔Android 양방향 archive 호환성과 초기화 복구 테스트를 통과한다.

### Phase 10 — 안정화 및 배포 준비

- [ ] Snapdragon QNN 프로파일, CPU fallback, 1,000장 지속 분석, 메모리·열·배터리·저장 공간을 측정한다.
- [ ] Android 권한 변형, 폴더블, 큰 글자, TalkBack, RTL, 다크 모드를 실기기에서 검증한다.
- [ ] Phase 10에서 최초 성능 기준선을 확정하고, 이후 출시 후보가 기준선 대비 10% 이상 회귀하거나 수치·기능 회귀가 있으면 승인하지 않는다.
- [ ] 의존성 deprecated API 검사, 모델·라이브러리 라이선스 고지, 개인정보 및 온디바이스 처리 문서를 마무리한다.

각 Phase는 별도 Codex 작업으로 실행하고, Phase 3·4·6은 필요하면 하위 작업으로 나눈다. 다음 Phase는 선행 Phase의 종료 조건과 테스트 산출물이 기본 브랜치에 반영된 뒤 시작한다.
