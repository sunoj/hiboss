// Session workspace: thread and project-scoped inspector, arranged like Today.
// Exports: SessionView; compact windows retain the inspector in a native sheet; integration
// sessions open BotChannelScreen instead. The session's own cards lead the inspector when it is
// shown, else sit in a fixed band above the conversation; a session without cards shows none.
// Dependencies: SwiftUI, HibossKit, SessionThreadView, SessionContext, SessionCardsPlacement,
// and BoxBrowserStore.

import HibossKit
import SwiftUI

struct SessionView: View {
    let context: SessionContext
    @ObservedObject var flow: OptionFlowStore
    @ObservedObject var reply: AttentionReplyState
    @ObservedObject var panels: PanelsModel
    @ObservedObject var box: BoxBrowserStore
    @ObservedObject var media: BoxBrowserMedia
    var isPreview = false
    let onChoose: (String, MessageID) async -> ReplyFeedback?
    let onBox: (String) -> Void
    let onSession: (String) -> Void
    @State private var showsInspector = false
    @State private var cardVisits = SessionCardsVisits()
    let identityGeneration: Int
    @Environment(\.agentAvatars) private var agents

    var body: some View {
        if isBotChannel {
            BotChannelScreen(context: context, flow: flow, api: isPreview ? nil : flow.recordChartAPI)
                .id(context.id)
                .task {
                    guard !isPreview else { return }
                    if flow.historyState == .idle { await flow.refreshHistory() }
                }
                .accessibilityIdentifier("session.workspace")
                .columnTitlebarBackdrop()
        } else {
            workspace
        }
    }

    /// Integration (webhook bot) sessions get the bot-channel screen: no composer, threads or inspector.
    private var isBotChannel: Bool {
        let messages = context.snapshot.messages(for: .session(context.id))
        let agent = context.facts?.agentName ?? context.summary?.agentName ?? messages.first?.agentName
        return BotChannelRoute.isIntegration(agentName: agent, messages: messages) { name in
            agents?.isIntegration(name: name) == true
        }
    }

    private var workspace: some View {
        GeometryReader { geometry in
            let cards = cardVisits.model(sessionID: context.id, panels: panels)
            if geometry.size.width >= 760 {
                HSplitView {
                    thread(cards: nil).frame(minWidth: 360, maxWidth: .infinity)
                    inspector(cards: cards).frame(minWidth: 280, idealWidth: 320, maxWidth: 400)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                thread(cards: SessionCardsPlacement(model: cards, place: .strip(
                    cardsPerPage: geometry.size.width >= 520 ? 2 : 1, compact: geometry.size.height < 520)))
                .toolbar {
                    Button(L("Session details"), systemImage: "sidebar.right") { showsInspector = true }
                }
            }
        }
        .sheet(isPresented: $showsInspector) {
            VStack(spacing: 0) {
                HStack { Spacer(); Button(L("Done")) { showsInspector = false } }.padding(12)
                inspector(cards: nil)
            }.frame(minWidth: 320, idealWidth: 400, minHeight: 400)
        }
        .task {
            guard !isPreview else { return }
            if flow.historyState == .idle { await flow.refreshHistory() }
            await panels.loadIfNeeded()
        }
        .background(TodayStyle.ground)
        .accessibilityIdentifier("session.workspace")
    }

    /// The strip, when given, is pinned above the conversation, outside its scroll view.
    private func thread(cards strip: SessionCardsPlacement?) -> some View {
        VStack(spacing: 0) {
            strip
            SessionThreadView(context: context, flow: flow, reply: reply,
                connection: isPreview ? .connected : flow.connectionState, onChoose: onChoose)
            SessionComposer(context: context, reply: reply,
                commands: isPreview ? nil : flow.sessionCommandsService,
                onCommandSent: { flow.refreshHistoryInBackground(debounced: false) }, onChoose: onChoose)
                .id("\(context.id)-\(identityGeneration)")
        }
        .columnTitlebarBackdrop()
    }

    /// Narrow windows show the cards in the strip, so the inspector sheet leaves them out.
    private func inspector(cards: SessionCardsModel?) -> some View {
        SessionInspector(context: context, cards: cards, box: box, media: media,
            onBox: onBox, onSession: onSession)
    }
}
