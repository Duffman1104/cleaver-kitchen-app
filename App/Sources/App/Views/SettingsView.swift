import Intents
import Core
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Query(sort: \Recipe.createdAt) private var recipes: [Recipe]
    @AppStorage("useMetricUnits") private var useMetricUnits = false
    @AppStorage("voiceControlEnabled") private var voiceControlEnabled = false
    @AppStorage(LibraryLayout.plainAZKey) private var plainAZ = false
    @State private var isShowingIntro = false
    @State private var rememberedAisleCount = 0
    @AppStorage(ImportCoordinator.xThirdPartyFallbackKey) private var xImportUseFxTwitter = false
    // See RootView for why this is a raw String rather than
    // `@AppStorage(_:) var x = AppearanceMode.system` directly.
    @AppStorage("appearanceMode") private var appearanceModeRawValue = AppearanceMode.system.rawValue
    @Environment(\.modelContext) private var modelContext
    @State private var isShowingPaywall = false
    @State private var isShowingBackupImporter = false
    @State private var restoreFeedback: String?
    @State private var isConfirmingSampleRemoval = false
    @State private var isShowingOfferCodeSheet = false
    @EnvironmentObject private var cloudSync: CloudSyncMonitor

    private var appearanceModeBinding: Binding<AppearanceMode> {
        Binding(
            get: { AppearanceMode(rawValue: appearanceModeRawValue) ?? .system },
            set: { appearanceModeRawValue = $0.rawValue }
        )
    }

    /// The built-in sample recipes aren't part of the user's library.
    private var exportableRecipes: [Recipe] { recipes.filter { !$0.isSampleRecipe } }

    /// CK-11: the backup now carries recipe photos, so it's written only when
    /// Export is tapped (it used to be re-encoded and re-written to disk on
    /// every Settings redraw, which photos would make slow).
    private func writeExportFile() -> URL? {
        let mine = exportableRecipes
        guard !mine.isEmpty, let data = try? RecipeExporter.jsonData(for: mine) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Cleaver Recipes.json")
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    /// "Cleaver Kitchen 2.1.5 (22)", read from the bundle so it always matches
    /// the installed build (CFBundleShortVersionString / CFBundleVersion).
    static let supportEmail = "support@cleaverkitchen.com"

    /// Prefilled with the version/build and iOS version so a bug report says what it's about.
    static var feedbackURL: URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: "Cleaver Kitchen feedback"),
            URLQueryItem(name: "body", value: "\n\n\u{2014}\n\(appVersionLine) \u{00B7} iOS \(UIDevice.current.systemVersion) \u{00B7} \(UIDevice.current.model)"),
        ]
        return components.url
    }

    static var appVersionLine: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "Cleaver Kitchen \(version) (\(build))"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Image(systemName: cloudSync.isOn ? "checkmark.icloud" : "icloud.slash")
                        .foregroundStyle(cloudSync.isOn ? .green : .secondary)
                        .accessibilityHidden(true)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("iCloud Sync")
                        Text(cloudSync.summary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("settings-icloud-status")
            } header: {
                Text("iCloud")
            } footer: {
                Text("Your recipes, meal plans, and shopping list are saved in your own iCloud account, so they're the same on your iPhone and iPad and come back if you delete and reinstall the app. Free for everyone. Cleaver Kitchen has no servers and can't see your data.")
            }
            .task { await cloudSync.refreshAccount() }
            SiriSettingsSection()
            Section("Appearance") {
                Picker("Appearance", selection: appearanceModeBinding) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }
            Section {
                // Fix & Polish 3.18: a choice, not an on/off.
                Picker("Units", selection: $useMetricUnits) {
                    Text("US").tag(false)
                    Text("Metric").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settings-units")
            } header: {
                Text("Units")
            } footer: {
                Text("Changes how ingredient amounts are shown: cups, ounces, and pounds, or millilitres and grams.")
            }
            Section {
                Toggle("Plain A\u{2013}Z", isOn: $plainAZ)
                    .accessibilityIdentifier("settings-plain-az")
            } header: {
                Text("Library")
            } footer: {
                Text(plainAZ
                    ? "Recipes are filed by the first letter of their title exactly as shown."
                    : "Smart filing skips words like \u{201C}The,\u{201D} \u{201C}Easy,\u{201D} or \u{201C}Crock-Pot\u{201D} so \u{201C}Crock-Pot Breakfast Casserole\u{201D} is under B. You can also pick a letter for any recipe on its page. Turn on Plain A\u{2013}Z to file by the first letter instead.")
            }
            Section {
                Toggle("Voice Control", isOn: $voiceControlEnabled)
                    .accessibilityIdentifier("settings-voice-control")
            } header: {
                Text("Cooking Mode")
            } footer: {
                // Fix & Polish 3.19: exactly the commands VoiceControlManager understands.
                Text("Hands-free while cooking. Say \u{201C}Next\u{201D} or \u{201C}Back\u{201D} to move between steps, \u{201C}Read\u{201D} to hear the current step, \u{201C}Read ingredients\u{201D} to hear the ingredient list, and \u{201C}Timer\u{201D} to start the step\u{2019}s timer. Uses the microphone only while Cooking Mode is open.")
            }
            Section {
                NavigationLink("Pantry Staples") {
                    PantryStaplesView()
                }
                if rememberedAisleCount > 0 {
                    Button("Forget My Aisle Choices (\(rememberedAisleCount))") {
                        AisleMemory.forgetAll()
                        rememberedAisleCount = 0
                    }
                    .accessibilityIdentifier("settings-forget-aisles")
                }
            } header: {
                Text("Shopping")
            } footer: {
                Text("Pantry staples are left off the shopping list. When you move an item to a different aisle (touch and hold it), Cleaver Kitchen remembers that for next time on this device.")
            }
            .onAppear { rememberedAisleCount = AisleMemory.all().count }
            Section {
                Toggle("Read Long X Posts & Photos via fxtwitter.com", isOn: $xImportUseFxTwitter)
                    .accessibilityIdentifier("settings-x-fxtwitter")
            } header: {
                Text("Importing")
            } footer: {
                Text("Importing an X post link reads it from X directly, which only returns the first part of long posts and never includes the post's photo. Turn this on to fetch long posts in full, and their photos, from fxtwitter.com, a third-party service \u{2014} it will see the post's author and ID (and your IP address). Off by default. (Importing from the in-app browser always includes the photo.)")
            }
            Section {
                Button("Try a sample dinner") { AppIntentBridge.shared.pendingSampleMenu = .dinner }
                    .accessibilityIdentifier("settings-try-sample-dinner")
                Button("Try a Thanksgiving dinner") { AppIntentBridge.shared.pendingSampleMenu = .thanksgiving }
                    .accessibilityIdentifier("settings-try-thanksgiving")
            } header: {
                Text("Sample Menus")
            } footer: {
                Text("Adds built-in sample dishes and opens them in Cook Together. Samples don't count toward your recipes.")
            }
            if recipes.contains(where: \.isSampleRecipe) {
                Section {
                    Button("Remove sample recipes", role: .destructive) { isConfirmingSampleRemoval = true }
                        .accessibilityIdentifier("settings-remove-sample-recipes")
                } footer: {
                    Text("Removes the built-in sample dishes (sample dinner and Thanksgiving). Your own recipes aren't touched.")
                }
            }
            Section {
                if !exportableRecipes.isEmpty {
                    Button {
                        if let url = writeExportFile() {
                            SharePresenter.presentShareSheet(items: [url])
                        } else {
                            restoreFeedback = String(localized: "Couldn\u{2019}t create the backup file. Try again.")
                        }
                    } label: {
                        Label("Export All Recipes", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("settings-export-all")
                } else {
                    Text("No recipes to export yet.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Export")
            } footer: {
                Text("Saves everything in your library \u{2014} ingredients, steps, notes, ratings and photos \u{2014} as a single JSON file you can back up or move elsewhere.")
            }
            Section {
                Button {
                    restoreFeedback = nil
                    isShowingBackupImporter = true
                } label: {
                    Label("Import Backup", systemImage: "tray.and.arrow.down")
                }
                if let restoreFeedback {
                    Text(restoreFeedback)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Restore")
            } footer: {
                Text("Reload recipes from a JSON file exported by Cleaver Kitchen — handy if you deleted some by mistake or reinstalled the app. Photos come back too, from backups made with this version or later.")
            }
            Section {
                Button {
                    isShowingIntro = true
                } label: {
                    Label("How Cleaver Kitchen works", systemImage: "questionmark.circle")
                }
                .accessibilityIdentifier("settings-how-it-works")
                // Fix & Polish 3.16: Send Feedback (same address as the App Store page / marketing).
                if let feedbackURL = Self.feedbackURL {
                    Link(destination: feedbackURL) {
                        Label("Send Feedback", systemImage: "envelope")
                    }
                    .accessibilityIdentifier("settings-send-feedback")
                }
            } header: {
                Text("Help")
            } footer: {
                Text("Questions, bugs, or ideas: \(Self.supportEmail)")
            }
            Section("Subscription") {
                if subscriptions.hasProAccess {
                    Label("Cleaver Kitchen Pro — thank you!", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                } else {
                    Text("Cleaver Kitchen Free — up to 15 recipes")
                        .foregroundStyle(.secondary)
                    Button("Upgrade to Cleaver Kitchen Pro") {
                        isShowingPaywall = true
                    }
                    Button("Redeem Offer Code") {
                        isShowingOfferCodeSheet = true
                    }
                    .accessibilityIdentifier("settings-redeem-offer-code")
                }
            }
            Section {
                Text(Self.appVersionLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .contextMenu {
                        Button {
                            UIPasteboard.general.string = Self.appVersionLine
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                    }
                    .accessibilityIdentifier("settings-app-version")
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Settings")
        .alert("Remove sample recipes?", isPresented: $isConfirmingSampleRemoval) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { _ = try? SampleDinner.removeAll(in: modelContext) }
        } message: {
            Text("This removes only the built-in sample dishes. Your own recipes aren't touched.")
        }
        .fullScreenCover(isPresented: $isShowingIntro) {
            IntroView(onFinish: { isShowingIntro = false }, onTrySampleDinner: nil)
        }
        .sheet(isPresented: $isShowingPaywall) {
            PaywallView()
        }
        .offerCodeRedemption(isPresented: $isShowingOfferCodeSheet) { _ in
            Task { await subscriptions.refreshEntitlements() }
        }
        .fileImporter(isPresented: $isShowingBackupImporter, allowedContentTypes: [.json]) { result in
            restoreBackup(from: result)
        }
    }

    /// `.fileImporter`'s URL points at a security-scoped resource outside
    /// the app's own sandbox — has to be bracketed with
    /// start/stopAccessingSecurityScopedResource or reading it fails.
    private func restoreBackup(from result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            restoreFeedback = String(localized: "Couldn't read that file: \(error.localizedDescription)")
        case .success(let url):
            let didStartAccessing = url.startAccessingSecurityScopedResource()
            defer { if didStartAccessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let outcome = try RecipeBackupImporter.recipes(fromJSON: data, existing: recipes)
                // Same free cap as `LibraryView.startImport` (`recipes`
                // includes archived ones). Simplest consistent rule: restore
                // as many as fit under the cap, say how many were left out.
                let allowed = FreeTier.allowedCount(
                    adding: outcome.imported.count,
                    existingCount: FreeTier.countedRecipeCount(recipes),
                    isPro: subscriptions.hasProAccess
                )
                let toInsert = Array(outcome.imported.prefix(allowed))
                let leftOut = outcome.imported.count - toInsert.count
                toInsert.forEach(modelContext.insert)
                try modelContext.save()

                let count = toInsert.count
                var message = String(localized: "Restored \(count) recipes.", comment: "Plural on the count")
                if leftOut > 0 {
                    let limit = FreeTier.recipeLimit
                    message += " " + String(localized: "\(leftOut) more weren't restored because the free plan holds \(limit) recipes \u{2014} upgrade to Cleaver Kitchen Pro to restore them all.")
                    if count == 0 { isShowingPaywall = true }
                }
                if !outcome.skippedDuplicateTitles.isEmpty {
                    let skipped = outcome.skippedDuplicateTitles.count
                    message += " " + String(localized: "Skipped \(skipped) already in your library.")
                }
                restoreFeedback = message
            } catch let ImportError.malformedData(message) {
                restoreFeedback = L10n.reviewNotice(message)
            } catch {
                restoreFeedback = String(localized: "Couldn't restore that backup: \(error.localizedDescription)")
            }
        }
    }
}

/// 2.5.0: "Use with Siri" row. Asks for permission if not yet answered,
/// otherwise opens Cleaver's page in Settings so it can be changed.
private struct SiriSettingsSection: View {
    @State private var status = INPreferences.siriAuthorizationStatus()
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Button {
                if status == .notDetermined {
                    INPreferences.requestSiriAuthorization { new in
                        Task { @MainActor in status = new; SiriSetup.refreshPhrases() }
                    }
                } else if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                LabeledContent("Use with Siri", value: label)
            }
        } footer: {
            Text("Say \u{201C}Add milk and eggs to my Cleaver list\u{201D} or \u{201C}What\u{2019}s on my Cleaver list?\u{201D}")
        }
        .onAppear { status = INPreferences.siriAuthorizationStatus() }
    }

    private var label: String {
        switch status {
        case .authorized: String(localized: "On", comment: "A setting is on (iCloud sync, Siri)")
        case .denied, .restricted: String(localized: "Off", comment: "Siri setting is off")
        default: String(localized: "Set Up", comment: "Siri setting: not set up yet")
        }
    }
}
