import SwiftUI
import AppKit

private struct VibrancyBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct FloatingStatsView: View {
    @ObservedObject var monitor: TypingMonitorService
    @AppStorage("trailFontSize") private var trailFontSize: TrailFontSize = .small

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 24) {
                barMetric(value: monitor.formattedEffectiveWPM, label: "WPM")
                barMetric(value: monitor.formattedRawWPM, label: "Raw")
                barMetric(value: monitor.formattedAccuracy, label: "Acc")
                barMetric(value: monitor.formattedConsistency, label: "Con")
                Spacer()
            }
            characterTrailView
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .frame(minWidth: 360)
        .background(VibrancyBackground().ignoresSafeArea())
    }

    private func barMetric(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
            Text(label)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.tertiary)
        }
    }

    private var characterTrailView: some View {
        Text(monitor.characterTrailText.isEmpty ? "—" : monitor.characterTrailText)
            .font(.system(size: trailFontSize.pointSize, weight: .semibold, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.head)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
            .minimumScaleFactor(0.85)
    }
}
