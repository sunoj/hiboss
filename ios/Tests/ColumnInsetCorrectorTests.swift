// The list column's rail inset in a real window: trimmed beside a detail, kept in one column.
// Exports: ColumnInsetCorrectorTests.
// Dependencies: XCTest, SwiftUI, UIKit, the app's TwoColumnSplit and listColumnIgnoresRail(), and
// hostWindowScene(). A container's extra trailing inset stands in for the Duo's rail: no simulator
// unfolds a Duo, and this is the reading a fold can leave, a rail inset the window does not report.

import SwiftUI
import UIKit
import XCTest
@testable import HiBoss

@MainActor
final class ColumnInsetCorrectorTests: XCTestCase {
    private static let rail: CGFloat = 84

    func testOneColumnKeepsTheRailInset() async throws {
        let shell = try await RailShell(size: CGSize(width: 466, height: 678), listWidth: nil)
        try await shell.waitForTrailingInset(Self.rail, "a single column spans the window and keeps the rail")
    }

    func testTheListBesideADetailStillIgnoresTheRail() async throws {
        let shell = try await RailShell(size: CGSize(width: 951, height: 669), listWidth: 380)
        try await shell.waitForTrailingInset(0, "the list column never reaches the rail")
    }

    /// Unfolded in landscape (two columns), then folded (one column): the list gets the rail inset back.
    func testUnfoldThenFoldGivesTheSingleColumnTheRailInset() async throws {
        let shell = try await RailShell(size: CGSize(width: 951, height: 669), listWidth: 380)
        try await shell.waitForTrailingInset(0, "unfolded: the list column ignores the rail")
        shell.show(size: CGSize(width: 466, height: 678), listWidth: nil)
        try await shell.waitForTrailingInset(Self.rail, "folded: the single column keeps the rail")
        shell.show(size: CGSize(width: 951, height: 669), listWidth: 380)
        try await shell.waitForTrailingInset(0, "unfolded again: the list column ignores the rail")
    }
}

/// A window whose root adds a trailing rail inset around the app's two-column split.
@MainActor
private final class RailShell {
    private let window: UIWindow
    private let rail = UIViewController()
    private let host = UIHostingController(rootView: AnyView(EmptyView()))
    private let probe = InsetProbe()

    init(size: CGSize, listWidth: CGFloat?) async throws {
        window = UIWindow(windowScene: try await hostWindowScene())
        rail.additionalSafeAreaInsets.right = 84
        rail.addChild(host)
        rail.view.addSubview(host.view)
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.didMove(toParent: rail)
        window.rootViewController = rail
        window.isHidden = false
        show(size: size, listWidth: listWidth)
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    /// Two columns need a regular width, as on an unfolded Duo or an iPad in landscape.
    func show(size: CGSize, listWidth: CGFloat?) {
        window.frame = CGRect(origin: .zero, size: size)
        rail.traitOverrides.horizontalSizeClass = listWidth == nil ? .compact : .regular
        host.view.frame = rail.view.bounds
        let probe = probe
        host.rootView = AnyView(TwoColumnSplit(listWidth: listWidth) {
            NavigationStack {
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: {
                        probe.trailing = $0
                    }
                    .listColumnIgnoresRail()
            }
        } detail: {
            Color.clear
        })
        window.layoutIfNeeded()
    }

    func waitForTrailingInset(_ expected: CGFloat, _ message: String) async throws {
        for _ in 0..<30 where probe.trailing != expected {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(probe.trailing, expected, message)
    }
}

private final class InsetProbe {
    var trailing: CGFloat = -1
}
