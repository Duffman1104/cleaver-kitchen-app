import Core
import SwiftData
import SwiftUI
import UIKit

/// iPad layouts (2.2.0). "Wide" means an iPad window with a regular
/// horizontal size class: full screen, the larger half of Split View, or a
/// big Stage Manager window. Compact iPad windows (Slide Over, narrow Split
/// View) plus every iPhone and the iPhone Duo keep the phone layouts, so
/// this is checked against the idiom as well as the size class.
enum PadLayout {
    @MainActor static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    @MainActor static func isWide(_ sizeClass: UserInterfaceSizeClass?) -> Bool {
        isPad && sizeClass == .regular
    }
}

// MARK: - Library

/// The Library's filter, shared by the phone chip bars and the iPad sidebar.
struct LibraryFilter: Equatable {
    var course: RecipeCourse?
    /// 2.6.0: multi-select tag filter (`TagName.key`s); a recipe must have
    /// every one. Replaces the single `tag`.
    var tags: Set<String> = []
    var favoritesOnly = false
}

/// iPad Library: a sidebar (All, Favorites, courses, tags) next to the
/// recipe grid, which pushes recipe detail in the same column.
struct LibrarySplitView: View {
    @State private var filter = LibraryFilter()
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            LibrarySidebar(filter: $filter)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
        } detail: {
            NavigationStack {
                LibraryView(externalFilter: $filter)
            }
        }
        .navigationSplitViewStyle(.balanced)
        .accessibilityIdentifier("library-split-view")
    }
}

private enum SidebarItem: Hashable {
    case all, favorites
    case course(RecipeCourse)
    case tag(String)
}

struct LibrarySidebar: View {
    @Binding var filter: LibraryFilter
    @Query(sort: \Recipe.createdAt, order: .reverse) private var recipes: [Recipe]

    private var active: [Recipe] { recipes.filter { !$0.isArchived } }
    @AppStorage(TagSettings.showAutoTagsKey) private var showAutoTags = true
    @State private var isManagingTags = false

    /// Every tag (own + auto), alphabetical, with its total count.
    private var tags: [TagEntry] {
        TagBrowser.entries(for: active.map { $0.taggedRecipe(includeAuto: showAutoTags) }, selected: [], label: \.localizedLabel)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var selection: Binding<SidebarItem?> {
        Binding(
            get: {
                if filter.favoritesOnly { return .favorites }
                if let course = filter.course { return .course(course) }
                if filter.tags.count == 1, let key = filter.tags.first { return .tag(key) }
                // Several tags (picked from the chip row) highlight nothing here.
                if filter.tags.count > 1 { return nil }
                return .all
            },
            set: { item in
                var next = LibraryFilter()
                switch item ?? .all {
                case .all: break
                case .favorites: next.favoritesOnly = true
                case .course(let course): next.course = course
                case .tag(let key): next.tags = [key]
                }
                filter = next
            }
        )
    }

    var body: some View {
        List(selection: selection) {
            Section {
                row(String(localized: "All Recipes"), "book", active.count).tag(SidebarItem.all)
                row(String(localized: "Favorites"), "star", active.filter(\.isFavorite).count).tag(SidebarItem.favorites)
            }
            Section("Courses") {
                ForEach(RecipeCourse.allCases) { course in
                    let count = active.filter { $0.effectiveCourse == course }.count
                    if count > 0 {
                        row(course.localizedLabel, icon(for: course), count).tag(SidebarItem.course(course))
                    }
                }
            }
            if !tags.isEmpty {
                Section("Tags") {
                    ForEach(tags) { entry in
                        row(entry.name, entry.isAuto ? "sparkles" : "tag", entry.totalCount).tag(SidebarItem.tag(entry.key))
                    }
                    Button {
                        isManagingTags = true
                    } label: {
                        Label("Manage Tags", systemImage: "slider.horizontal.3")
                    }
                    .accessibilityIdentifier("sidebar-manage-tags")
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Library")
        .sheet(isPresented: $isManagingTags) {
            NavigationStack {
                ManageTagsView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { isManagingTags = false }
                        }
                    }
            }
            .padFormSheet()
        }
        .accessibilityIdentifier("library-sidebar")
    }

    private func row(_ title: String, _ systemImage: String, _ count: Int) -> some View {
        Label(title, systemImage: systemImage)
            .badge(count)
            .hoverEffect()
    }

    private func icon(for course: RecipeCourse) -> String {
        switch course {
        case .appetizer: "takeoutbag.and.cup.and.straw"
        case .soup: "cup.and.saucer"
        case .salad: "leaf"
        case .main: "fork.knife"
        case .side: "carrot"
        case .dessert: "birthday.cake"
        case .other: "square.grid.2x2"
        }
    }
}

// MARK: - Cooking Mode

/// iPad Cooking Mode: the current step in large type on the left, with this
/// step's ingredients, timers and the full step list on the right.
struct PadCookingView: View {
    let recipe: Recipe
    let steps: [Step]
    @Binding var currentStepIndex: Int
    @ObservedObject var timerStore: TimerStore
    var voiceBar: AnyView?

    var body: some View {
        if steps.indices.contains(currentStepIndex) {
            let step = steps[currentStepIndex]
            GeometryReader { geo in
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 24) {
                                CookingStepHeader(
                                    stepIndex: currentStepIndex,
                                    stepCount: steps.count,
                                    text: step.text,
                                    nextText: currentStepIndex + 1 < steps.count ? steps[currentStepIndex + 1].text : nil,
                                    large: true
                                )
                                CookingStepPhoto(step: step)
                                    .frame(maxHeight: 420)
                            }
                            .padding(32)
                        }
                        if let voiceBar {
                            voiceBar.padding(.horizontal, 32)
                        }
                        CookingNavButtons(
                            canGoBack: currentStepIndex > 0,
                            canGoForward: currentStepIndex < steps.count - 1,
                            knuckleSized: true,
                            onBack: { currentStepIndex = max(0, currentStepIndex - 1) },
                            onForward: { currentStepIndex = min(steps.count - 1, currentStepIndex + 1) }
                        )
                        .padding(32)
                    }
                    .frame(maxWidth: .infinity)

                    Divider()

                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 24) {
                                CookingIngredientList(step: CookingModeHelpers.stepIngredients(forStepIndex: currentStepIndex, in: recipe))
                                    .font(.title3)
                                CookingTimerRow(step: step, recipeTitle: recipe.title, stepNumber: currentStepIndex + 1, timerStore: timerStore)
                                Divider()
                                Text("All Steps").font(.headline)
                                ForEach(Array(steps.enumerated()), id: \.element.persistentModelID) { index, item in
                                    Button { currentStepIndex = index } label: {
                                        HStack(alignment: .top, spacing: 10) {
                                            Text("\(index + 1)")
                                                .font(.subheadline.weight(.bold))
                                                .frame(width: 26, height: 26)
                                                .background(index == currentStepIndex ? Color.accentColor : Color(.tertiarySystemFill), in: Circle())
                                                .foregroundStyle(index == currentStepIndex ? .white : .primary)
                                            Text(item.text)
                                                .font(.subheadline)
                                                .foregroundStyle(index < currentStepIndex ? .secondary : .primary)
                                                .multilineTextAlignment(.leading)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(8)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .hoverEffect()
                                    .id(index)
                                }
                            }
                            .padding(24)
                        }
                        .onChange(of: currentStepIndex) { _, newValue in
                            withAnimation { proxy.scrollTo(newValue, anchor: .center) }
                        }
                    }
                    .frame(width: min(460, max(320, geo.size.width * 0.38)))
                    .background(Color(.secondarySystemBackground))
                    .accessibilityIdentifier("pad-cooking-side-panel")
                }
            }
        } else {
            ContentUnavailableView("No Steps", systemImage: "list.bullet")
        }
    }
}

