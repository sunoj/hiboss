// Catalog v4 components for the shared native panel renderer: Steps, Timeline, Image, Tabs and Compare.
// Exports internal PanelRenderer v4 helpers and PanelTabs inside HibossKit.
// Dependencies: SwiftUI, PanelRenderer, the v4 models and the native views in Panels/.

import SwiftUI

extension PanelRenderer {
    func renderSteps(_ element: PanelElement) -> AnyView {
        AnyView(PanelNativeSteps(model: PanelStepsModel(props: resolvedElementProps(element.props, state: store.state))))
    }

    func renderTimeline(_ element: PanelElement) -> AnyView {
        AnyView(PanelNativeTimeline(model: PanelTimelineModel(props: resolvedElementProps(element.props, state: store.state))))
    }

    func renderCompare(_ element: PanelElement) -> AnyView {
        AnyView(PanelNativeCompare(model: PanelCompareModel(props: resolvedElementProps(element.props, state: store.state))))
    }

    func renderImage(_ element: PanelElement) -> AnyView {
        let props = resolvedElementProps(element.props, state: store.state)
        return AnyView(PanelNativeImage(
            boxID: props["box"]?.string, alt: props["alt"]?.string ?? kitL("Image"),
            caption: props["caption"]?.string, fill: props["fit"]?.string == "cover"))
    }

    /// Each tab shows the child in its position; the choice stays on this device.
    func renderTabs(_ element: PanelElement) -> AnyView {
        let tabs = (element.props["tabs"]?.array ?? []).compactMap(\.object).enumerated().map { index, tab in
            PanelTab(id: index, label: tab["label"]?.string ?? tab["id"]?.string ?? "\(index + 1)",
                          child: index < element.children.count ? element.children[index] : nil)
        }
        return AnyView(PanelTabs(label: element.props["label"]?.string ?? kitL("Tabs"), tabs: tabs) { child in
            PanelRenderer(spec: spec, store: store, mode: mode, elementID: child)
        })
    }
}

struct PanelTab: Identifiable { let id: Int; let label: String; let child: String? }

struct PanelTabs<Child: View>: View {
    let label: String
    let tabs: [PanelTab]
    @ViewBuilder let child: (String) -> Child
    @State private var selected = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 3) {
                ForEach(tabs) { tab in segment(tab) }
            }
            .padding(3)
            .background(PanelStyle.track, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
            if let id = tabs.first(where: { $0.id == selected })?.child {
                child(id).id(id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A drawn segment rather than a system segmented picker, so it renders in every surface.
    private func segment(_ tab: PanelTab) -> some View {
        let isSelected = tab.id == selected
        return Button { selected = tab.id } label: {
            Text(verbatim: tab.label).font(PanelStyle.caption.weight(.semibold)).lineLimit(1)
                .foregroundStyle(isSelected ? .primary : .secondary)
                .frame(maxWidth: .infinity, minHeight: 32).contentShape(Rectangle())
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.background)
                            .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}
