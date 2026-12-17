// Pure display models for LineChart, BarChart and Distribution, built from resolved element props.
// Exports: PanelChartSample, PanelAxis, PanelChartModel, PanelBarRow, PanelBarsModel and
// PanelDistributionModel inside HibossKit.
// Dependencies: Foundation, PanelValue and PanelTone; no SwiftUI.

import Foundation

struct PanelChartSample: Equatable, Identifiable {
    let id: Int
    let value: Double
    /// Samples share a segment until a gap; a line never bridges a gap.
    let segment: Int
}

/// A vertical range on round numbers, labelled at two to four round values inside it.
struct PanelAxis: Equatable {
    let domain: ClosedRange<Double>
    private let step: Double

    var ticks: [Double] {
        var step = self.step
        if (domain.upperBound - domain.lowerBound) / step > 3.01 {
            step = Self.niceStep((domain.upperBound - domain.lowerBound) / 3, mantissas: [1, 2, 5, 10])
        }
        let first = (domain.lowerBound / step).rounded(.up) * step
        return stride(from: first, through: domain.upperBound + step * 1e-6, by: step).map { value in
            (value * 1e9).rounded() / 1e9
        }
    }

    /// A fixed bound is kept; a free one is rounded outwards so the data never touches the frame.
    /// Counts and sizes never go below zero, so neither does their axis; bars always start at zero.
    init(data: [Double], min fixedMin: Double? = nil, max fixedMax: Double? = nil, zeroBased: Bool = false) {
        let low = data.min() ?? 0, high = data.max() ?? 1
        let bottom = fixedMin ?? (zeroBased ? Swift.min(0, low) : low)
        let top = fixedMax ?? high
        let span = top > bottom ? top - bottom : Swift.max(abs(top) * 0.2, 1)
        let step = Self.niceStep(span / 2)
        var lower = fixedMin ?? (zeroBased && bottom == 0 ? 0 : (ceil(bottom / step - 1e-9) - 1) * step)
        if fixedMin == nil && low >= 0 { lower = Swift.max(0, lower) }
        var upper = fixedMax ?? (floor(top / step + 1e-9) + 1) * step
        if upper <= lower { upper = lower + step }
        domain = lower...upper
        self.step = step
    }

    static func niceStep(_ raw: Double, mantissas: [Double] = [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]) -> Double {
        guard raw > 0, raw.isFinite else { return 1 }
        let scale = pow(10, floor(log10(raw)))
        let mantissa = mantissas.first { $0 >= raw / scale - 1e-9 } ?? 10
        return mantissa * scale
    }
}

struct PanelChartModel: Equatable {
    enum Kind: Equatable { case line, bar }

    let kind: Kind
    let label: String?
    let unit: String?
    /// The samples drawn: the last `window` of the series when the card declares a window.
    let values: [Double?]
    let window: Int?
    let markLast: Bool
    let axis: PanelAxis

    init(kind: Kind, props: [String: PanelValue]) {
        self.kind = kind
        label = props["label"]?.string
        unit = props["unit"]?.string
        let window = props["window"]?.number.map { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
        let series = Self.series(props["values"])
        self.window = window
        values = window.map { Array(series.suffix($0)) } ?? series
        // A finished chart labels its latest value unless the card turns that off.
        markLast = props["markLast"]?.bool ?? true
        axis = PanelAxis(data: values.compactMap { $0 }, min: props["min"]?.number,
                         max: props["max"]?.number, zeroBased: kind == .bar)
    }

    /// A null, or anything that is not a finite number, is a gap: never a zero.
    static func series(_ value: PanelValue?) -> [Double?] {
        (value?.array ?? []).map { $0.number.flatMap { $0.isFinite ? $0 : nil } }
    }

    static func samples(_ values: [Double?]) -> [PanelChartSample] {
        var segment = 0
        return values.enumerated().compactMap { index, value in
            guard let value else { segment += 1; return nil }
            return PanelChartSample(id: index, value: value, segment: segment)
        }
    }

    var samples: [PanelChartSample] { Self.samples(values) }
    var sampleCount: Int { values.count { $0 != nil } }
    var gapCount: Int { values.count - sampleCount }
    var last: Double? { values.last { $0 != nil } ?? nil }
    /// Sample slots on the horizontal axis: the samples drawn fill the width; the caption says how
    /// many of the window they are.
    var span: Int { Swift.max(values.count, 1) }

    /// Each gap inside the series as the samples on either side of it: the chart bridges them with
    /// a dashed line, which claims no values. A gap at either end has nothing to bridge.
    var bridges: [(from: PanelChartSample, to: PanelChartSample)] {
        Self.bridges(samples)
    }

    static func bridges(_ samples: [PanelChartSample]) -> [(from: PanelChartSample, to: PanelChartSample)] {
        zip(samples, samples.dropFirst()).filter { $0.segment != $1.segment }.map { ($0, $1) }
    }

    /// Runs of missing samples, as index ranges.
    var gaps: [ClosedRange<Int>] {
        var runs: [ClosedRange<Int>] = []
        for (index, value) in values.enumerated() where value == nil {
            if let last = runs.last, last.upperBound == index - 1 {
                runs[runs.count - 1] = last.lowerBound...index
            } else {
                runs.append(index...index)
            }
        }
        return runs
    }

    /// What the chart says about its data: how many samples, of how many, and how many gaps.
    var countText: String {
        let count = window.map { kitL("\(sampleCount) of \($0) samples") } ?? kitL("Samples: \(sampleCount)")
        return gapCount == 0 ? count : kitL("\(count) · gaps: \(gapCount)")
    }

    var emptyText: String {
        if let window { return kitL("Collecting · \(sampleCount) of \(window) samples") }
        return values.isEmpty ? kitL("No samples yet") : kitL("No samples yet · gaps: \(gapCount)")
    }
}

struct PanelBarRow: Equatable, Identifiable {
    let id: Int
    let label: String
    /// nil when the value is missing, or not positive on a log scale: drawn as a gap.
    let value: Double?
    /// Bar length as a share of the track, 0...1.
    let fraction: Double
    let tone: PanelTone
}

/// A BarChart with named categories (catalog v3): bars drawn on a linear or log scale, and a
/// threshold that paints the bars past it.
struct PanelBarsModel: Equatable {
    let label: String
    let unit: String?
    let horizontal: Bool
    let isLog: Bool
    let rows: [PanelBarRow]
    let footnote: String?

