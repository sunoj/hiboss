// The two alerts a session screen can raise: the server truncated history and the transcript
// reloaded, and a reply note ("Heads up"). Exports SessionTranscriptAlerts.
// Dependencies: SwiftUI and HibossKit SessionStreamStore.

import HibossKit
import SwiftUI

struct SessionTranscriptAlerts: ViewModifier {
    @ObservedObject var stream: SessionStreamStore
    @Binding var actionNote: String?

    func body(content: Content) -> some View {
        content
            .alert(
                String(localized: "Transcript reloaded"),
                isPresented: Binding(
                    get: { stream.needsResyncNotice },
                    set: { if !$0 { stream.dismissResyncNotice() } }
                )
            ) {
                Button(String(localized: "OK"), role: .cancel) { stream.dismissResyncNotice() }
            } message: {
                Text(String(localized: "History was truncated on the server, so the transcript was reloaded."))
            }
            .alert(
                "Heads up",
                isPresented: Binding(get: { actionNote != nil }, set: { if !$0 { actionNote = nil } }),
                presenting: actionNote
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { note in
                Text(verbatim: note)
            }
    }
}
