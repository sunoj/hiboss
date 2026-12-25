// Command choices for the session composer: the list shown while a name is typed, and a menu.
// Exports: SessionCommandList, SessionCommandPicker (its keyboard state) and SessionCommandButton.
// Dependencies: SwiftUI, AppKit marked-text state, HibossKit SessionCommand, and TodayStyle.

import AppKit
import HibossKit
import SwiftUI

/// Which suggestion the keyboard is on. The list never takes focus from the field.
struct SessionCommandPicker: Equatable {
    enum Outcome: Equatable {
        case ignored, handled
        case choose(SessionCommand)
    }

    private(set) var index = 0
    /// The text whose list was closed by Esc or by choosing; editing opens it again.
    var closedFor: String?

    mutating func textChanged(to text: String) {
        index = 0
        if text != closedFor { closedFor = nil }
    }

    mutating func highlight(_ index: Int) { self.index = index }

    func visible(_ matches: [SessionCommand], for text: String) -> [SessionCommand] {
        closedFor == text ? [] : matches
    }

    mutating func press(_ key: KeyEquivalent, matches: [SessionCommand], text: String) -> Outcome {
        guard !matches.isEmpty else { return .ignored }
        let current = min(index, matches.count - 1)
        switch key {
        case .downArrow: index = (current + 1) % matches.count
        case .upArrow: index = (current + matches.count - 1) % matches.count
        case .escape: closedFor = text
        case .return, .tab: return .choose(matches[current])
        default: return .ignored
        }
        return .handled
    }

    /// An input method uses the same keys to pick a candidate for text it is still composing.
    @MainActor static var isComposing: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
    }
}

struct SessionCommandList: View {
    /// More commands than this scroll.
    static let visibleRows = 7
    private static let scrollingHeight: CGFloat = 196
    let commands: [SessionCommand]
    let highlighted: Int
    let onHighlight: (Int) -> Void
    let onChoose: (SessionCommand) -> Void
    /// Rows that open or scroll under a resting pointer report a hover too; only a moved one counts.
    @State private var pointer = NSEvent.mouseLocation

    var body: some View {
        ScrollViewReader { reader in
            Group {
                if commands.count > Self.visibleRows {
                    ScrollView { rows }.frame(height: Self.scrollingHeight)
                } else {
                    rows.fixedSize(horizontal: false, vertical: true)
                }
            }
            .onChange(of: highlighted) {
                pointer = NSEvent.mouseLocation
                reader.scrollTo(highlighted)
            }
        }
        .frame(maxWidth: 520, alignment: .leading)
        .background(TodayStyle.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TodayStyle.hairline) }
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("session.commands")
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(commands.enumerated()), id: \.offset) { index, command in
                Button { onChoose(command) } label: { row(command, isHighlighted: index == highlighted) }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        guard inside, NSEvent.mouseLocation != pointer else { return }
                        pointer = NSEvent.mouseLocation
                        onHighlight(index)
                    }
                    .accessibilityAddTraits(index == highlighted ? .isSelected : [])
                    .accessibilityIdentifier("session.command.\(command.name)")
            }
        }
        .padding(4)
    }

    private func row(_ command: SessionCommand, isHighlighted: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: "/\(command.name)").font(.callout.weight(.semibold)).foregroundStyle(TodayStyle.ink)
            Text(verbatim: command.description).font(.callout).foregroundStyle(TodayStyle.secondary)
                .lineLimit(1).truncationMode(.tail)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isHighlighted ? Color.accentColor.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
    }
}

/// The same commands without typing `/`, which some input methods turn into other punctuation.
struct SessionCommandButton: View {
    let commands: [SessionCommand]
    let onChoose: (SessionCommand) -> Void

    var body: some View {
        Menu {
            ForEach(commands) { command in
                Button { onChoose(command) } label: {
                    Text(verbatim: "/\(command.name)")
                    Text(verbatim: command.description)
                }
            }
        } label: {
            Text(verbatim: "/").fontWeight(.semibold)
        }
        .menuIndicator(.hidden).fixedSize()
        .help(L("Commands")).accessibilityLabel(L("Commands"))
        .accessibilityIdentifier("session.commandMenu")
    }
}
