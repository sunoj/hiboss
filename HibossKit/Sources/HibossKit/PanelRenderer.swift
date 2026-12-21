// Shared native renderer for interactive panels and the chart display seam.
// Exports: PanelRenderer and PanelRenderMode.
// Dependencies: SwiftUI, shared panel contracts, PanelStore, PanelNativeTable and PanelNativeChart.

import SwiftUI

public enum PanelRenderMode: Sendable {
    case interactive
    case preview
}

@MainActor
public struct PanelRenderer: View {
    let spec: PanelSpec
    @ObservedObject var store: PanelStore
    let mode: PanelRenderMode
    private let elementID: String
    #if os(iOS)
    @Environment(\.nativeSubmissionPending) private var submissionPending
    #endif

    public init(
        spec: PanelSpec, store: PanelStore, mode: PanelRenderMode = .interactive,
        elementID: String? = nil
    ) {
        self.spec = spec
        self.store = store
        self.mode = mode
        self.elementID = elementID ?? spec.root
    }

    public var body: some View { render(elementID) }

    private func render(_ id: String) -> AnyView {
        guard let element = spec.elements[id] else { return AnyView(EmptyView()) }
        switch element.type {
        case "Stack": return renderStack(element)
        case "Grid": return renderGrid(element)
        case "Section": return renderSection(element)
        case "Text": return renderText(element)
        case "TextInput": return renderTextInput(element)
        case "TextArea": return renderTextArea(element)
        case "Select": return renderSelect(element)
        case "MultiSelect": return renderMultiSelect(element)
        case "RankedChoice": return renderRankedChoice(element)
        case "ItemReview": return renderItemReview(element)
        case "NumberInput": return renderNumberInput(element)
        case "Toggle": return renderToggle(element)
        case "Slider": return renderSlider(element)
        case "Button": return renderButton(element)
        case "Metric": return renderMetric(element)
        case "Progress": return renderProgress(element)
        case "Status": return renderStatus(element)
        case "Table": return renderTable(element)
        case "LineChart", "BarChart": return renderChart(element)
        case "Distribution": return renderDistribution(element)
        case "Steps": return renderSteps(element)
        case "Timeline": return renderTimeline(element)
        case "Image": return renderImage(element)
        case "Tabs": return renderTabs(element)
        case "Compare": return renderCompare(element)
        default:
            return AnyView(Text(kitL("Unsupported component: \(element.type)")).foregroundStyle(.secondary))
        }
    }

    private func renderStack(_ element: PanelElement) -> AnyView {
        let spacing = element.props["gap"]?.number.map { CGFloat($0) } ?? 14
        if element.props["direction"]?.string == "horizontal" {
            return AnyView(HStack(alignment: .center, spacing: spacing) { children(of: element) })
        }
        return AnyView(VStack(alignment: .leading, spacing: spacing) { children(of: element) })
    }

