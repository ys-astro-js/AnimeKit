import SwiftUI
import UIKit

struct AnalysisStatusFloatingBar: View {
    let store: AppStore

    private var completedCount: Int {
        store.syncProgress.processed
            + store.syncProgress.skipped
            + store.syncProgress.failed
    }

    private var progressText: String {
        guard store.syncProgress.total > 0 else { return "준비 중" }
        return "\(completedCount)/\(store.syncProgress.total)"
    }

    var body: some View {
        NavigationLink {
            AnalysisStatusView(store: store)
        } label: {
            floatingBarLabel
        }
        .buttonStyle(.plain)
        .accessibilityLabel("사진 정리 현황")
        .accessibilityValue(progressText)
    }

    @ViewBuilder
    private var floatingBarLabel: some View {
        let content = HStack(spacing: 12) {
            CircularAnalysisProgressView(
                progress: store.syncProgress,
                isComplete: !store.isAnalyzingAssets
            )

            Text(store.isAnalyzingAssets ? "사진 정리 중" : "사진 정리 완료")
                .font(.headline)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(progressText)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)

            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .contentShape(Capsule())

        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .background(.background, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(Color.secondary.opacity(0.2), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}

private struct CircularAnalysisProgressView: View {
    let progress: AnalysisProgress
    let isComplete: Bool

    private var fraction: Double {
        min(max(progress.fraction, 0), 1)
    }

    var body: some View {
        Group {
            if isComplete {
                ZStack {
                    Circle()
                        .fill(Color.accentColor)
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
                .transition(.scale.combined(with: .opacity))
            } else {
                ZStack {
                    Circle()
                        .stroke(.secondary.opacity(0.25), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(
                            Color.accentColor,
                            style: StrokeStyle(lineWidth: 3, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.25), value: fraction)
                }
                .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 26, height: 26)
        .animation(.easeInOut(duration: 0.2), value: isComplete)
        .accessibilityHidden(true)
    }
}


