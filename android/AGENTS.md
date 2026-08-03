# 프로젝트 작업 규칙

- UI나 기능을 구현·수정하기 전에 작업과 관련된 최신 Android, Jetpack Compose 공식 문서, Material M3 (Expressive) 디자인 가이드라인, 프로젝트 SDK의 내장 API와 표준 컴포넌트를 확인한다.
- 애니메이션과 모션은 OneUI 가이드라인을 참고할 수 있다. https://developer.samsung.com/one-ui/motion/basic.html
- Android의 내장 API, 시스템 컴포넌트, 표준 스타일과 동작을 우선한다. 기존 커스텀 컴포넌트도 변경 범위 안에서 네이티브 API로 대체할 수 있는지 검토한다. 적절한 네이티브 대안이 없을 때만 커스텀 구현을 허용하고, 그 근거를 결과에 명시한다.
- 시각적 차별화를 위해 시스템 동작, 접근성, 성능 또는 플랫폼 일관성을 훼손하지 않는다.