// Independent search, author and kind filters for the Box browser and reference picker.
// Exports BoxFilter and BoxFilterChips; filters preserve the server's item order. The chip row
// is clipped at the side safe areas, never drawn under a side rail.
// Dependencies: SwiftUI, HibossKit BoxItem, and localized kind labels.

import HibossKit
import SwiftUI

enum BoxFilter: String, CaseIterable {
    case all, link, text, image, video, file

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .link: String(localized: "Links")
        case .text: String(localized: "Text")
        case .image: String(localized: "Images")
        case .video: String(localized: "Videos")
        case .file: String(localized: "Files")
        }
    }

    func matches(_ item: BoxItem, search: String, author: BoxAuthorFilter = .all,
                 liked: Bool = false) -> Bool {
        let kindMatches = self == .all || item.kind.rawValue == rawValue
        let terms = [item.text, item.url, item.note, item.project, item.provenanceLabel]
            .compactMap { $0 }.joined(separator: " ") + " " + item.tags.joined(separator: " ")
        return kindMatches && author.matches(item) && (!liked || item.liked) &&
            (search.isEmpty || terms.localizedCaseInsensitiveContains(search))
    }
}

enum BoxAuthorFilter: String, CaseIterable {
    case all, mine, agents

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .mine: String(localized: "From me")
        case .agents: String(localized: "From agents")
        }
    }

    func matches(_ item: BoxItem) -> Bool {
        self == .all || (self == .mine ? item.author.isBoss : !item.author.isBoss)
    }
}

struct BoxFilterChips: View {
    @Binding var selection: BoxFilter
    @Binding var author: BoxAuthorFilter
    @Binding var liked: Bool

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.xs) {
                chip(.all)
                ForEach([BoxFilter.link, .text, .image, .video, .file], id: \.self) { option in
                    chip(option)
                }
                likedChip
                    .accessibilityAddTraits(liked ? .isSelected : [])
                    .accessibilityIdentifier("box-filter-liked")
            }
            .padding(.horizontal, Space.m)
        }
        .defaultScrollAnchor(.leading)
        .scrollIndicators(.hidden)
        // The scroll view draws into the side safe areas; clipped to its own frame, chips stop
        // where the rows stop instead of scrolling under the Duo's rail or a landscape notch.
        .clipped()
        .padding(.vertical, Space.xs)
        .accessibilityIdentifier("box-filters")
    }

    private var likedChip: some View {
        Button { liked.toggle() } label: {
            Label("Liked", systemImage: liked ? "heart.fill" : "heart")
                .modifier(BoxChipStyle(selected: liked))
        }.buttonStyle(.plain)
    }

    private func chip(_ filter: BoxFilter) -> some View {
        let selected = selection == filter && (filter != .all || author == .all && !liked)
        return Button {
            selection = filter
            if filter == .all {
                author = .all
                liked = false
            }
        } label: {
            Text(verbatim: filter.title)
                .modifier(BoxChipStyle(selected: selected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("box-filter-\(filter.rawValue)")
    }

}

struct BoxAuthorMenu: View {
    @Binding var author: BoxAuthorFilter

    var body: some View {
        Menu {
            Picker("Author", selection: $author) {
                ForEach(BoxAuthorFilter.allCases, id: \.self) { option in
                    Text(verbatim: option.title).tag(option)
                }
            }
        } label: {
            Label {
                Text(verbatim: author == .all ? String(localized: "Author") : author.title)
            } icon: {
                Image(systemName: author == .all ? "person.crop.circle" : "person.crop.circle.fill")
            }
        }
        .accessibilityValue(Text(verbatim: author.title))
        .accessibilityIdentifier("box-author-menu")
    }
}

private struct BoxChipStyle: ViewModifier {
    let selected: Bool

    func body(content: Content) -> some View {
        content
            .font(.subheadline)
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xs)
            .foregroundStyle(selected ? Theme.onAccent : Theme.ink)
            .background(selected ? Theme.ink : Theme.surface2, in: Capsule())
            .frame(minWidth: ControlMetric.minTap, minHeight: ControlMetric.minTap)
            .contentShape(Rectangle())
    }
}
