import SwiftUI

private struct AnalysisAccessoryDismissGestureModifier: ViewModifier {
    let onDismiss: () -> Void
    @GestureState private var dragOffset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(y: dragOffset)
            .opacity(1 - min(dragOffset / 120, 0.7))
            .highPriorityGesture(dismissGesture)
            .accessibilityAction(named: "닫기", onDismiss)
    }

    private var dismissGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($dragOffset) { value, offset, _ in
                let translation = value.translation
                guard translation.height > 0,
                      abs(translation.height) > abs(translation.width) else {
                    return
                }
                offset = translation.height
            }
            .onEnded { value in
                let translation = value.translation
                let predictedTranslation = value.predictedEndTranslation
                guard translation.height > 0,
                      abs(translation.height) > abs(translation.width),
                      translation.height > 44 || predictedTranslation.height > 100 else {
                    return
                }
                onDismiss()
            }
    }
}

private struct AnalysisStatusAccessoryButton: View {
    let store: AppStore
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            AnalysisStatusAccessoryLabel(store: store)
        }
        .accessibilityLabel("사진 정리 현황")
        .accessibilityValue(
            "\(statusTitle), \(AnalysisStatusAccessoryLabel.progressText(for: store))"
        )
    }

    private var statusTitle: String {
        store.analysisPhase.statusTitle(
            hasNewReviewItems:
                store.analysisLifecycleEvent.hasNewReviewItems
        )
    }
}

private struct AnalysisStatusAccessoryLabel: View {
    let store: AppStore

    var body: some View {
        HStack(spacing: 10) {
            CircularAnalysisProgressView(
                progress: store.syncProgress,
                isComplete: store.analysisPhase.isComplete,
                hasNewReviewItems:
                    store.analysisLifecycleEvent.hasNewReviewItems
            )

            AnalysisPhaseLabel(
                phase: store.analysisPhase,
                hasNewReviewItems:
                    store.analysisLifecycleEvent.hasNewReviewItems,
                font: .headline
            )

            Spacer(minLength: 6)

            Text(Self.progressText(for: store))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }

    static func progressText(for store: AppStore) -> String {
        guard store.syncProgress.total > 0 else { return "준비 중" }
        let fraction = min(max(store.syncProgress.fraction, 0), 1)
        return fraction.formatted(.percent.precision(.fractionLength(0)))
    }
}

private struct CircularAnalysisProgressView: View {
    let progress: AnalysisProgress
    let isComplete: Bool
    let hasNewReviewItems: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double {
        min(max(progress.fraction, 0), 1)
    }

    var body: some View {
        Group {
            if isComplete {
                Group {
                    if hasNewReviewItems {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.orange)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title2)
                    }
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .scale.combined(with: .opacity)
                )
            } else {
                ZStack {
                    Circle()
                        .stroke(.primary.opacity(0.25), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(
                            Color.primary,
                            style: StrokeStyle(lineWidth: 3, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(
                            reduceMotion ? nil : .easeInOut(duration: 0.25),
                            value: fraction
                        )
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .scale.combined(with: .opacity)
                )
            }
        }
        .frame(width: 22, height: 22)
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.2),
            value: isComplete
        )
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.2),
            value: hasNewReviewItems
        )
        .accessibilityHidden(true)
    }
}

private struct AnalysisStatusBarModifier: ViewModifier {
    let store: AppStore
    let isPresented: Bool
    let onOpen: () -> Void
    let onDismiss: () -> Void
    let transitionSourceID: String
    let transitionNamespace: Namespace.ID

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                if isPresented {
                    AnalysisStatusAccessoryButton(
                        store: store,
                        onOpen: onOpen
                    )
                    .buttonStyle(.glass)
                    .analysisAccessoryDismissGesture(onDismiss: onDismiss)
                    .matchedTransitionSource(
                        id: transitionSourceID,
                        in: transitionNamespace
                    )
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                }
            }
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                if isPresented {
                    AnalysisStatusAccessoryButton(
                        store: store,
                        onOpen: onOpen
                    )
                    .buttonStyle(.plain)
                    .analysisAccessoryDismissGesture(onDismiss: onDismiss)
                    .matchedTransitionSource(
                        id: transitionSourceID,
                        in: transitionNamespace
                    )
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .background(.bar)
                }
            }
        }
    }
}

extension View {
    fileprivate func analysisAccessoryDismissGesture(
        onDismiss: @escaping () -> Void
    ) -> some View {
        modifier(
            AnalysisAccessoryDismissGestureModifier(
                onDismiss: onDismiss
            )
        )
    }

    func analysisStatusBar(
        store: AppStore,
        isPresented: Bool,
        onOpen: @escaping () -> Void,
        onDismiss: @escaping () -> Void,
        transitionSourceID: String,
        transitionNamespace: Namespace.ID
    ) -> some View {
        modifier(
            AnalysisStatusBarModifier(
                store: store,
                isPresented: isPresented,
                onOpen: onOpen,
                onDismiss: onDismiss,
                transitionSourceID: transitionSourceID,
                transitionNamespace: transitionNamespace
            )
        )
    }
}
