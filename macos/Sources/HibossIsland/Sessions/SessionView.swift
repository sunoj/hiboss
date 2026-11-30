// Session workspace: thread and project-scoped inspector, arranged like Today.
// Exports: SessionView; compact windows retain the inspector in a native sheet; integration
// sessions open BotChannelScreen instead.
// Dependencies: SwiftUI, HibossKit, SessionThreadView, SessionContext, and BoxBrowserStore.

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
    let identityGeneration: Int
    @Environment(\.agentAvatars) private var agents

    var body: some View {
        if isBotChannel {
            BotChannelScreen(context: context, flow: flow, api: isPreview ? nil : flow.fillChartAPI)
                .id(context.id)
                .task {
                    guard !isPreview else { return }
                    if flow.historyState == .idle { await flow.refreshHistory() }
                }
                .accessibilityIdentifier("session.workspace")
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
            if geometry.size.width >= 760 {
                HSplitView {
                    thread.frame(minWidth: 360, maxWidth: .infinity)
                    inspector.frame(minWidth: 280, idealWidth: 320, maxWidth: 400)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                thread.toolbar {
                    Button(L("Session details"), systemImage: "sidebar.right") { showsInspector = true }
                }
            }
        }
        .sheet(isPresented: $showsInspector) {
            VStack(spacing: 0) {
                HStack { Spacer(); Button(L("Done")) { showsInspector = false } }.padding(12)
                inspector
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

    private var thread: some View {
        VStack(spacing: 0) {
            SessionThreadView(context: context, flow: flow, reply: reply,
                connection: isPreview ? .connected : flow.connectionState, onChoose: onChoose)
            DisclosureGroup(L("Watching")) {
                ScrollView {
                    if let tile = panels.selectedTile, tile.metadata?.sessionId == context.id {
                        DashboardPanelDetail(tile: tile, model: panels).padding(12)
                    } else {
                        DashboardPanelsSection(model: panels, sessionID: context.id).padding(12)
                    }
                }.frame(maxHeight: 260)
            }.padding(.horizontal, 20).padding(.vertical, 8)
            SessionComposer(context: context, reply: reply, onChoose: onChoose)
                .id("\(context.id)-\(identityGeneration)")
        }
    }

    private var inspector: some View {
        SessionInspector(context: context, box: box, media: media,
            onBox: onBox, onSession: onSession)
    }
}
