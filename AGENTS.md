# 프로젝트 작업 규칙

- 이 프로젝트는 Xcode Beta를 사용한다.
- 시뮬레이터 테스트를 실행하지 않는다.
- iOS 18 다음 버전은 iOS 26임. iOS 19-25 버전은 존재하지 않음
- 사용자의 명시적 지시가 없으면 UI에 설명 텍스트, 안내 문구, 부연 문구를 추가하지 않는다.
- SwiftUI를 사용해야 하며, 관련 표준 및 문서를 확인해야 한다. 사용자의 명시적 지시 없이 UIKit 혹은 커스텀 컴포넌트를 사용할 수 없다. 만약 불가피하게 필요한 경우, 작업을 중단하고 사용자에게 알려야 한다.

## Apple 네이티브 구현 우선 원칙

- UI 또는 기능을 구현·수정하기 전에 Apple의 최신 공식 문서, Human Interface Guidelines, 해당 프레임워크가 제공하는 내장 API와 표준 컴포넌트를 반드시 확인한다. Xcode Beta에 포함된 최신 API도 함께 확인한다.
- Apple이 제공하는 내장 API, 시스템 컴포넌트, 표준 스타일과 동작을 최우선으로 사용한다. SwiftUI의 표준 컨테이너, 컨트롤, modifier, transition, navigation, presentation API로 구현할 수 있는 기능을 임의의 커스텀 구현으로 대체하지 않는다.
- Liquid Glass 관련 작업에서는 Apple의 공식 가이드라인과 최신 SwiftUI API를 반드시 먼저 확인하고, `glassEffect`, `GlassEffectContainer`, `glassEffectID`, `glassEffectUnion`, `.buttonStyle(.glass)`, `.buttonStyle(.glassProminent)` 등 시스템 제공 API를 가능한 범위에서 적극적으로 사용한다.
- 여러 Liquid Glass 요소는 원칙적으로 `GlassEffectContainer`로 구성하고, 상호작용 요소에만 `interactive()`를 적용한다. modifier 순서, 형태, 간격, morphing transition, 접근성 및 플랫폼 가용성은 Apple 가이드라인을 따른다.
- 프로젝트의 배포 대상이 Liquid Glass API를 지원하지 않는 경우 `#available`로 분기하고 시스템 material 등 네이티브 폴백을 제공한다. 하위 버전 지원을 이유로 전체 구현을 저품질 커스텀 효과로 통일하지 않는다. 다만 모든 곳에 #available 분기를 사용하는 대신, glass 관련 이펙트를 직접 이용한한 곳에만 적용한다.
- 커스텀 blur, glass 모방 효과, 임의 제작 버튼·탭 바·내비게이션·시트·메뉴·컨트롤은 동일 목적의 적절한 Apple API가 없다는 사실을 확인한 경우에만 허용한다. 커스텀 구현이 불가피하면 그 근거와 네이티브 대안을 사용할 수 없는 이유를 작업 결과에 명시한다.
- 시각적 차별화를 위해 시스템 동작, 접근성, 성능, 일관성을 훼손하지 않는다. Apple 가이드라인이 존재하는 영역에서 독자적인 저품질 컴포넌트를 새로 만드는 것을 금지한다.
- 기존 코드에 불필요한 커스텀 컴포넌트가 있으면 그대로 확장하지 말고, 변경 범위 안에서 네이티브 API로 대체할 수 있는지 우선 검토한다.
iOS 19-25 버전은 존재하지 않음
