// Pending machines at the top of the Devices pane.
// Exports: DeviceRequestsView.
// Dependencies: SwiftUI, HibossKit's JoinRequestsModel, and JoinRequestSheet.

import HibossKit
import SwiftUI

struct DeviceRequestsView: View {
    @ObservedObject var model: JoinRequestsModel
    let review: (String) -> Void

    var body: some View {
        Section(L("Device Requests")) {
            if model.isForbidden {
                Text(L("Only an admin can approve devices"))
            } else if model.requests.isEmpty {
                if !model.didLoad, case let .failed(reason) = model.state {
                    Text(verbatim: reason)
                    Button(L("Try again")) { Task { await model.refresh() } }
                } else {
                    Text(L("No device requests")).foregroundStyle(.secondary)
                }
            } else {
                ForEach(model.requests) { row($0) }
            }
        }
        .task { await model.refresh() }
        .overlay(alignment: .topTrailing) {
            if model.didLoad, case let .failed(reason) = model.state {
                Button { Task { await model.refresh() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help(reason)
                .accessibilityLabel(L("Try again"))
            }
        }
    }

    private func row(_ request: JoinRequest) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "desktopcomputer")
                .font(.title2)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: request.deviceLabel).font(.headline)
                Text(verbatim: detail(request))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let created = request.createdDate {
                Text(created, format: .relative(presentation: .named))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Button(L("Review…")) { review(request.id) }
                .accessibilityIdentifier("join-request.review")
        }
        .padding(.vertical, 6)
    }

    private func detail(_ request: JoinRequest) -> String {
        [request.deviceHost, request.profiles.isEmpty ? nil : request.profileSummary]
            .compactMap { $0 }
            .joined(separator: " · ") // i18n-exempt: list separator
    }
}
