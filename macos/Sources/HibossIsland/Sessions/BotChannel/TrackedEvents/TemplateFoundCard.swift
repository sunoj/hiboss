// The read side of a tracked event: What we found (the matched title prefix in bold with the rest
// of the latest title greyed, the field chips, how often it was seen, the latest example as a
// name/value list) and What it will do (the plain sentences, read in order).
// Exports TemplateFoundCard and TemplateSentencesCard.
// Dependencies: SwiftUI, HibossKit TemplateDraft, TemplateSentence, BotFlowLayout, TrackedEventsParts.

import HibossKit
import SwiftUI

struct TemplateFoundCard: View {
    /// Matching messages among the last 200; nil when unknown.
    let seen: Int?
    let draft: TemplateDraft

    private var latest: TemplateExample? { draft.previewExamples(limit: 1).first }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("What we found")).trackedEventsSectionTitle()
            titleLine
            BotFlowLayout(spacing: 5, lineSpacing: 5) {
                ForEach(draft.fields, id: \.self) { TrackedEventChip(text: $0) }
            }
            if let seen {
                Text(L("Seen \(seen) times in the last 200 messages")).font(.caption)
                    .foregroundStyle(TodayStyle.secondary)
            }
            if let latest { exampleList(latest) }
        }
        .trackedEventsCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("template-found")
    }

    private var titleLine: some View {
        let title = latest?.title ?? draft.titlePrefix
        let rest = title.hasPrefix(draft.titlePrefix) ? String(title.dropFirst(draft.titlePrefix.count)) : ""
        var prefix = AttributedString(draft.titlePrefix)
        prefix.inlinePresentationIntent = .stronglyEmphasized
        prefix.foregroundColor = TodayStyle.ink
        var tail = AttributedString(rest)
        tail.foregroundColor = TodayStyle.tertiary
        return Text(prefix + tail).font(.body).lineLimit(2)
    }

    private func exampleList(_ example: TemplateExample) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Latest example")).font(.caption.weight(.semibold)).foregroundStyle(TodayStyle.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                GridRow {
                    Text(L("title")).font(.caption.monospaced()).foregroundStyle(TodayStyle.tertiary)
                    Text(verbatim: example.title).font(.caption).lineLimit(1)
                }
                ForEach(Array(example.fields.enumerated()), id: \.offset) { _, field in
                    GridRow {
                        Text(verbatim: field.name).font(.caption.monospaced()).foregroundStyle(TodayStyle.tertiary)
                        Text(verbatim: field.value).font(.caption).lineLimit(1)
                    }
                }
            }
        }
        .padding(.top, 2)
    }
}

/// What it will do: the plain sentences, read in order.
struct TemplateSentencesCard: View {
    let sentences: [TemplateSentence]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("What it will do")).trackedEventsSectionTitle()
            ForEach(sentences) { sentence in
                Text(sentence.attributed).font(.callout).foregroundStyle(TodayStyle.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .trackedEventsCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("template-sentences")
    }
}
