// Loads recent message shapes for one tracked-event screen.
// Publishes the results and retry errors from ChannelTemplatesStore.

import Combine
import Foundation

/// Loads the channel's shapes once per screen.
@MainActor
public final class TemplateShapesLoader: ObservableObject {
    @Published public private(set) var shapes: [TemplateShape]?
    @Published public private(set) var error: String?

    public init() {}

    public func load(_ templates: ChannelTemplatesStore) async {
        error = nil
        do {
            shapes = try await templates.shapes()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
