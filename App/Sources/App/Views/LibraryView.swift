import Core
import SwiftData
import SwiftUI
import UIKit

private enum ImportMethod: String, Identifiable {
    case url, text, photo, browse
    var id: String { rawValue }
}

/// How the Library tab presents recipes. Persisted (as its raw string — see
/// the note in `RootView` about `@AppStorage` and custom enums) under
/// `LibraryLayout.storageKey`.
enum LibraryLayout: String, CaseIterable, Identifiable {
    /// Grouped under sticky letter headers with an A–Z jump bar.
    case alphabetical
    /// One flat grid, newest first.
    case recent
    /// 2.4.0: flat grid, most recently cooked first (never-cooked after).
    case recentlyCooked
    /// 2.4.0: flat grid, quickest (prep + cook) first; unknown times last.
    case cookTime

    static let storageKey = "libraryLayout"
    /// Settings toggle: file A–Z by the title's literal first letter.
    static let plainAZKey = "libraryPlainAZ"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .alphabetical: String(localized: "A\u{2013}Z", comment: "Library sort: alphabetical")
        case .recent: String(localized: "Recently added", comment: "Library sort")
        case .recentlyCooked: String(localized: "Recently cooked", comment: "Library sort")
        case .cookTime: String(localized: "Cook time", comment: "Library sort")
        }
    }

    var systemImage: String {
        switch self {
        case .alphabetical: "textformat.abc"
        case .recent: "clock"
        case .recentlyCooked: "frying.pan"
        case .cookTime: "timer"
        }
    }
}

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @EnvironmentObject private var cookPlanSession: CookPlanSession
    @Query(sort: \Recipe.createdAt, order: .reverse) private var recipes: [Recipe]
    @State private var searchText = ""
    /// Set by the iPad split view (its sidebar owns the filter); the phone
    /// layout keeps its own and shows the chip bars instead.
    var externalFilter: Binding<LibraryFilter>?
    @State private var localFilter = LibraryFilter()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var activeImportMethod: ImportMethod?
    @State private var recipePendingDeletion: Recipe?
    @State private var isShowingArchived = false
    @State private var isShowingPaywall = false
    @State private var autoTagFeedback: String?
    @State private var isShowingCookTogether = false
    /// Set while the sample dinner's Cook Together sheet is up, so it opens
    /// with exactly those two dishes ticked and their timeline showing.
    @State private var sampleDinnerRecipes: [Recipe]?
    @State private var isAddingSample = false
    @State private var isConfirmingSampleRemoval = false
    @State private var sampleError: String?
    @State private var isShowingIntro = false
    @State private var isShowingAllTags = false
    /// 2.6.0: card long-press "Edit Tags…".
    @State private var tagEditingRecipe: Recipe?
    @AppStorage(TagSettings.showAutoTagsKey) private var showAutoTags = true
    /// Fix & Polish 4.1: Start Cooking straight from a card's long-press menu.
    @State private var cookingRecipe: Recipe?
    @State private var mealPlanRecipe: Recipe?
    @AppStorage("hasSeenIntro") private var hasSeenIntro = false
    /// 3.3: "Hide" on the not-categorized line keeps it away until the
    /// count changes (a new recipe that couldn't be guessed brings it back).
    @AppStorage("untaggedBannerHiddenAt") private var untaggedBannerHiddenAt = -1
    @AppStorage(LibraryLayout.plainAZKey) private var plainAZ = false
    @AppStorage(LibraryLayout.storageKey) private var layoutRawValue = LibraryLayout.alphabetical.rawValue

    private var filter: LibraryFilter { externalFilter?.wrappedValue ?? localFilter }
    private var selectedCourse: RecipeCourse? { filter.course }
    /// 2.6.0: tag filter keys (`TagName.key`); a recipe must have all of them.
    private var selectedTags: Set<String> { filter.tags }
    private var isWide: Bool { PadLayout.isWide(horizontalSizeClass) }

    private func updateFilter(_ change: (inout LibraryFilter) -> Void) {
        var next = filter
        change(&next)
        if let externalFilter { externalFilter.wrappedValue = next } else { localFilter = next }
    }

    private var layout: LibraryLayout {
        LibraryLayout(rawValue: layoutRawValue) ?? .alphabetical
    }

    private var unarchivedRecipes: [Recipe] {
        recipes.filter { !$0.isArchived }
    }

    /// Course, Favorites and search applied, but not the tag filter: what
    /// the tag chips count against.
    private var recipesBeforeTagFilter: [Recipe] {
        var result = unarchivedRecipes
        if let selectedCourse {
            result = result.filter { $0.effectiveCourse == selectedCourse }
        }
        if filter.favoritesOnly {
            result = result.filter(\.isFavorite)
        }
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return result }
        // 2.6.0: search also matches tag names ("quick chicken").
        return result.filter {
            TagBrowser.searchMatches(query: searchText, title: $0.title, tagNames: $0.searchableTagNames(includeAuto: showAutoTags))
        }
    }

    private var filteredRecipes: [Recipe] {
        let result = recipesBeforeTagFilter
        guard !selectedTags.isEmpty else { return result }
        return result.filter { TagBrowser.matches(keys: $0.taggedRecipe(includeAuto: showAutoTags).keys(label: \.localizedLabel), selected: selectedTags) }
    }

    /// Order for the flat (non-A–Z) layouts.
    private var flatSortedRecipes: [Recipe] {
        switch layout {
        case .recentlyCooked:
            LibrarySorting.recentlyCooked(filteredRecipes, lastCooked: \.lastCookedAt, created: \.createdAt)
        case .cookTime:
            LibrarySorting.cookTime(filteredRecipes, minutes: { LibrarySorting.totalMinutes(prep: $0.prepMinutes, cook: $0.cookMinutes) }, title: \.title)
        case .alphabetical, .recent:
            filteredRecipes
        }
    }

    /// 2.6.0: every tag (the user's own plus auto tags) with faceted
    /// counts for the current filter — the chip row and the All Tags sheet.
    private func tagEntries(selected: Set<String>, includeEmpty: Bool = false) -> [TagEntry] {
        TagBrowser.entries(
            for: recipesBeforeTagFilter.map { $0.taggedRecipe(includeAuto: showAutoTags) },
            selected: selected,
            label: \.localizedLabel,
            includeEmpty: includeEmpty
        )
    }

    /// The chip row shows the most useful tags only; the rest are in the
    /// All Tags sheet ("More…").
    static let visibleTagLimit = 15

    private func toggleTag(_ key: String) {
        updateFilter { filter in
            if filter.tags.contains(key) { filter.tags.remove(key) } else { filter.tags.insert(key) }
        }
    }

    /// Recipes `CourseClassifier` never saw a title match for and the user
    /// hasn't set by hand either — what "Auto-Tag" (below) tries to shrink,
    /// and why it's offered at all: importing doesn't always produce a
    /// guessable title, so this can stay above zero indefinitely for some
    /// libraries.
    private var untaggedCount: Int {
        unarchivedRecipes.filter { $0.course == nil }.count
    }

    private var courseCounts: [RecipeCourse: Int] {
        Dictionary(grouping: unarchivedRecipes, by: \.effectiveCourse).mapValues(\.count)
    }

    /// Column count follows the real container width (Core
    /// `DuoLayoutRules.libraryColumnCount`), not the size class. The old
    /// `.adaptive(96…)` grid packed 5–6 tiny cards per row on the Duo inner
    /// screen (compact width, 669pt), so short A–Z sections used ~40% of it.
    /// iPhone portrait stays at 3, iPad / unfolded Duo get larger cards.
    @State private var gridWidth: CGFloat = 0
    private var columns: [GridItem] {
        let width = gridWidth > 0 ? gridWidth : (isWide ? 820 : 390)
        let count = DuoLayoutRules.libraryColumnCount(width: width)
        let spacing: CGFloat = width >= DuoLayoutRules.innerCanvasMinWidth ? 20 : 12
        return Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: count)
    }
    private let rowSpacing: CGFloat = 16

    var body: some View {
        VStack(spacing: 0) {
            if recipes.contains(where: \.isSampleRecipe) {
                sampleBanner
            }

            if !unarchivedRecipes.isEmpty && externalFilter == nil {
                courseFilterBar
            }

            if !unarchivedRecipes.isEmpty {
                // 2.6.0: also on iPad, where it adds multi-select to the sidebar.
                let entries = tagEntries(selected: selectedTags)
                if !entries.isEmpty || !selectedTags.isEmpty {
                    tagFilterBar(entries)
                }
                if !searchText.isEmpty {
                    tagSearchSuggestions
                }
            }

            if !unarchivedRecipes.isEmpty && externalFilter == nil {
                if untaggedCount > 0 && untaggedCount != untaggedBannerHiddenAt {
                    untaggedBanner
                }
            }

            if filteredRecipes.isEmpty {
                if unarchivedRecipes.isEmpty {
                    EmptyLibraryView(
                        isAddingSample: isAddingSample,
                        onAddFromLink: { startImport(.url) },
                        onAddFromPhoto: { startImport(.photo) },
                        onTrySampleDinner: { Task { await addSampleDinner() } },
                        onTryThanksgiving: { AppIntentBridge.shared.pendingSampleMenu = .thanksgiving }
                    )
                } else {
                    ScrollView {
                        ContentUnavailableView {
                            Label("No Matches", systemImage: "fork.knife")
                        } description: {
                            Text("Try a different search, course, or tag filter.")
                        } actions: {
                            if !selectedTags.isEmpty {
                                Button("Clear Tag Filter") { updateFilter { $0.tags = [] } }
                                    .accessibilityIdentifier("no-matches-clear-tags")
                            }
                        }
                        .padding(.top, 80)
                    }
                }
            } else if layout == .alphabetical {
                alphabeticalLibrary
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: rowSpacing) {
                        ForEach(flatSortedRecipes) { recipe in
                            recipeCell(recipe)
                        }
                    }
                    .padding()
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { w in
            if abs(w - gridWidth) > 0.5 { gridWidth = w }
        }
        .navigationTitle(navigationTitle)
        .searchable(text: $searchText, prompt: "Search recipes")
        .navigationDestination(for: Recipe.self) { recipe in
            RecipeDetailView(recipe: recipe)
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    isShowingArchived = true
                } label: {
                    Label("Archived", systemImage: "archivebox")
                }
                .accessibilityHint("Shows recipes you've archived")
                .help("Archived Recipes")
            }
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    isShowingCookTogether = true
                } label: {
                    // Fix & Polish 3.2: the flame alone read as "Cook Mode", so
                    // the button shows its name (toolbars drop Label titles).
                    HStack(spacing: 4) {
                        Image(systemName: "flame")
                        Text("Cook Together")
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Cook Together")
                }
                .disabled(unarchivedRecipes.count < 2)
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .accessibilityIdentifier("cook-together-button")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Sort", selection: Binding(
                        get: { layout },
                        set: { layoutRawValue = $0.rawValue }
                    )) {
                        ForEach(LibraryLayout.allCases) { option in
                            Label(option.label, systemImage: option.systemImage).tag(option)
                        }
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .accessibilityIdentifier("library-sort-menu")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        startImport(.url)
                    } label: {
                        Label("From URL / Pinterest", systemImage: "link")
                    }
                    .keyboardShortcut("n", modifiers: .command)
                    Button {
                        startImport(.text)
                    } label: {
                        Label("From Pasted Text", systemImage: "doc.on.clipboard")
                    }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                    .accessibilityIdentifier("import-from-text")
                    Button {
                        startImport(.photo)
                    } label: {
                        Label("From Photo", systemImage: "camera")
                    }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    Button {
                        startImport(.browse)
                    } label: {
                        Label("Find on the Web", systemImage: "safari")
                    }
                } label: {
                    Label("Import", systemImage: "plus")
                }
            }
        }
        .sheet(item: $activeImportMethod) { method in
            switch method {
            case .url:
                ImportURLSheet()
            case .text:
                ImportURLSheet(initialMode: .text)
            case .photo:
                PhotoImportView()
            case .browse:
                WebImportView()
            }
        }
        .sheet(isPresented: $isShowingCookTogether, onDismiss: {
            sampleDinnerRecipes = nil
            cookPlanSession.presentPendingLive()
        }) {
            CookTogetherSheet(context: cookTogetherContext)
                .padPageSheet()
        }
        .fullScreenCover(isPresented: $isShowingIntro) {
            IntroView(
                onFinish: {
                    hasSeenIntro = true
                    isShowingIntro = false
                },
                onTrySampleDinner: {
                    hasSeenIntro = true
                    isShowingIntro = false
                    Task {
                        // Let the intro finish dismissing before the next sheet.
                        try? await Task.sleep(for: .milliseconds(600))
                        await addSampleDinner()
                    }
                }
            )
        }
        .task {
            await showIntroIfFirstLaunch()
            await SampleDinnerSeeder.refreshExistingSamplePhotos(in: modelContext)
            TagCleanup.runOnce(in: modelContext)
            // 2.6.0: auto tags for recipes from before 2.6.0 (or an older tagger).
            AutoTagRefresh.refreshStale(in: modelContext)
        }
        .onChange(of: recipes.count) { _, _ in
            // Recipes synced in from a device on an older build have none yet.
            AutoTagRefresh.refreshStale(in: modelContext)
        }
        .alert("Remove sample recipes?", isPresented: $isConfirmingSampleRemoval) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { removeSampleRecipes() }
        } message: {
            Text("This removes only the built-in sample dishes. Your own recipes aren't touched.")
        }
        .alert("Couldn't add the sample dinner", isPresented: Binding(get: { sampleError != nil }, set: { if !$0 { sampleError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sampleError ?? "")
        }
        .fullScreenCover(item: $cookingRecipe) { recipe in
            CookingModeView(recipe: recipe)
        }
        .sheet(item: $mealPlanRecipe) { recipe in
            AddToMealPlanSheet(recipe: recipe)
        }
        .sheet(isPresented: $isShowingAllTags) {
            AllTagsSheet(
                selected: Binding(get: { selectedTags }, set: { keys in updateFilter { $0.tags = keys } }),
                entries: { tagEntries(selected: $0, includeEmpty: true) }
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $tagEditingRecipe) { recipe in
            RecipeTagEditorSheet(recipe: recipe)
        }
        .sheet(isPresented: $isShowingArchived) {
            ArchivedRecipesView()
        }
        .sheet(isPresented: $isShowingPaywall) {
            PaywallView()
        }
        .alert(
            "Delete Recipe?",
            isPresented: Binding(
                get: { recipePendingDeletion != nil },
                set: { isPresented in if !isPresented { recipePendingDeletion = nil } }
            ),
            presenting: recipePendingDeletion
        ) { recipe in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                delete(recipe)
            }
        } message: { recipe in
            Text("This permanently deletes \u{201C}\(recipe.title)\u{201D}, including its ingredients and steps. This can't be undone.")
        }
    }

    private var navigationTitle: String {
        guard externalFilter != nil else { return "Cleaver Kitchen" }
        if filter.favoritesOnly { return String(localized: "Favorites") }
        if let course = filter.course { return course.localizedLabel }
        if filter.tags.count == 1, let key = filter.tags.first {
            return tagEntries(selected: filter.tags).first { $0.key == key }?.name ?? key
        }
        if filter.tags.count > 1 { return String(localized: "\(filter.tags.count) Tags", comment: "iPad Library title when filtering by several tags") }
        return "Cleaver Kitchen"
    }

    private var cookTogetherContext: CookTogetherContext {
        if let sample = sampleDinnerRecipes {
            var context = CookTogetherContext(recipes: sample, preselectedIDs: Set(sample.map(\.id)))
            context.opensTimelineImmediately = true
            context.presetServeAfter = 60 * 60
            context.samplePreview = true
            return context
        }
        return CookTogetherContext(recipes: unarchivedRecipes.sorted { $0.title < $1.title })
    }

    private var sampleBanner: some View {
        HStack {
            Label("Sample recipes", systemImage: "sparkles")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Remove sample recipes") { isConfirmingSampleRemoval = true }
                .font(.footnote.bold())
                .accessibilityIdentifier("remove-sample-recipes")
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    /// First launch only, and only with an empty Library: anyone who already
    /// has recipes (an update, a restored phone) never sees the intro.
    private func showIntroIfFirstLaunch() async {
        guard !hasSeenIntro else { return }
#if DEBUG
        let args = ProcessInfo.processInfo.arguments
        // UI-test launches skip it (they'd all start on the intro) unless asked.
        if args.contains(where: { $0.hasPrefix("-UITest") }), !args.contains("-UITestShowIntro") { return }
#endif
        // A reinstall (or a new iPad) starts empty while iCloud brings the
        // recipes down; give that first import a moment before deciding
        // this is a brand-new user who needs the intro / sample dinner.
        if recipes.isEmpty {
            await CloudSyncMonitor.shared.waitForInitialImport(timeout: .seconds(8))
        }
        if recipes.isEmpty {
            isShowingIntro = true
        } else {
            hasSeenIntro = true
        }
    }

    private func addSampleDinner() async {
        guard !isAddingSample else { return }
        isAddingSample = true
        defer { isAddingSample = false }
        guard let made = await SampleDinnerSeeder.addSampleDinner(in: modelContext), made.count == SampleDinner.dishes.count else {
            sampleError = String(localized: "Something went wrong saving the sample recipes. Nothing was changed.")
            ReviewPromptPolicy().recordError()
            return
        }
        hasSeenIntro = true
        sampleDinnerRecipes = made
        isShowingCookTogether = true
    }

    private func removeSampleRecipes() {
        _ = try? SampleDinner.removeAll(in: modelContext)
    }

    /// A–Z layout: letter sections under sticky headers, plus the trailing
    /// jump bar. Sections are built by `RecipeGrouping` (Core), which also
    /// owns the article-skipping, case-insensitive ordering.
    private var alphabeticalLibrary: some View {
        let sections = RecipeGrouping.sections(of: filteredRecipes, title: \.title, filingLetter: \.filingLetter, plain: plainAZ)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: rowSpacing, pinnedViews: [.sectionHeaders]) {
                    ForEach(sections) { section in
                        Section {
                            LazyVGrid(columns: columns, spacing: rowSpacing) {
                                ForEach(section.items) { recipe in
                                    recipeCell(recipe)
                                }
                            }
                            .padding(.leading)
                            // Extra gutter on the right keeps cards clear of the jump bar.
                            .padding(.trailing, 30)
                        } header: {
                            LetterSectionHeader(letter: section.letter, count: section.count)
                                .id(LetterSectionHeader.scrollID(for: section.letter))
                        }
                    }
                }
                .padding(.bottom)
            }
            .overlay(alignment: .trailing) {
                AlphabetIndexBar(letters: sections.map(\.letter)) { letter in
                    proxy.scrollTo(LetterSectionHeader.scrollID(for: letter), anchor: .top)
                }
                .padding(.trailing, 2)
            }
        }
    }

    /// One tappable card + its context menu — shared by both layouts so
    /// Set Course / Archive / Delete behave identically in each.
    @ViewBuilder
    private func recipeCell(_ recipe: Recipe) -> some View {
        NavigationLink(value: recipe) {
            RecipeCard(recipe: recipe, showsTotalTime: layout == .cookTime)
        }
        .buttonStyle(.plain)
        .hoverEffect(.lift)
        .accessibilityIdentifier("recipe-card")
        .contextMenu {
            Button {
                cookingRecipe = recipe
            } label: {
                Label("Start Cooking", systemImage: "play.fill")
            }
            .disabled((recipe.steps ?? []).isEmpty)
            Button {
                mealPlanRecipe = recipe
            } label: {
                Label("Add to Meal Plan\u{2026}", systemImage: "calendar.badge.plus")
            }
            RecipeShareActions(recipe: recipe)
            Button {
                tagEditingRecipe = recipe
            } label: {
                Label("Edit Tags\u{2026}", systemImage: "tag")
            }
            Menu {
                ForEach(RecipeCourse.allCases) { course in
                    Button {
                        setCourse(course, for: recipe)
                    } label: {
                        if recipe.effectiveCourse == course {
                            Label(course.localizedLabel, systemImage: "checkmark")
                        } else {
                            Text(course.localizedLabel)
                        }
                    }
                }
            } label: {
                Label("Set Course", systemImage: "fork.knife")
            }
            Button {
                archive(recipe)
            } label: {
                Label("Archive", systemImage: "archivebox")
            }
            Button(role: .destructive) {
                recipePendingDeletion = recipe
            } label: {
                Label("Delete Recipe", systemImage: "trash")
            }
        }
    }

    /// "All" plus one chip per course that actually has a recipe in it —
    /// no empty "Appetizer (0)" clutter for a library that doesn't have
    /// any yet. Tapping the already-selected chip clears back to "All".
    private var courseFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: String(localized: "All (\(unarchivedRecipes.count))", comment: "Library filter chip with the recipe count"), isSelected: selectedCourse == nil) {
                    updateFilter { $0.course = nil }
                }
                ForEach(RecipeCourse.allCases) { course in
                    if let count = courseCounts[course], count > 0 {
                        FilterChip(title: "\(course.localizedLabel) (\(count))", isSelected: selectedCourse == course) {
                            updateFilter { $0.course = selectedCourse == course ? nil : course }
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    /// 2.6.0: the tag row. Multi-select ("match all"): tap chips to narrow
    /// down, counts say how many recipes each would leave, selected chips
    /// come first, auto tags carry a sparkle. "Tags" opens every tag
    /// (grouped, searchable, with Manage Tags); "Clear" drops the tag filter.
    private func tagFilterBar(_ entries: [TagEntry]) -> some View {
        let bar = TagBrowser.barEntries(entries, limit: Self.visibleTagLimit)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    isShowingAllTags = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                        Text("Tags")
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.thinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows every tag")
                .accessibilityIdentifier("tag-browser-chip")
                if !selectedTags.isEmpty {
                    Button {
                        withAnimation { updateFilter { $0.tags = [] } }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "xmark")
                            Text("Clear")
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundStyle(Color.accentColor)
                        .overlay(Capsule().strokeBorder(Color.accentColor, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear Tag Filter")
                    .accessibilityIdentifier("tag-clear-chip")
                }
                ForEach(bar.visible) { entry in
                    Button {
                        withAnimation(.snappy) { toggleTag(entry.key) }
                    } label: {
                        TagCapsule(name: entry.name, isAuto: entry.isAuto, isSelected: entry.isSelected, count: entry.count)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tag-chip")
                }
                if bar.hasMore {
                    FilterChip(title: String(localized: "More\u{2026}", comment: "Library filter chip: show all tags"), isSelected: false) {
                        isShowingAllTags = true
                    }
                    .accessibilityIdentifier("tag-more-chip")
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }

    /// While searching: tags whose name matches, tap one to filter by it.
    @ViewBuilder
    private var tagSearchSuggestions: some View {
        let all = TagBrowser.entries(
            for: unarchivedRecipes.map { $0.taggedRecipe(includeAuto: showAutoTags) },
            selected: selectedTags, label: \.localizedLabel, includeEmpty: true
        )
        let hits = TagBrowser.suggestions(for: searchText, in: all)
        if !hits.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Text("Filter by tag:")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    ForEach(hits) { entry in
                        Button {
                            withAnimation {
                                updateFilter { $0.tags.insert(entry.key) }
                                searchText = ""
                            }
                        } label: {
                            TagCapsule(name: entry.name, isAuto: entry.isAuto, count: entry.totalCount)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Filters the Library by this tag")
                        .accessibilityIdentifier("tag-search-suggestion")
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
        }
    }

    private var untaggedBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(untaggedCount) recipes not categorized", comment: "Plural on the count")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Auto-Tag", action: autoTagUntaggedRecipes)
                    .font(.footnote.bold())
                Button {
                    withAnimation { untaggedBannerHiddenAt = untaggedCount }
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.leading, 6)
                .accessibilityLabel("Hide")
                .accessibilityIdentifier("untagged-banner-hide")
            }
            if let autoTagFeedback {
                Text(autoTagFeedback)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    /// Spec §11 free tier: capped at 15 recipes. `recipes` (not
    /// `filteredRecipes`) counts archived ones too — archiving isn't a way
    /// to dodge the cap.
    private func startImport(_ method: ImportMethod) {
        // Sample recipes never use up a free slot.
        if FreeTier.canAddRecipe(existingCount: FreeTier.countedRecipeCount(recipes), isPro: subscriptions.hasProAccess) {
            activeImportMethod = method
        } else {
            isShowingPaywall = true
        }
    }

    /// Reversible alternative to deleting — hides it from the grid via
    /// `filteredRecipes`; restore it from `ArchivedRecipesView` (toolbar
    /// archive icon).
    private func archive(_ recipe: Recipe) {
        recipe.isArchived = true
        try? modelContext.save()
    }

    private func delete(_ recipe: Recipe) {
        modelContext.delete(recipe)
        try? modelContext.save()
    }

    /// Lets a card set its own course right from the grid — the whole
    /// point of this menu existing is so a recipe never *has* to be opened
    /// just to categorize it.
    private func setCourse(_ course: RecipeCourse, for recipe: Recipe) {
        recipe.course = course
        try? modelContext.save()
    }

    /// Runs `CourseClassifier` over every untagged recipe's title — the
    /// bulk version of `setCourse`, for a library that had recipes in it
    /// before this feature existed. Silently leaves anything with no
    /// keyword match untagged rather than guessing.
    private func autoTagUntaggedRecipes() {
        var tagged = 0
        for recipe in unarchivedRecipes where recipe.course == nil {
            if let guessed = CourseClassifier.course(forTitle: recipe.title) {
                recipe.course = guessed
                tagged += 1
            }
        }
        if tagged > 0 {
            try? modelContext.save()
        }
        withAnimation {
            autoTagFeedback = tagged == 0
                ? String(localized: "No obvious matches — use Set Course on a card instead.")
                : String(localized: "Tagged \(tagged) recipes.", comment: "Plural on the count")
        }
        Task {
            try? await Task.sleep(for: .seconds(3))
            withAnimation { autoTagFeedback = nil }
        }
    }
}

private struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Text(title)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.thinMaterial), in: Capsule())
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

/// Sticky "A  3" header for the A–Z layout.
private struct LetterSectionHeader: View {
    let letter: String
    let count: Int

    static func scrollID(for letter: String) -> String { "library-section-\(letter)" }

    var body: some View {
        HStack(spacing: 8) {
            Text(letter)
                .font(.title3.bold())
            Text("\(count)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(.quaternary, in: Capsule())
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(String(localized: "\(letter), \(count) recipes", comment: "Library letter section; plural on the count"))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier(Self.scrollID(for: letter))
    }
}

/// Trailing A–Z scrubber (like Contacts). Only letters that have recipes
/// are passed in. Touch-down or dragging along it jumps to that letter.
private struct AlphabetIndexBar: View {
    let letters: [String]
    let onSelect: (String) -> Void

    @State private var activeLetter: String?
    @State private var accessibilityIndex = 0

    private let barWidth: CGFloat = 22
    private let maxLetterHeight: CGFloat = 17

    var body: some View {
        GeometryReader { geometry in
            let count = max(letters.count, 1)
            let letterHeight = max(1, min(maxLetterHeight, (geometry.size.height - 8) / CGFloat(count)))
            VStack(spacing: 0) {
                ForEach(letters, id: \.self) { letter in
                    Text(letter)
                        // Fixed on purpose (CK-12): the index bar fits 27 letters in
                        // the list's height, like UIKit's section index.
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(activeLetter == letter ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                        .frame(width: barWidth, height: letterHeight)
                        .background {
                            if activeLetter == letter {
                                Circle().fill(Color.accentColor)
                            }
                        }
                }
            }
            .padding(.vertical, 4)
            .background(.ultraThinMaterial, in: Capsule())
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            // The whole bar column takes the touch, not just the letters
            // capsule: on tall screens (iPad) the letters don't fill the
            // height, and taps above/below them fell through to the recipe
            // card underneath. Above the letters picks the first one,
            // below picks the last.
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        guard !letters.isEmpty else { return }
                        let capsuleTop = (geometry.size.height - (CGFloat(count) * letterHeight + 8)) / 2
                        let index = Int(((value.location.y - capsuleTop - 4) / letterHeight).rounded(.down))
                        select(letters[min(max(index, 0), letters.count - 1)])
                    }
                    .onEnded { _ in activeLetter = nil }
            )
        }
        .frame(width: barWidth + 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Alphabet index")
        .accessibilityValue(letters.indices.contains(accessibilityIndex) ? letters[accessibilityIndex] : "")
        .accessibilityAdjustableAction { direction in
            let next = accessibilityIndex + (direction == .increment ? 1 : -1)
            guard letters.indices.contains(next) else { return }
            accessibilityIndex = next
            onSelect(letters[next])
        }
        .accessibilityIdentifier("library-index-bar")
    }

    private func select(_ letter: String) {
        guard letter != activeLetter else { return }
        activeLetter = letter
        UISelectionFeedbackGenerator().selectionChanged()
        onSelect(letter)
    }
}

/// Every card is the same height regardless of its content: a fixed 4:3
/// image tile (photo or placeholder) over a title block that always
/// reserves two lines. That keeps image rows aligned and the gap between
/// rows uniform whether a title runs one line or two.
private struct RecipeCard: View {
    let recipe: Recipe
    var showsTotalTime = false

    private let imageShape = RoundedRectangle(cornerRadius: 12)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            imageShape
                .fill(.quaternary)
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay {
                    if let imageData = recipe.heroImage, let uiImage = UIImage(data: imageData) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "fork.knife")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if recipe.isSampleRecipe {
                        Text("Sample")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.accentColor, in: Capsule())
                            .padding(6)
                            .accessibilityLabel("Sample recipe")
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if recipe.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                            .padding(5)
                            .background(.black.opacity(0.5), in: Circle())
                            .padding(5)
                            .accessibilityLabel("Favorite")
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    // Lives on the image (not as a third text line) so it
                    // can't change the card's height.
                    if recipe.timesCooked > 0 {
                        Text("Cooked \(recipe.timesCooked)\u{00D7}")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(5)
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .accessibilityLabel(String(localized: "Cooked \(recipe.timesCooked) times", comment: "Plural on the count"))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if showsTotalTime, let total = LibrarySorting.totalMinutes(prep: recipe.prepMinutes, cook: recipe.cookMinutes) {
                        Text(CookPlanStyle.duration(total * 60))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(5)
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    }
                }
                .clipShape(imageShape)

            ExpandableTitleText(
                title: recipe.title,
                lineLimit: 2,
                font: .subheadline.weight(.semibold),
                reservesSpace: true
            )
            .foregroundStyle(.primary)
        }
        .contentShape(Rectangle())
    }
}

#Preview {
    NavigationStack {
        LibraryView()
    }
    .modelContainer(for: [Recipe.self, Ingredient.self, Step.self], inMemory: true)
    .environmentObject(SubscriptionManager())
    .environmentObject(CookPlanSession())
    .environmentObject(TimerStore())
}
