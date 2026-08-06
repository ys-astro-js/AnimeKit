# 프로젝트 작업 규칙

- UI나 기능을 구현·수정하기 전에 작업과 관련된 최신 Android, Jetpack Compose 공식 문서, [Material M3 (Expressive) 디자인 가이드라인](https://github.com/material-components/material-components-android), 프로젝트 SDK의 내장 API와 표준 컴포넌트를 확인한다.
- 애니메이션과 모션은 OneUI 가이드라인을 참고할 수 있다. https://developer.samsung.com/one-ui/motion/basic.html
- Android의 내장 API, 시스템 컴포넌트, 표준 스타일과 동작을 우선한다. 기존 커스텀 컴포넌트도 변경 범위 안에서 네이티브 API로 대체할 수 있는지 검토한다. 적절한 네이티브 대안이 없을 때만 커스텀 구현을 허용하고, 그 근거를 결과에 명시한다.
- 더 이상 유지보수되지 않는 Compose Material Icons(`androidx.compose.material:material-icons-*`, `Icons.*`)를 사용하지 않는다. Google Fonts에서 제공하는 최신 Material Symbols의 Android Vector Drawable(XML)을 사용한다.
- 시각적 차별화를 위해 시스템 동작, 접근성, 성능 또는 플랫폼 일관성을 훼손하지 않는다.

### 포팅 관련 유의사항

- Liquid Glass를 Android에 적용하지 않도록 주의합니다.
- iOS의 UI 구성과 구조, 패턴을 있는 그대로 복제하기보다는, M3 가이드라인에서 권장하는 구성과 패턴, 표준을 우선적으로 준수해야 합니다. iOS에서 사용되는 구조를 그대로 옮기기 위해 M3 가이드라인을 위반해서는 안 됩니다.
- Swift의 패턴을 그대로 사용하지 않습니다. Kotlin의 패턴을 준수해야 합니다.
- `plan.md` 파일을 확인하며 작업해야 합니다.
- 포팅 중 잠재적으로 문제가 발생할 수 있거나 iOS의 동작 혹은 경험과 차이가 생길 수 있는 경우, 임의 판단하여 구현하지 않고 사용자에게 질의해야 합니다.
