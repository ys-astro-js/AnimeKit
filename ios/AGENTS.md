# 프로젝트 작업 규칙

- 이 프로젝트는 Xcode Beta를 사용한다.
- 시뮬레이터 테스트를 실행하지 않는다.
- iOS 18 다음 버전은 iOS 26임. iOS 19-25 버전은 존재하지 않음

## Xcode 빌드 실행

- 리포지토리 루트에서 iOS Simulator 대상 빌드는 다음 명령을 사용한다.
  `xcodebuild -workspace ios/AnimeKit.xcworkspace -scheme AnimeKit -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/AnimeKitDerivedData CODE_SIGNING_ALLOWED=NO build`
- 위 빌드는 CoreSimulatorService 접근이 필요하므로 첫 실행부터 `sandbox_permissions: require_escalated`로 실행한다. 샌드박스 안에서 먼저 실행해 실패를 재현한 뒤 재시도하지 않는다.
- 샌드박스 실행에서 발생한 CoreSimulator 연결 오류나 뒤따르는 `is not a workspace file` 메시지를 프로젝트 또는 코드 오류로 판단하지 않는다.
- Simulator 대상 `build`만 허용하며, 기존 규칙대로 Simulator 테스트는 실행하지 않는다.

## Apple 네이티브 구현 우선 원칙

- UI나 기능을 구현·수정하기 전에 작업과 관련된 최신 Apple 공식 문서, HIG, 프로젝트 SDK의 내장 API와 표준 컴포넌트를 확인한다. 프로젝트가 Beta SDK 또는 차기 OS를 대상으로 할 때는 해당 Xcode Beta 문서와 API도 확인한다.
- Apple의 내장 API, 시스템 컴포넌트, 표준 스타일과 동작을 우선한다. 기존 커스텀 컴포넌트도 변경 범위 안에서 네이티브 API로 대체할 수 있는지 검토한다. 적절한 네이티브 대안이 없을 때만 커스텀 구현을 허용하고, 그 근거를 결과에 명시한다.
- Liquid Glass 작업에서는 공식 가이드와 최신 SwiftUI API를 먼저 확인하고 `glassEffect`, `GlassEffectContainer`, `glassEffectID`, `glassEffectUnion`, `.buttonStyle(.glass)`, `.buttonStyle(.glassProminent)` 등 시스템 API를 우선한다.
- 여러 Liquid Glass 요소는 `GlassEffectContainer`로 구성하고, 상호작용 요소에만 `interactive()`를 적용한다. modifier 순서, 형태, 간격, transition, 접근성과 플랫폼 가용성은 Apple 지침을 따른다.
- 배포 대상이 Liquid Glass를 지원하지 않으면 실제 Glass API 사용 경계에서만 `#available`로 분기하고 시스템 material 등 네이티브 폴백을 제공한다. 하위 버전 지원을 이유로 전체 UI를 커스텀 모방 효과로 통일하지 않는다.
- 시각적 차별화를 위해 시스템 동작, 접근성, 성능 또는 플랫폼 일관성을 훼손하지 않는다. Liquid Glass는 기능적 컨트롤과 내비게이션 계층에 제한적으로 사용하고 콘텐츠 계층에는 일반적으로 표준 material을 사용한다.
