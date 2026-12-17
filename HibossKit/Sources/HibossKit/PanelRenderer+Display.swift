// Display components and preview labels for the shared native panel renderer.
// Exports internal PanelRenderer display helpers; interactive controls stay in PanelRenderer.
// Dependencies: SwiftUI, PanelValue, the display models and native views in Panels/, semantic colours.

import SwiftUI

extension PanelRenderer {
    func renderMetric(_ element: PanelElement) -> AnyView {
        let props = resolvedElementProps(element.props, state: store.state)
        let value = props["value"].map { $0 == .null ? "—" : $0.formattedText } ?? "—"
        return AnyView(PanelMetricCard(
            label: props["label"]?.string ?? kitL("Metric"), value: value.isEmpty ? "—" : value,
            unit: props["unit"]?.string, trend: PanelChartModel.series(props["trend"]),
            note: props["note"].flatMap { $0 == .null ? nil : $0.formattedText },
            tone: PanelTone(props["tone"]?.string, fallback: .active)))
    }

    func renderDistribution(_ element: PanelElement) -> AnyView {
        let props = resolvedElementProps(element.props, state: store.state)
        return AnyView(PanelNativeDistribution(model: PanelDistributionModel(props: props)))
    }

    func renderProgress(_ element: PanelElement) -> AnyView {
        let label = element.props["label"]?.string ?? kitL("Progress")
        guard let progress = PanelDashboardProgress(element: element, state: store.state) else {
            return AnyView(LabeledContent { Text(verbatim: "—") } label: { Text(verbatim: label) })
        }
        return AnyView(ProgressView(value: progress.fraction) { Text(verbatim: label) }
            .accessibilityValue(progress.fraction.formatted(.percent)))
    }

    func renderStatus(_ element: PanelElement) -> AnyView {
        let label = element.props["label"]?.string ?? kitL("Status")
        let message = element.props["message"]?.string
        let status = element.props["status"]?.string ?? "pending"
        return AnyView(HStack(alignment: .top, spacing: 8) {
            Circle().fill(statusColor(status)).frame(width: 9, height: 9).padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: label).font(.headline)
                if let message { Text(verbatim: message).foregroundStyle(.secondary) }
            }
        }.accessibilityElement(children: .combine).accessibilityLabel(kitL("\(label): \(message ?? status)")))
    }

    func renderTable(_ element: PanelElement) -> AnyView {
        let props = resolvedElementProps(element.props, state: store.state)
        return AnyView(PanelNativeTable(model: PanelTableModel(props: props)))
    }

    func renderChart(_ element: PanelElement) -> AnyView {
        let props = resolvedElementProps(element.props, state: store.state)
        if element.type == "BarChart", props["categories"] != nil {
            return AnyView(PanelNativeBars(model: PanelBarsModel(props: props)))
        }
        let kind: PanelChartModel.Kind = element.type == "BarChart" ? .bar : .line
        return AnyView(PanelNativeChart(model: PanelChartModel(kind: kind, props: props)))
    }

    func renderPreviewControl(_ element: PanelElement) -> AnyView {
        let label = element.props["label"]?.string ?? element.type
        return AnyView(Label(label, systemImage: "rectangle.and.pencil.and.ellipsis")
            .font(.caption).foregroundStyle(.secondary))
    }

    func valueText(_ value: PanelValue?) -> String {
        guard let value else { return "—" }
        if let path = value.object?["$state"]?.string {
            return panelValue(at: path, in: store.state)?.formattedText ?? "—"
        }
        return value.formattedText.isEmpty ? "—" : value.formattedText
    }

    func toneColor(_ tone: String?) -> Color {
        switch tone {
        case "positive": return .green
        case "warning": return .orange
        case "danger": return .red
        case "muted": return .secondary
        default: return .primary
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "success": return .green
        case "warning": return .orange
        case "error": return .red
        case "active": return .blue
        default: return .secondary
        }
    }
}