    private func renderGrid(_ element: PanelElement) -> AnyView {
        let columns = max(1, Int(element.props["columns"]?.number ?? 1))
        let gap = element.props["gap"]?.number.map { CGFloat($0) } ?? 12
        if !element.children.isEmpty,
           element.children.allSatisfy({ spec.elements[$0]?.type == "Metric" }) {
            return AnyView(PanelMetricLayout(columns: columns, gap: gap) { children(of: element) })
        }
        return AnyView(
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: columns),
                alignment: .leading, spacing: gap
            ) { children(of: element) })
    }

    private func renderSection(_ element: PanelElement) -> AnyView {
        let label = element.props["label"]?.string ?? kitL("Section")
        let description = element.props["description"]?.string
        return AnyView(VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: label).font(.headline)
            if let description { Text(verbatim: description).font(.callout).foregroundStyle(.secondary) }
            children(of: element)
        })
    }

    private func renderText(_ element: PanelElement) -> AnyView {
        let value = valueText(element.props["text"])
        return AnyView(Text(verbatim: value).foregroundStyle(toneColor(element.props["tone"]?.string)))
    }

    private func renderTextInput(_ element: PanelElement) -> AnyView {
        guard mode == .interactive else { return renderPreviewControl(element) }
        let label = element.props["label"]?.string ?? kitL("Text")
        let placeholder = element.props["placeholder"]?.string ?? ""
        let path = bindingPath(element)
        let binding = Binding(
            get: { panelValue(at: path, in: store.state)?.string ?? "" },
            set: { store.setString($0, at: path) })
        return AnyView(VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: label).font(.headline)
            TextField(placeholder, text: binding).textFieldStyle(.roundedBorder).modifier(DisabledFieldText())
                .accessibilityLabel(label)
        }.accessibilityLabel(label))
    }

    private func renderTextArea(_ element: PanelElement) -> AnyView {
        guard mode == .interactive else { return renderPreviewControl(element) }
        let label = element.props["label"]?.string ?? kitL("Details")
        let placeholder = element.props["placeholder"]?.string
        let rows = max(3, Int(element.props["rows"]?.number ?? 4))
        let path = bindingPath(element)
        let binding = Binding(
            get: { panelValue(at: path, in: store.state)?.string ?? "" },
            set: { store.setString($0, at: path) })
        return AnyView(VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: label).font(.headline)
            TextEditor(text: binding).modifier(DisabledFieldText())
                .frame(minHeight: CGFloat(rows * 24))
                .overlay(alignment: .topLeading) {
                    if let placeholder, binding.wrappedValue.isEmpty {
                            Text(verbatim: placeholder).foregroundStyle(.secondary).padding(6)
                                .allowsHitTesting(false)
                    }
                }
        }.accessibilityElement(children: .contain).accessibilityLabel(label))
    }

    @ViewBuilder
    private func children(of element: PanelElement) -> some View {
        ForEach(element.children, id: \.self) { id in
            PanelRenderer(spec: spec, store: store, mode: mode, elementID: id)
        }
    }

    private func renderSelect(_ element: PanelElement) -> AnyView {
        guard mode == .interactive else { return renderPreviewControl(element) }
        let path = bindingPath(element)
        let current = panelValue(at: path, in: store.state)?.string
        return AnyView(PanelChoiceList(
            label: element.props["label"]?.string ?? kitL("Select"), path: path,
            hint: current == nil || current == "" ? element.props["placeholder"]?.string : nil,
            options: panelOptions(element), style: .single,
            isSelected: { $0 == current },
            select: { id in id == current ? store.removeValue(at: path) : store.setString(id, at: path) }))
    }

    private func renderMultiSelect(_ element: PanelElement) -> AnyView {
        guard mode == .interactive else { return renderPreviewControl(element) }
        let options = panelOptions(element)
        let optionIDs = Set(options.map(\.id))
        let path = bindingPath(element)
        let selection = selectedOptionIDs(at: path, allowed: optionIDs)
        return AnyView(PanelChoiceList(
            label: element.props["label"]?.string ?? kitL("Select options"), path: path, hint: nil,
            options: options, style: .multiple,
            isSelected: { selection.contains($0) },
            select: { id in updateOption(id, selected: !selection.contains(id), at: path, allowed: optionIDs) }))
    }

    private func renderRankedChoice(_ element: PanelElement) -> AnyView {
        guard mode == .interactive else { return renderPreviewControl(element) }
        return AnyView(PanelRankedChoice(
            label: element.props["label"]?.string ?? kitL("Order"), options: panelOptions(element),
            topK: element.props["topK"]?.number.map { Int($0) }, value: store.binding(for: bindingPath(element))))
    }

    private func renderItemReview(_ element: PanelElement) -> AnyView {
        guard mode == .interactive else { return renderPreviewControl(element) }
        let items = element.props["items"]?.array?.compactMap { value -> PanelOption? in
            guard let object = value.object, let id = object["id"]?.string, let label = object["label"]?.string
            else { return nil }
            return PanelOption(id: id, label: label, description: object["description"]?.string)
        } ?? []
        return AnyView(PanelItemReview(
            label: element.props["label"]?.string ?? kitL("Review"), items: items,
            verdicts: reviewVerdicts(element), value: store.binding(for: bindingPath(element))))
    }

    private func renderNumberInput(_ element: PanelElement) -> AnyView {
        guard mode == .interactive else { return renderPreviewControl(element) }
        let label = element.props["label"]?.string ?? kitL("Number")
        let path = element.props["value"]?.object?["$bindState"]?.string ?? ""
        return AnyView(PanelNumberInput(label: label, path: path, store: store))
    }

    private func renderSlider(_ element: PanelElement) -> AnyView {
        guard mode == .interactive else { return renderPreviewControl(element) }
        let label = element.props["label"]?.string ?? kitL("Value")
        let minimum = element.props["min"]?.number ?? 0
        let maximum = element.props["max"]?.number ?? 1
        let step = element.props["step"]?.number
        let path = bindingPath(element)
        let value = Binding(
            get: { panelValue(at: path, in: store.state)?.number ?? minimum },
            set: { store.setNumber($0, at: path) })
        return AnyView(GroupBox(label) {
            Text(verbatim: PanelValue.number(value.wrappedValue).formattedText).monospacedDigit()
            if let step {
                Slider(value: value, in: minimum...maximum, step: step)
            } else {
                Slider(value: value, in: minimum...maximum)
            }
        }.accessibilityValue(PanelValue.number(value.wrappedValue).formattedText))
    }

    private func renderToggle(_ element: PanelElement) -> AnyView {
        guard mode == .interactive else { return renderPreviewControl(element) }
        let label = element.props["label"]?.string ?? kitL("Toggle")
        let path = element.props["value"]?.object?["$bindState"]?.string ?? ""
        let description = element.props["description"]?.string
        return AnyView(
            Toggle(isOn: Binding(
                get: { panelValue(at: path, in: store.state)?.bool ?? false },
                set: { store.setBool($0, at: path) })
            ) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: label)
                    if let description { Text(verbatim: description).font(.callout).foregroundStyle(.secondary) }
                }
            })
    }

    private func renderButton(_ element: PanelElement) -> AnyView {
        guard mode == .interactive else { return renderPreviewControl(element) }
        let label = element.props["label"]?.string ?? kitL("Submit")
        #if os(iOS)
        let button = Button { store.perform(element.on?["press"]) } label: {
            HStack {
                Text(verbatim: label)
                if submissionPending && element.on?["press"]?.action == "submitRequest" {
                    NativeDelayedProgress()
                }
            }.frame(minHeight: 44)
        }
            return AnyView(
                button.modifier(ProminentActionModifier(labelColor: Color(uiColor: .systemBackground))))
        #else
        let button = Button(label) { store.perform(element.on?["press"]) }
        return AnyView(button.buttonStyle(.borderedProminent))
        #endif
    }

    private func bindingPath(_ element: PanelElement) -> String {
        element.props["value"]?.object?["$bindState"]?.string ?? ""
    }

    private func selectedOptionIDs(at path: String, allowed: Set<String>) -> Set<String> {
        Set(
            panelValue(at: path, in: store.state)?.array?.compactMap(\.string).filter { allowed.contains($0) }
                ?? [])
    }

    private func updateOption(_ id: String, selected: Bool, at path: String, allowed: Set<String>) {
        var selectedIDs = selectedOptionIDs(at: path, allowed: allowed)
        if selected { selectedIDs.insert(id) } else { selectedIDs.remove(id) }
        store.setStrings(selectedIDs.sorted(), at: path)
    }
}
