// The Tracked events sheet over the bot channel: one fixed size for every screen, so moving
// between the list, a proposal and a detail never resizes the sheet. Shows Manage at the root and
// the top of the navigator's stack otherwise. Also exports TrackedEventsScreen, the shared chrome
// (title and channel, optional Back, content, a footer bar), and the sheet's frame.
// Exports TrackedEventsSheet, TrackedEventsScreen and View.trackedEventsSheetFrame.
// Dependencies: SwiftUI, HibossKit ChannelTemplatesStore, the TrackedEvents screens.

import HibossKit
import SwiftUI

struct TrackedEventsSheet: View {
    @ObservedObject var templates: ChannelTemplatesStore
    let context: TrackedEventsContext
    @StateObject private var navigator: TrackedEventsNavigator

    init(templates: ChannelTemplatesStore, context: TrackedEventsContext, request: TrackedEventsRequest,
         onClose: @escaping () -> Void) {
        self.templates = templates
        self.context = context
        _navigator = StateObject(wrappedValue: TrackedEventsNavigator(request: request, onClose: onClose))
    }

    var body: some View {
        Group {
            if let route = navigator.path.last {
                destination(route).id(navigator.path.count)
            } else {
                TrackedEventsManageView(templates: templates, context: context, navigator: navigator)
            }
        }
        .trackedEventsSheetFrame()
        .accessibilityIdentifier("tracked-events-sheet")
    }

    @ViewBuilder private func destination(_ route: TrackedEventsRoute) -> some View {
        switch route {
        case let .template(id):
            if let template = templates.template(id: id), template.status == .proposed {
                TemplateProposalView(templates: templates, mode: .proposal(template), context: context,
                                     navigator: navigator)
            } else {
                TemplateDetailView(templates: templates, templateID: id, context: context, navigator: navigator)
            }
        case let .edit(id):
            if let template = templates.template(id: id) {
                TemplateProposalView(templates: templates, mode: .edit(template), context: context,
                                     navigator: navigator)
            } else {
                TemplateDetailView(templates: templates, templateID: id, context: context, navigator: navigator)
            }
        case .shapes:
            StartFromMessageView(templates: templates, context: context, navigator: navigator)
        case let .create(shape):
            TemplateProposalView(templates: templates, mode: .create(shape), context: context, navigator: navigator)
        case .nothingRepeats:
            NothingRepeatsView(templates: templates, context: context, navigator: navigator)
        }
    }
}

/// Title and channel on top (with Back when there is somewhere to go back to), the content, then
/// a footer bar of buttons.
struct TrackedEventsScreen<Content: View, Footer: View>: View {
    let title: String
    let channel: String
    var status: ChannelTemplate.Status?
    var onBack: (() -> Void)?
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Divider()
            HStack(spacing: 10) { footer }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(minHeight: 52)
        }
        .background(TodayStyle.ground)
    }

    private var header: some View {
        HStack(spacing: 10) {
            if let onBack {
                Button(action: onBack) { Image(systemName: "chevron.left").font(.body.weight(.semibold)) }
                    .buttonStyle(.borderless)
                    .help(L("Back"))
                    .accessibilityLabel(L("Back"))
                    .accessibilityIdentifier("tracked-events-back")
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title).font(.headline).foregroundStyle(TodayStyle.ink).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: channel).font(.caption).foregroundStyle(TodayStyle.secondary).lineLimit(1)
            }
            if let status { TrackedEventStatusPill(status: status) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

extension View {
    /// The sheet's one size; fits a 900x700 window with the channel visible around it.
    func trackedEventsSheetFrame() -> some View {
        frame(width: 780, height: 600).background(TodayStyle.ground)
    }
}
