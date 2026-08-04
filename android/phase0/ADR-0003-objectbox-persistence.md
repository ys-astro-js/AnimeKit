# ADR-0003: iOS와 정렬된 ObjectBox 영속성

- 상태: 채택된 구현 계약
- 날짜: 2026-08-04
- 대체: Android Room 3 영속성 계획

## 결정

Android 내부 영속성은 Room 3 대신 ObjectBox를 사용한다. `PhotoAsset`, `DetectedHead`, `Character`, `SyncCursor`, duplicate 상태와 analysis 상태를 하나의 ObjectBox store에 저장하고, 여러 entity를 함께 변경하는 작업은 명시적인 write transaction으로 처리한다.

iOS `ObjectBoxEntities.swift`와 `ObjectBoxCharacterRepository.swift`를 의미 계약의 기준으로 삼는다. ObjectBox가 요구하는 자동 `Long` ID와 별도로 사진의 `assetIdentifier`, 머리의 UUID 같은 플랫폼 중립 식별자를 unique property로 유지한다. 머리의 미해결 그룹 식별자와 캐릭터의 앨범 식별자도 iOS entity와 동일하게 내부 관계 필드로 둔다. Android에만 필요한 MediaStore identity, content URI, 접근 origin과 availability는 사진 entity에 추가한다.

`Character.mergedEmbedding`은 iOS와 동일하게 768차원 cosine HNSW index를 사용한다. index 설정은 `neighborsPerNode=30`, `indexingSearchCount=200`, `vectorCacheHintSizeKB=16384`로 고정한다. 후보 검색 결과는 iOS와 동일하게 metrics 모델로 재정렬한다.

사진 원본과 캐릭터 분류의 관계는 ADR-0002를 따른다. ObjectBox 전환은 원본 파일 또는 URI를 이동하거나 복사하지 않으며 내부 entity 관계만 변경한다.

## 결과와 위험

- Swift와 Kotlin 구현이 같은 영속성·vector query 개념을 사용하므로 포팅 과정의 의미 차이가 줄어든다.
- HNSW는 approximate nearest-neighbor 검색이므로 같은 설정만으로 플랫폼 간 후보 순서가 항상 같다고 보장하지 않는다. golden fixture와 metrics 재정렬 테스트로 허용 범위를 검증한다.
- ObjectBox는 복합 unique key와 SQL foreign key를 직접 제공하지 않으므로 MediaStore 복합 identity와 scalar 관계 무결성을 repository transaction 진입점에서 검증한다.
- ObjectBox model JSON은 schema 이력의 일부이므로 생성 후 버전 관리한다. entity 또는 property rename은 UID를 보존한다.
- ObjectBox 5.4.0 Gradle plugin의 prepare task는 configuration cache와 호환되지 않으므로 해당 cache를 비활성화한다. parallel build는 유지하며 plugin이 호환되면 다시 활성화한다.
- 기존 Room 개발 DB migration은 제공하지 않는다. 개발 앱은 앱 데이터 삭제 또는 재설치가 필요하다.