    init(props: [String: PanelValue]) {
        label = props["label"]?.string ?? kitL("Chart")
        unit = props["unit"]?.string
        horizontal = props["orientation"]?.string == "horizontal"
        isLog = props["scale"]?.string == "log"
        let names = (props["categories"]?.array ?? []).map { $0.formattedText }
        let values = PanelChartModel.series(props["values"])
        let count = Swift.min(names.count, values.count)
        let threshold = Threshold(props["threshold"]?.object)
        let log = isLog
        let shown = values.prefix(count).map { value in value.flatMap { !log || $0 > 0 ? $0 : nil } }
        let scale = Scale(values: shown.compactMap { $0 }, isLog: isLog)
        rows = (0..<count).map { index in
            let value = shown[index]
            return PanelBarRow(id: index, label: names[index], value: value,
                               fraction: value.map(scale.fraction) ?? 0,
                               tone: value.flatMap(threshold.tone) ?? .active)
        }
        var notes = [unit, isLog ? kitL("log scale") : nil, threshold.text].compactMap { $0 }
        if names.count != values.count {
            notes.append(kitL("\(count) of \(Swift.max(names.count, values.count)) bars labelled"))
        }
        footnote = notes.isEmpty ? nil : notes.joined(separator: " · ")
    }

    private struct Scale {
        let low: Double, high: Double, isLog: Bool

        init(values: [Double], isLog: Bool) {
            self.isLog = isLog
            let largest = Swift.max(values.max() ?? 1, isLog ? 10 : 0)
            high = largest > 0 ? largest * (isLog ? 1.25 : 1) : 1
            low = isLog ? Swift.min(1, (values.min() ?? 1) / 2) : 0
        }

        func fraction(_ value: Double) -> Double {
            let raw = isLog ? Foundation.log(value / low) / Foundation.log(high / low) : Swift.max(0, value) / high
            return value > 0 ? Swift.min(1, Swift.max(0.03, raw)) : 0
        }
    }

    private struct Threshold {
        let below: Double?, above: Double?, tone: PanelTone

        init(_ object: [String: PanelValue]?) {
            below = object?["below"]?.number
            above = object?["above"]?.number
            tone = PanelTone(object?["tone"]?.string, fallback: .warning)
        }

        func tone(_ value: Double) -> PanelTone? {
            if let below, value < below { return tone }
            if let above, value > above { return tone }
            return nil
        }

        var text: String? {
            if let below { return kitL("highlighted below \(below.formatted())") }
            if let above { return kitL("highlighted above \(above.formatted())") }
            return nil
        }
    }
}

/// Counts that add up to a whole (catalog v3 `Distribution`): one bar, a legend, and as the hero
/// either the headline segments "N of total" or the total itself.
struct PanelDistributionModel: Equatable {
    struct Segment: Equatable, Identifiable {
        let id: String
        let label: String
        let tone: PanelTone
        let value: Double
    }

    let label: String
    let of: String?
    let segments: [Segment]
    let headline: Double?

    var total: Double { segments.reduce(0) { $0 + $1.value } }

    init(props: [String: PanelValue]) {
        label = props["label"]?.string ?? kitL("Distribution")
        of = props["of"]?.string
        let values = props["values"]?.object ?? [:]
        segments = (props["segments"]?.array ?? []).compactMap(\.object).compactMap { segment in
            guard let id = segment["id"]?.string else { return nil }
            // A missing id counts as zero; a negative or non-number value is not a count.
            let value = values[id]?.number.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0
            return Segment(id: id, label: segment["label"]?.string ?? id,
                           tone: PanelTone(segment["tone"]?.string, fallback: .muted), value: value)
        }
        let ids = Set((props["headline"]?.array ?? []).compactMap(\.string))
        let picked = segments.filter { ids.contains($0.id) }
        headline = picked.isEmpty ? nil : picked.reduce(0) { $0 + $1.value }
    }

    var heroText: String { (headline ?? total).formatted() }

    var heroCaption: String {
        guard headline != nil else { return of ?? label }
        if let of { return kitL("of \(total.formatted()) \(of)") }
        return kitL("of \(total.formatted())")
    }

    var accessibilityText: String {
        segments.map { "\($0.value.formatted()) \($0.label)" }.formatted(.list(type: .and, width: .narrow))
    }
}
