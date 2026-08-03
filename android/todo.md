# 단계별 구현 계획

### Phase 0 — 기술 검증 및 계약 고정

- [ ] 세 ONNX 모델의 해시, 입출력 이름·shape·dtype과 iOS golden fixture를 고정한다.
- [ ] custom ORT/QNN AAR을 만들고 대표 Snapdragon 실기기에서 detector·feature의 QNN GPU 할당을 확인한다.
- [ ] CPU 대비 임베딩 cosine `≥ 0.999`, golden 이미지의 검출 수·threshold 판정·클러스터 결과 동일성을 통과시킨다.
- [ ] MediaStore 관리 사본을 생성해 Samsung Gallery 앨범 노출, 이름 변경, 삭제, 스캔 갱신을 Samsung Remote Test Lab과 실기기에서 확인한다. [Samsung Remote Test Lab](https://developer.samsung.com/remotetestlab/doc/about-remote-test-lab)
- [ ] ONNX detector의 AGPL 가능성과 CCIP OpenRAIL, PDQ BSD 배포 조건을 검토한다.
- [ ] 산출물: 모델 계약서, QNN 빌드 lock, Gallery 호환성 ADR, 성능 기준선, 라이선스 배포 판정.
- [ ] 종료 조건: GPU 및 Galaxy Gallery 검증이 모두 성공해야 다음 단계로 진행한다. 실패 시 CPU-only나 모델 변환으로 임의 진행하지 않고 별도 설계 결정을 연다.

### Phase 1 — Android 기반 구조

- [ ] 모듈, 버전 카탈로그, AppContainer, Navigation 3 route, Expressive theme와 디자인 시스템을 구성한다.
- [ ] deprecated API를 경고가 아닌 빌드 실패 대상으로 검사하고 lint·unit·APK 빌드를 CI 기준선으로 만든다.
- [ ] iOS 화면 계층을 빈 route와 toolbar shell로 재현한다.
- [ ] 종료 조건: 모든 route의 복원·뒤로 가기·딥 상태 복구가 되고 전체 빌드와 lint가 통과한다.

### Phase 2 — 데이터 및 사진 접근

- [ ] Room3 schema, DAO, repository, 트랜잭션, schema export와 migration 테스트를 구현한다.
- [ ] API 수준별 사진 권한, 선택 접근, Photo Picker, MediaStore cursor와 ContentObserver를 구현한다.
- [ ] Coil 기반 thumbnail 로딩과 원본 URI 유실·권한 취소 처리를 추가한다.
- [ ] 종료 조건: 전체·부분·거부·Picker-only 상태에서 재시작 후 동일한 라이브러리 상태가 복원된다.

### Phase 3 — ML 및 알고리즘 포팅

- [ ] 전처리, YOLO 후처리/NMS, CCIP 임베딩·metrics, OPTICS Xi, medoid/mergeCCIP를 포팅한다.
- [ ] PDQ JNI와 중복 판정을 추가한다.
- [ ] 백엔드 선택과 진단 상태를 구현하되 NPU/HTP는 TODO 문서만 둔다.
- [ ] 종료 조건: iOS golden fixture와 CPU/QNN 결과가 Phase 0 허용 오차를 통과한다.

### Phase 4 — 분석 파이프라인과 Gallery 동기화

- [ ] 사진 단위 트랜잭션, 분석 진행 상태, 실패 재시도, ContentObserver·앱 재개·주기 작업 enqueue를 구현한다.
- [ ] 고유 long-running WorkManager 작업과 진행·취소 알림, process death 체크포인트 재개를 구현한다.
- [ ] Gallery outbox와 관리 사본 생성·이동·삭제·분석 제외 규칙을 결합한다.
- [ ] 종료 조건: 중단·재부팅·권한 변경·저장 공간 오류 뒤에도 중복 분석이나 사본 루프 없이 재개된다.

### Phase 5 — Albums 및 상태 UI

- [ ] 권한, 초기 로딩, 오류, 캐릭터 grid, 검토 행, 분석 상태 toolbar와 status/settings sheet를 구현한다.
- [ ] compact·expanded 레이아웃과 dynamic color, dark mode를 검증한다.
- [ ] 종료 조건: 최초 실행부터 사진 추가, 분석 완료, 캐릭터 목록 표시까지 end-to-end로 동작한다.

### Phase 6 — 캐릭터·미분류 검토 흐름

- [ ] 캐릭터 상세, 이름 변경, 삭제, 선택 모드, 미분류 cluster 목록·상세, 병합·분할·새 캐릭터·추천 수락을 구현한다.
- [ ] 배정 sheet의 유사도/가나다순, 미등록, 새 캐릭터 생성 동작을 구현한다.
- [ ] 모든 구성원 변경을 Gallery outbox와 연결한다.
- [ ] 종료 조건: iOS의 분류·검토 시나리오가 동일한 결과와 toolbar 구조로 완료된다.

### Phase 7 — 사진 브라우저와 원본 작업

- [ ] pager, zoom, chrome, annotation, 재분석, 배정, 선택 작업을 구현한다.
- [ ] 원본 삭제는 시스템 승인 흐름으로 처리하고 취소·부분 성공을 복구한다.
- [ ] 종료 조건: 대형 이미지에서 OOM 없이 탐색되며 승인 취소 후 데이터가 손상되지 않는다.

### Phase 8 — 중복 사진

- [ ] PDQ 스캔, group 생성, 해상도·날짜·ID 기반 keeper 추천과 확인 삭제를 구현한다.
- [ ] 관리 사본이 후보에 포함되지 않음을 보장한다.
- [ ] 종료 조건: golden duplicate set의 group과 keeper가 iOS와 일치한다.

### Phase 9 — 가져오기·내보내기·초기화

- [ ] Android Storage Access Framework 공유/열기로 `.animecharacters` merge·replace를 구현한다.
- [ ] 모델 버전 불일치와 손상 archive를 원자적으로 거부한다.
- [ ] 초기화는 관리 사본을 제거한 뒤 DB를 비우며 원본은 보존한다. 중간 실패 시 재개 가능한 cleanup 상태를 유지한다.
- [ ] 종료 조건: iOS↔Android 양방향 archive 호환성과 초기화 복구 테스트를 통과한다.

### Phase 10 — 안정화 및 배포 준비

- [ ] Snapdragon QNN 프로파일, CPU fallback, 1,000장 지속 분석, 메모리·열·배터리·저장 공간을 측정한다.
- [ ] Samsung Gallery, Android 권한 변형, 폴더블, 큰 글자, TalkBack, RTL, 다크 모드를 실기기에서 검증한다.
- [ ] Phase 0 warm throughput 대비 10% 이상 회귀하거나 수치·기능 회귀가 있으면 출시 후보로 승인하지 않는다.
- [ ] 의존성 deprecated API 검사, 모델·라이브러리 라이선스 고지, 개인정보 및 온디바이스 처리 문서를 마무리한다.

각 Phase는 별도 Codex 작업으로 실행하고, Phase 3·4·6은 필요하면 하위 작업으로 나눈다. 다음 Phase는 선행 Phase의 종료 조건과 테스트 산출물이 기본 브랜치에 반영된 뒤 시작한다.