/// Hardware-keyboard shortcuts for every Cooking Mode layout:
/// → / Space next step, ← previous step, T starts this step's first timer.
struct CookingKeyboardShortcuts: ViewModifier {
    @Binding var currentStepIndex: Int
    let stepCount: Int
    let startTimer: () -> Void

    func body(content: Content) -> some View {
        content.background {
            // Invisible, zero-size, and hidden from accessibility so UI tests
            // and VoiceOver only ever find the real on-screen buttons.
            ZStack {
                shortcut(String(localized: "Next Step"), .rightArrow) { currentStepIndex = min(stepCount - 1, currentStepIndex + 1) }
                shortcut(String(localized: "Next Step"), .space) { currentStepIndex = min(stepCount - 1, currentStepIndex + 1) }
                shortcut(String(localized: "Previous Step"), .leftArrow) { currentStepIndex = max(0, currentStepIndex - 1) }
                shortcut(String(localized: "Start Timer"), "t", action: startTimer)
            }
            .frame(width: 0, height: 0)
            .clipped()
        }
    }

    private func shortcut(_ title: String, _ key: KeyEquivalent, action: @escaping () -> Void) -> some View {
        // Label-less on purpose: a titled copy would duplicate the real
        // "Next Step"/"Previous Step" buttons for UI tests and VoiceOver.
        Button(action: action) { EmptyView() }
            .keyboardShortcut(key, modifiers: [])
            .accessibilityIdentifier("kbd-\(title)")
            .opacity(0)
            .accessibilityHidden(true)
    }
}

// MARK: - Sheets

extension View {
    /// Larger sheets on iPad for content that needs room (Cook Together,
    /// import review); a no-op on iPhone and before iOS 18.
    @ViewBuilder
    func padPageSheet() -> some View {
        if #available(iOS 18.0, *) {
            self.presentationSizing(.page)
        } else {
            self
        }
    }

    @ViewBuilder
    func padFormSheet() -> some View {
        if #available(iOS 18.0, *) {
            self.presentationSizing(.form)
        } else {
            self
        }
    }
}
