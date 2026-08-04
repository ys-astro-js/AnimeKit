# ADR-0001: Samsung Gallery용 MediaStore 관리 사본

- 상태: 폐기됨 — ADR-0002로 대체
- 날짜: 2026-08-03

2026-08-04에 Android 사진 앱 연동을 범위에서 제외하고 앱 내부 분류로 전환하면서 이 결정은 폐기되었다. 아래 내용은 이전 결정의 기록이며 활성 구현 계약이 아니다.

## 결정

캐릭터 앨범은 비공개 Samsung API가 아니라 앱이 소유한 MediaStore 이미지 사본으로 표현한다. 경로는 `Pictures/AnimeKit/<정규화된 캐릭터명>`이며 Android 10 이상에서 `DISPLAY_NAME`, `RELATIVE_PATH`, `IS_PENDING`을 사용해 게시한다. 이름 변경은 앱 소유 URI의 `RELATIVE_PATH`와 필요 시 `DISPLAY_NAME`을 갱신하고, 구성원 제거·초기화는 해당 관리 사본만 삭제한다. 원본 URI는 이 흐름에서 수정하거나 삭제하지 않는다.

Android 공식 문서는 MediaStore 생성 시 `DATA` 대신 `DISPLAY_NAME`과 `RELATIVE_PATH`를 사용하고, `update()`로 경로와 이름을 이동할 수 있다고 명시한다. [공유 미디어 저장소](https://developer.android.com/training/data-storage/shared/media)

## 결과와 위험

- 같은 원본이 여러 캐릭터에 속하면 캐릭터별 사본이 생겨 저장 공간을 추가로 사용한다.
- Gallery의 폴더 표시 지연이나 제조사별 인덱싱 차이는 앱 DB의 분류 성공과 별도 동기화 상태로 취급한다.
- Phase 4 구현은 분류 저장 성공과 Gallery 사본 동기화 성공을 별도 상태로 노출해야 한다.
