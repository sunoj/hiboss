// The Settings sheet beside a side rail: rows keep their width and no column covers the other.
// Exports: SettingsSheetLayoutTests.
// Dependencies: XCTest, SwiftUI, UIKit, the app's SettingsSheet and hostWindowScene(). A window that
// reports a trailing inset stands in for the unfolded Duo's rail: no simulator unfolds a Duo.

import HibossKit
import SwiftUI
import UIKit
import XCTest
@testable import HiBoss

@MainActor
final class SettingsSheetLayoutTests: XCTestCase {
    /// The unfolded Duo in landscape: a 951 pt window, an 84 pt rail, a centred 652 pt page sheet.
    func testAPageSheetAwayFromTheRailKeepsItsRowsWideAndUncovered() async throws {
        let sheet = CGRect(x: 149, y: 8, width: 652, height: 661)
        let shell = try await SheetShell(window: CGSize(width: 951, height: 669), sheet: sheet,
                                         content: SheetShell.settings(wide: true))
        await shell.settle()
        capture(shell.window, name: "settings-duo-unfolded")
        let rows = shell.rows
        XCTAssertFalse(rows.isEmpty)
        for row in rows {
            XCTAssertGreaterThan(row.width, sheet.width - 60, "a row spans the sheet: \(row)")
        }
        XCTAssertFalse(shell.showsOverlaidColumn, "the root list never covers another page")
    }

    /// A full-width sheet reaches the rail (the folded Duo), so its rows still stop there.
    func testASheetUnderTheRailKeepsItsRowsLeftOfIt() async throws {
        let size = CGSize(width: 466, height: 678)
        let shell = try await SheetShell(window: size, sheet: CGRect(origin: .zero, size: size),
                                         content: SheetShell.settings(wide: false))
        await shell.settle()
        capture(shell.window, name: "settings-duo-folded")
        XCTAssertFalse(shell.rows.isEmpty)
        for row in shell.rows {
            XCTAssertLessThanOrEqual(row.maxX, size.width - RailWindow.rail, "\(row)")
            XCTAssertGreaterThan(row.width, size.width - RailWindow.rail - 60, "\(row)")
        }
    }

    /// A pushed page slides in from the trailing edge, over the rail, and must not keep that margin.
    func testAPushedPageInAPageSheetKeepsItsRowsWide() async throws {
        let sheet = CGRect(x: 149, y: 8, width: 652, height: 661)
        let path = PushedPath()
        let shell = try await SheetShell(window: CGSize(width: 951, height: 669), sheet: sheet,
                                         content: PushingStack(path: path))
        await shell.settle()
        path.pages = [1]
        await shell.settle()
        let rows = shell.rows.filter { sheet.intersects($0) }
        XCTAssertFalse(rows.isEmpty)
        for row in rows { XCTAssertGreaterThan(row.width, sheet.width - 60, "\(row)") }
    }

    func testASheetShowsTwoColumnsOnlyWhereTheySitSideBySide() async throws {
        XCTAssertNil(ColumnLayout.listWidth(forSheetWidth: 652), "unfolded Duo page sheet")
        let sheet = CGRect(x: 100, y: 0, width: ColumnLayout.twoColumnSheetMinWidth, height: 700)
        let shell = try await SheetShell(window: CGSize(width: 1133, height: 744), sheet: sheet,
                                         content: SheetShell.settings(wide: true))
        await shell.settle()
        capture(shell.window, name: "settings-two-columns")
        XCTAssertTrue(shell.showsSplit)
        XCTAssertFalse(shell.showsOverlaidColumn, "the narrowest two-column sheet still tiles")
    }

    private func capture(_ window: UIWindow, name: String) {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private final class RailWindow: UIWindow {
    static let rail: CGFloat = 84
    override var safeAreaInsets: UIEdgeInsets { UIEdgeInsets(top: 0, left: 0, bottom: 0, right: Self.rail) }
}

@MainActor
private final class PushedPath: ObservableObject { @Published var pages: [Int] = [] }

private struct PushingStack: View {
    @ObservedObject var path: PushedPath

    var body: some View {
        NavigationStack(path: $path.pages) {
            Form { Text(verbatim: "Root") }.settingsContentWidth()
                .navigationDestination(for: Int.self) { _ in Form { Text(verbatim: "Page") }.settingsPage() }
        }
    }
}

private struct NoProLicense: TokenRemoving {
    func read() throws -> String? { nil }
    func write(_ token: String) throws {}
    func delete() throws {}
}

/// Settings hosted at the sheet's frame inside a window with a rail.
@MainActor
private final class SheetShell {
    let window: RailWindow

    init(window size: CGSize, sheet: CGRect, content: some View) async throws {
        window = RailWindow(windowScene: try await hostWindowScene())
        window.frame = CGRect(origin: .zero, size: size)
        let root = UIViewController()
        let wide = size.width >= ColumnLayout.twoColumnMinWidth
        let host = UIHostingController(rootView: content)
        root.addChild(host)
        root.view.addSubview(host.view)
        root.traitOverrides.horizontalSizeClass = wide ? .regular : .compact
        window.rootViewController = root
        window.isHidden = false
        host.view.frame = sheet
        host.didMove(toParent: root)
    }

    deinit { MainActor.assumeIsolated { window.isHidden = true } }

    func settle() async {
        for _ in 0..<20 {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// The painted grouped rows of every visible list, in window points.
    var rows: [CGRect] {
        views(UICollectionViewCell.self).map { $0.convert($0.bounds, to: window) }
    }

    var showsSplit: Bool { split != nil }

    var showsOverlaidColumn: Bool {
        split.map { [.oneOverSecondary, .twoOverSecondary].contains($0.displayMode) } ?? false
    }

    private var split: UISplitViewController? {
        var controllers = window.rootViewController?.children ?? []
        while let next = controllers.popLast() {
            if let split = next as? UISplitViewController { return split }
            controllers += next.children
        }
        return nil
    }

    private func views<Found: UIView>(_ type: Found.Type) -> [Found] {
        var found: [Found] = [], queue: [UIView] = [window]
        while let next = queue.popLast() {
            if let match = next as? Found { found.append(match) }
            queue += next.subviews
        }
        return found
    }

    static func settings(wide: Bool) -> SettingsSheet {
        let license = ProLicenseStore(storage: NoProLicense())
        return SettingsSheet(wideWindow: wide, content: SettingsView(
            connection: ConnectionStore(), connectionState: .failed("offline"), prefs: PreferencesStore(),
            joinRequests: JoinRequestsModel { nil }, proLicense: license,
            proPurchase: ProPurchaseManager(proLicense: license) { nil }
        ))
    }
}
