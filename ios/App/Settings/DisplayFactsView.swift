// The device's display facts as the app sees them: window size, size classes, safe-area insets.
// Exports: DisplayFactsView, DisplayFacts. Layouts for new devices (iPhone Duo folded and unfolded)
// are designed from these values; the boss copies or screenshots them in each posture.
// Dependencies: SwiftUI, UIKit.

import SwiftUI
import UIKit

struct DisplayFacts: Equatable {
    var model = ""
    var system = ""
    var windowSize = CGSize.zero
    var orientation = ""
    var windowInsets = UIEdgeInsets.zero
    var scale: CGFloat = 0
    var nativePixels = CGSize.zero

    @MainActor
    static func current() -> DisplayFacts {
        var facts = DisplayFacts()
        var info = utsname()
        uname(&info)
        facts.model = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        facts.system = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return facts }
        facts.windowSize = scene.coordinateSpace.bounds.size
        facts.orientation = scene.interfaceOrientation.isLandscape ? "landscape" : "portrait"
        let window = scene.windows.first { $0.isKeyWindow } ?? scene.windows.first
        facts.windowInsets = window?.safeAreaInsets ?? .zero
        facts.scale = scene.screen.scale
        facts.nativePixels = scene.screen.nativeBounds.size
        return facts
    }
}

struct DisplayFactsView: View {
    @Environment(\.horizontalSizeClass) private var horizontal
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var facts = DisplayFacts()
    @State private var sheetSize = CGSize.zero
    @State private var sheetInsets = EdgeInsets()
    @State private var copied = false

    var body: some View {
        Form {
            Section {
                ForEach(rows, id: \.0) { row in
                    LabeledContent { Text(verbatim: row.1) } label: { Text(verbatim: row.0) }
                }
            }
            Section {
                Button(copied ? LocalizedStringKey("Copied") : LocalizedStringKey("Copy")) {
                    UIPasteboard.general.string = report
                    copied = true
                }
                .accessibilityIdentifier("display-facts-copy")
            }
        }
        .formStyle(.grouped)
        .onGeometryChange(for: [CGFloat].self) { proxy in
            let i = proxy.safeAreaInsets
            return [proxy.size.width, proxy.size.height, i.top, i.leading, i.bottom, i.trailing]
        } action: { values in
            sheetSize = CGSize(width: values[0], height: values[1])
            sheetInsets = EdgeInsets(top: values[2], leading: values[3], bottom: values[4], trailing: values[5])
            facts = DisplayFacts.current()
            copied = false
        }
        .onAppear { facts = DisplayFacts.current() }
        .navigationTitle("Display facts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var rows: [(String, String)] {
        let w = facts.windowInsets
        return [
            ("model", facts.model), ("system", facts.system),
            ("window", "\(pt(facts.windowSize.width)) × \(pt(facts.windowSize.height)) · \(facts.orientation)"),
            ("window insets t/l/b/r", "\(pt(w.top)) / \(pt(w.left)) / \(pt(w.bottom)) / \(pt(w.right))"),
            ("size classes h/v", "\(name(horizontal)) / \(name(vertical))"),
            ("this page", "\(pt(sheetSize.width)) × \(pt(sheetSize.height))"),
            ("page insets t/l/b/r", "\(pt(sheetInsets.top)) / \(pt(sheetInsets.leading)) / "
                + "\(pt(sheetInsets.bottom)) / \(pt(sheetInsets.trailing))"),
            ("screen", "@\(pt(facts.scale))x · \(pt(facts.nativePixels.width)) × \(pt(facts.nativePixels.height)) px"),
            ("text size", "\(typeSize)"),
        ]
    }

    private var report: String { rows.map { "\($0.0): \($0.1)" }.joined(separator: "\n") }

    private func pt(_ value: CGFloat) -> String { Double(value).formatted(.number.precision(.fractionLength(0...1))) }

    private func name(_ sizeClass: UserInterfaceSizeClass?) -> String {
        switch sizeClass {
        case .compact: "compact"
        case .regular: "regular"
        default: "unknown"
        }
    }
}
