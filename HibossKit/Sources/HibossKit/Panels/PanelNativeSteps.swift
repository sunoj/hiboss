// Native Steps (catalog v4): a task's steps on a rail, each with its agent, the active step's
// live activity, retries and a runtime counted on the device. Collapses to its header row.
// Exports: PanelNativeSteps and PanelAgentBadge inside HibossKit.
// Dependencies: SwiftUI, PanelStepsModel, PanelDisplayStyle and SurfaceVisibility.

import SwiftUI

struct PanelNativeSteps: View {
    let model: PanelStepsModel
    @State private var expanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            PanelStepsBar(steps: model.steps).frame(height: 4)
            if expanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.steps) { step in PanelStepRow(step: step, last: step.id == model.steps.count - 1) }
                }
            } else if let active = model.active {
                PanelStepActivity(text: [active.title, active.activity].compactMap { $0 }.joined(separator: " · "),
                                  tone: active.retries > 0 ? .warning : .muted)
            }
            if model.startedAt != nil || model.agents.count > 1 { footer }
        }
        .panelFigure()
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: model.label).font(PanelStyle.title).lineLimit(2)
            Spacer(minLength: 8)
            Text(kitL("\(model.doneCount) of \(model.steps.count) steps"))
                .font(PanelStyle.caption).foregroundStyle(.secondary).monospacedDigit()
            Button { withAnimation(.snappy) { expanded.toggle() } } label: {
                Image(systemName: "chevron.down").rotationEffect(.degrees(expanded ? 0 : -90))
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(minWidth: 28, minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expanded ? kitL("Collapse steps") : kitL("Expand steps"))
        }
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: 10) {
            if model.startedAt != nil { PanelStepsRuntime(model: model) }
            Spacer(minLength: 8)
            HStack(spacing: -4) {
                ForEach(model.agents, id: \.self) { PanelAgentBadge(mark: PanelAgentMark($0), size: 20) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.agents.joined(separator: ", "))
        }
    }
}

/// One segment per step: only a finished step fills one, so the bar never claims a fraction of a step.
struct PanelStepsBar: View {
    let steps: [PanelStepsModel.Step]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(steps) { step in Capsule().fill(color(step.status)) }
        }
        .accessibilityHidden(true)
    }

    private func color(_ status: PanelStepsModel.Status) -> Color {
        switch status {
        case .done: return PanelTone.positive.color
        case .active: return PanelTone.active.color
        case .blocked: return PanelTone.warning.color
        case .pending: return PanelStyle.track
        }
    }
}

private struct PanelStepRow: View {
    let step: PanelStepsModel.Step
    let last: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 0) {
                node.padding(.top, 5)
                Rectangle().fill(last ? Color.clear : railColor).frame(width: 2).frame(maxHeight: .infinity)
            }
            .frame(width: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: step.title).font(PanelStyle.cell.weight(step.status == .active ? .semibold : .regular))
                    .foregroundStyle(step.status == .pending ? .secondary : .primary)
                if let activity = step.activity {
                    PanelStepActivity(text: activity, tone: step.retries > 0 ? .warning : .muted)
                }
                if let note = step.note {
                    Text(verbatim: note).font(PanelStyle.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, last ? 0 : 12)
            Spacer(minLength: 6)
            if step.retries > 0 {
                Text(verbatim: "↻ \(step.retries)").font(PanelStyle.pill).foregroundStyle(PanelTone.warning.text)
                    .padding(.top, 2)
            }
            if let agent = step.agent {
                PanelAgentBadge(mark: PanelAgentMark(agent), size: 20).opacity(step.status == .pending ? 0.5 : 1)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder private var node: some View {
        switch step.status {
        case .done: Circle().fill(PanelTone.positive.color).frame(width: 10, height: 10)
        case .active: Circle().strokeBorder(PanelTone.active.color, lineWidth: 2).frame(width: 10, height: 10)
        case .blocked: Circle().fill(PanelTone.warning.color).frame(width: 10, height: 10)
        case .pending: Circle().strokeBorder(PanelStyle.track, lineWidth: 2).frame(width: 10, height: 10)
        }
    }

    private var railColor: Color { step.status == .done ? PanelTone.positive.color.opacity(0.6) : PanelStyle.track }

    private var accessibilityText: String {
        var parts = [step.title, kitL(String.LocalizationValue(step.status.rawValue))]
        if let activity = step.activity { parts.append(activity) }
        if step.retries > 0 { parts.append(kitL("Retried \(step.retries) times")) }
        if let note = step.note { parts.append(note) }
        if let agent = step.agent { parts.append(agent) }
        return parts.joined(separator: ", ")
    }
}

/// The active step's live line; a soft sweep shows it is live, and stops under Reduce Motion.
private struct PanelStepActivity: View {
    let text: String
    let tone: PanelTone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.surfaceIsVisible) private var visible

    var body: some View {
        let label = Text(verbatim: text).font(PanelStyle.caption).foregroundStyle(tone.text).lineLimit(2)
        if reduceMotion || !visible {
            label
        } else {
            TimelineView(.animation(minimumInterval: 1 / 20)) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                label.mask {
                    LinearGradient(stops: [
                        .init(color: .black, location: 0), .init(color: .black.opacity(0.35), location: phase),
                        .init(color: .black, location: min(1, phase + 0.2)),
                    ], startPoint: .leading, endPoint: .trailing)
                }
            }
        }
    }
}

/// Runtime counted from startedAt; it ticks only while the task runs and the surface is shown.
private struct PanelStepsRuntime: View {
    let model: PanelStepsModel
    @Environment(\.surfaceIsVisible) private var visible

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1).paused(model.endedAt != nil || !visible)) { context in
            if let seconds = model.runtime(now: context.date) {
                Label {
                    Text(verbatim: Duration.seconds(Int(seconds)).formatted(
                        .units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2)))
                        .monospacedDigit()
                } icon: { Image(systemName: model.endedAt == nil ? "timer" : "checkmark.circle") }
                    .font(PanelStyle.caption).foregroundStyle(.secondary)
                    .accessibilityLabel(kitL("Runtime"))
            }
        }
    }
}

/// A runtime's initial on its colour; an unknown runtime gets an outlined neutral monogram.
struct PanelAgentBadge: View {
    let mark: PanelAgentMark
    let size: CGFloat

    var body: some View {
        Text(verbatim: mark.initial)
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(mark.tone == nil ? Color.secondary : Color.white)
            .frame(width: size, height: size)
            .background(Circle().fill(mark.tone?.color ?? Color.clear))
            .overlay(Circle().strokeBorder(mark.tone == nil ? PanelStyle.hairline : Color.clear))
            .help(mark.name)
            .accessibilityLabel(mark.name)
    }
}
