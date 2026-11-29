// Progress tab: a native list of progress posts with project filter and pull-to-refresh.
// Exports: ProgressFeedView bound to a ProgressFeedStore.
// Dependencies: SwiftUI, HibossKit, ProgressPostCard, ListStateView.

import HibossKit
import SwiftUI

struct ProgressFeedView: View {
    @ObservedObject var store: ProgressFeedStore
    let listWidth: CGFloat?
    let openSession: (SessionRoute) -> Void
    @State private var selectedPostID: String?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.calendar) private var calendar
    @State private var opened: MediaSession?
    @State private var selectedTag: String?

    private var emptyDetail: String {
        String(localized: "Agents post here with hiboss progress post \"…\" — no push, no inbox.")
    }

    var body: some View {
        TwoColumnSplit(listWidth: listWidth) {
            NavigationStack {
                timeline.hbReadableWidth().listColumnIgnoresRail()
                    .navigationDestination(isPresented: compactPost) { postDetail }
            }
        } detail: {
            NavigationStack { postDetail }
        }
        .task { await store.refresh() }
        .onChange(of: scenePhase) { _, phase in
            ProgressVideoPlayback.shared.sceneActive = phase == .active
        }
        .onChange(of: visiblePosts.map(\.id)) { _, ids in
            if let selectedPostID, !ids.contains(selectedPostID) { self.selectedPostID = nil }
        }
        .onAppear { ProgressVideoPlayback.shared.feedVisible = true }
        .onDisappear { ProgressVideoPlayback.shared.feedVisible = false }
        .closesOnRouteTakeover {
            opened = nil
            selectedPostID = nil
        }
        .fullScreenCover(item: $opened) { session in
            MediaViewer(items: session.items, startIndex: session.index)
                .onAppear { ProgressVideoPlayback.shared.feedVisible = false }
                .onDisappear { ProgressVideoPlayback.shared.feedVisible = true }
        }
    }

    private var compactPost: Binding<Bool> {
        Binding(get: { listWidth == nil && selectedPostID != nil },
                set: { if !$0 { selectedPostID = nil } })
    }

    private var selectedPost: ProgressPost? {
        visiblePosts.first { $0.id == selectedPostID } ?? visiblePosts.first
    }

    @ViewBuilder private var postDetail: some View {
        if let post = selectedPost {
            ScrollView { card(post).padding(Space.m) }
                .accessibilityIdentifier("progress-detail-\(post.id)")
                .hbReadableWidth()
                .navigationTitle(Text(verbatim: post.project))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .tabBar)
                .modifier(ProgressPostActions(post: post, store: store, openSession: openSession))
        } else {
            ContentUnavailableView("No progress yet", systemImage: "calendar.day.timeline.leading")
        }
    }

    private var timeline: some View {
        Group {
            if store.didLoad {
                VStack(alignment: .leading, spacing: 0) {
                    if selectedTag != nil || store.selectedProject != nil {
                        ProgressFilterSummary(project: projectFilter, tag: $selectedTag)
                            .padding(.horizontal, Space.m)
                    }
                    feedList
                }
            } else {
                initialState
            }
        }
        .refreshable { await store.refresh() }
        .navigationTitle("Progress")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { ShellConnectionSymbol() }
            filterMenu
        }
    }

    private var initialState: some View {
        ListStateView(
            isLoading: !store.didLoad || store.isRefreshing,
            error: store.loadError,
            isEmpty: store.posts.isEmpty,
            emptyIcon: "calendar.day.timeline.leading",
            emptyTitle: String(localized: "No progress yet"),
            emptyDetail: emptyDetail,
            loadingTitle: String(localized: "Loading progress…"),
            onRetry: { await store.retryRefresh() }
        ) {
            feedList
        }
    }

    private var visiblePosts: [ProgressPost] {
        guard let selectedTag else { return store.posts }
        return store.posts.filter { $0.tags.contains(selectedTag) }
    }

    private var tags: [String] {
        Set(store.posts.flatMap(\.tags) + [selectedTag].compactMap { $0 }).sorted()
    }

    private var days: [ProgressDay] {
        let groups = Dictionary(grouping: visiblePosts) { post in
            post.createdDate.map { calendar.startOfDay(for: $0) }
        }
        return groups.map { ProgressDay(date: $0.key, posts: $0.value) }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    private var feedList: some View {
        List {
            if store.loadError != nil, let loadedAt = store.loadedAt {
                retryRow(loadedAt: loadedAt)
            }
            ForEach(days) { day in
                Section {
                    ForEach(day.posts) { post in postRow(post) }
                } header: {
                    dayTitle(day.date)
                        .hbSectionHeader()
                        .textCase(nil)
                        .padding(.leading, Space.m)
                }
            }
            feedTail
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.paper)
    }

    private func postRow(_ post: ProgressPost) -> some View {
        Group {
            if listWidth != nil {
                ProgressTimelineRow(post: post, selected: selectedPost?.id == post.id) {
                    selectedPostID = post.id
                }
            } else {
                card(post, onOpen: { selectedPostID = post.id })
            }
        }
        .listRowInsets(EdgeInsets(top: 0, leading: Space.m, bottom: Space.s, trailing: Space.m))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private func card(_ post: ProgressPost, onOpen: (() -> Void)? = nil) -> some View {
        ProgressPostCard(post: post, isLiking: store.likingIDs.contains(post.id),
                         likeError: store.likeErrors[post.id], onOpen: onOpen, onOpenMedia: { openMedia($0, in: post) }) {
            Task { await store.toggleLike(id: post.id) }
        }
    }

    private func openMedia(_ media: ProgressMedia, in post: ProgressPost) {
        let items = post.media.compactMap { media -> MediaItem? in
            guard let url = URL(string: media.url) else { return nil }
            return MediaItem(url: url, kind: media.kind == .video ? .video : .image,
                             title: media.alt, caption: post.body,
                             aspectRatio: ProgressMediaLayout.clampedAspect(
                                width: media.width, height: media.height))
        }
        if let index = items.firstIndex(where: { $0.url == URL(string: media.url) }) {
            opened = MediaSession(items: items, index: index)
        }
    }

    private func dayTitle(_ date: Date?) -> Text {
        guard let date else { return Text("Unknown date") }
        if calendar.isDateInToday(date) { return Text("Today") }
        if calendar.isDateInYesterday(date) { return Text("Yesterday") }
        return Text(date, format: .dateTime.day().month(.abbreviated).year())
    }

    private func retryRow(loadedAt: Date) -> some View {
        let time = loadedAt.formatted(date: .omitted, time: .shortened)
        return HStack(spacing: Space.s) {
            Text("Couldn't refresh · showing posts loaded \(time)")
                .font(.footnote)
                .foregroundStyle(Theme.ink2)
                .accessibilityIdentifier("list-stale-banner")
            Spacer(minLength: 0)
            retryButton
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: Space.m, bottom: 0, trailing: Space.m))
    }

    private var retryButton: some View {
        Button {
            Task { await store.retryRefresh() }
        } label: {
            Text("Retry")
                .font(.footnote.weight(.semibold))
                .frame(minWidth: ControlMetric.minTap, minHeight: ControlMetric.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(store.isRefreshing)
    }

    @ViewBuilder
    private var feedTail: some View {
        if store.loadError == nil, let error = store.paginationError {
            HStack {
                Text(verbatim: error).font(.footnote).foregroundStyle(Theme.ink2)
                Spacer()
                retryButton
            }
            .listRowSeparator(.hidden)
        } else if store.canLoadMore {
            PendingStateView(title: String(localized: "Loading more progress…"),
                             onRetry: { await store.retryRefresh() })
                .listRowSeparator(.hidden)
                .task(id: store.posts.last?.id) { await store.loadMore() }
        } else if visiblePosts.isEmpty {
            ContentUnavailableView(
                selectedTag != nil || store.selectedProject != nil
                    ? String(localized: "No matching posts") : String(localized: "No progress yet"),
                systemImage: "calendar.day.timeline.leading",
                description: selectedTag == nil && store.selectedProject == nil ? Text(verbatim: emptyDetail) : nil
            )
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
    }

    @ToolbarContentBuilder
    private var filterMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("Project", selection: projectFilter) {
                    Text("All projects").tag(nil as String?)
                    ForEach(store.projects) { item in
                        Text("\(item.slug) (\(item.count))")
                            .tag(item.slug as String?)
                    }
                }
                if !tags.isEmpty {
                    Divider()
                    Picker("Tags", selection: $selectedTag) {
                        Text("All tags").tag(nil as String?)
                        ForEach(tags, id: \.self) { tag in
                            Text(verbatim: "#\(tag)").tag(tag as String?)
                        }
                    }
                }
            } label: {
                Label {
                    Text(verbatim: store.selectedProject ?? String(localized: "All projects"))
                } icon: {
                    if let slug = store.selectedProject {
                        ProjectAvatarView(project: store.projects.first { $0.slug == slug }?.projectIdentity
                                          ?? .fallback(slug), size: AvatarSize.compact)
                    } else {
                        Image(systemName: selectedTag == nil
                              ? "line.3.horizontal.decrease.circle"
                              : "line.3.horizontal.decrease.circle.fill")
                    }
                }
            }
            .labelStyle(.iconOnly)
            .accessibilityLabel("Filter by project")
            .accessibilityHint("Filter by tag")
        }
    }

    private var projectFilter: Binding<String?> {
        Binding(
            get: { store.selectedProject },
            set: {
                selectedTag = nil
                store.selectProject($0)
            }
        )
    }
}

private struct ProgressDay: Identifiable {
    let date: Date?
    let posts: [ProgressPost]
    var id: Date? { date }
}
