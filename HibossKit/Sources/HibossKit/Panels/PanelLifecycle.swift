// Task lifecycle, boss placement, and server-clock freshness contracts.
// Exports PanelLifecycle, PanelPreference, and terminal result presentation.
// Dependencies: Foundation Codable and SwiftUI-independent value models.

import Foundation

public enum PanelTaskState: String, Codable, Sendable {
    case running, paused, completed, failed, cancelled, lost
    public var isTerminal: Bool { self == .completed || self == .failed || self == .cancelled }
    public var isEnded: Bool { isTerminal || self == .lost }
    public var requiresAcknowledgement: Bool { self == .failed || self == .lost }
    public var title: String {
        switch self {
        case .running: kitL("Running")
        case .paused: kitL("Paused")
        case .completed: kitL("Completed")
        case .lost: kitL("Lost contact")
        case .failed: kitL("Failed")
        case .cancelled: kitL("Cancelled")
        }
    }
    public var symbol: String {
        switch self {
        case .running: "dot.radiowaves.left.and.right"
        case .paused: "pause.circle"
        case .completed: "checkmark.circle.fill"
        case .lost: "antenna.radiowaves.left.and.right.slash"
        case .failed: "exclamationmark.circle.fill"
        case .cancelled: "xmark.circle"
        }
    }
}
public struct PanelResult: Codable, Equatable, Sendable {
    public let title: String
    public let message: String?
    public let code: String?
}
public struct PanelLifecycle: Codable, Equatable, Sendable {
    public let taskState: PanelTaskState
    public let mode: String
    public let expectedUpdateIntervalSeconds: Int
    public let lastObservedAt: String?
    public let terminalAt: String?
    public let lostAt: String?
    public let lostReason: String?
    var endingDate: Date? { panelDate(taskState == .lost ? lostAt : terminalAt) }
    public let result: PanelResult?
    public static let running = PanelLifecycle(taskState: .running, mode: "run", expectedUpdateIntervalSeconds: 15,
        lastObservedAt: nil, terminalAt: nil, lostAt: nil, lostReason: nil, result: nil)
}
public enum PanelPlacement: String, Codable, Sendable {
    case automatic, pinned, archived

    /// A placement a newer server adds reads as automatic, never as a failed panel.
    public init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .automatic
    }
}
public struct PanelPreference: Codable, Equatable, Sendable {
    public var preferenceVersion: Int
    public var placement: PanelPlacement
    public var seenTerminalVersion: Int?
    public var acknowledgedTerminalVersion: Int?
    public static let automatic = PanelPreference(preferenceVersion: 0, placement: .automatic)
}
public struct PanelPreferenceCommand: Encodable, Sendable {
    public let expectedPreferenceVersion: Int
    public let placement: PanelPlacement?
    public let seenTerminalVersion: Int?
    public let acknowledgedTerminalVersion: Int?
    public init(expectedPreferenceVersion: Int, placement: PanelPlacement? = nil, seenTerminalVersion: Int? = nil, acknowledgedTerminalVersion: Int? = nil) {
        self.expectedPreferenceVersion = expectedPreferenceVersion
        self.placement = placement
        self.seenTerminalVersion = seenTerminalVersion
        self.acknowledgedTerminalVersion = acknowledgedTerminalVersion
    }
}
public enum PanelWallSection: String, CaseIterable, Identifiable {
    case now = "Now"
    case needsInput = "Needs input"
    case ended = "Ended"
    case archived = "Archived"
    public var id: String { rawValue }
}
public func panelDate(_ value: String?) -> Date? { ISODate.parse(value) }
