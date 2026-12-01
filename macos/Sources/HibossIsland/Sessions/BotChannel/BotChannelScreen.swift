// Owns one BotChannelModel and one ChannelTemplatesStore per open integration session and wires it to the app's API and the
// history snapshot the transcript reads. Exports BotChannelScreen.
// Dependencies: SwiftUI, HibossKit OptionFlowStore and HibossAPI, SessionContext, BotChannelView.

import HibossKit
import SwiftUI

struct BotChannelScreen: View {
    let context: SessionContext
    @ObservedObject var flow: OptionFlowStore
    @StateObject private var model: BotChannelModel
    @StateObject private var templates: ChannelTemplatesStore

    init(context: SessionContext, flow: OptionFlowStore, api: HibossAPI?) {
        self.context = context
        self.flow = flow
        var loader: BotChannelModel.ChartLoader?
        if let api { loader = { id in try await api.recordCharts(sessionID: id) } }
        let chartLoader = loader
        _model = StateObject(wrappedValue: BotChannelModel(
            sessionID: context.id, notifyService: api, chartLoader: chartLoader))
        _templates = StateObject(wrappedValue: ChannelTemplatesStore(sessionID: context.id, api: api))
    }

    var body: some View {
        BotChannelView(title: context.title, messages: context.snapshot.messages(for: .session(context.id)),
            isLoading: flow.historyState == .loading && flow.historyLoadedAt == nil,
            now: context.snapshot.now, model: model, templates: templates)
    }
}
