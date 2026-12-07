import Core
import SwiftUI

/// Step (b): the combined timeline for the chosen dishes, worked backward from
/// the serve time, with the "Start cooking at" headline and the Start button.
struct CookPlanTimelineView: View {
    let dishes: [CookPlanDishInput]
    @Binding var serveTime: Date

    @EnvironmentObject private var timerStore: TimerStore
    @EnvironmentObject private var session: CookPlanSession
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @State private var isShowingPaywall = false
    @Environment(\.dismiss) private var dismiss
    @State private var grouping: Grouping = .byTime
    @State private var isConfirmingReplace = false

    private enum Grouping: String, CaseIterable, Identifiable {
        case byTime
        case byDish
        var id: String { rawValue }
        var label: LocalizedStringKey {
            switch self {
            case .byTime: "By time"
            case .byDish: "By dish"
            }
        }
    }

    private let planner = CookPlanner()
    private var plan: CookPlan { planner.plan(dishes: dishes, serveTime: serveTime) }

    var body: some View {
        let plan = plan
        let earliest = planner.earliestServeTime(now: Date(), dishes: dishes)
        List {
            Section {
                header(plan: plan, earliest: earliest)
            }

            Section {
                Picker("Grouping", selection: $grouping) {
                    ForEach(Grouping.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            switch grouping {
            case .byTime:
                Section("Timeline") {
                    ForEach(plan.items) { CookPlanRow(item: $0, serveTime: plan.serveTime) }
                }
            case .byDish:
                ForEach(plan.dishes) { dish in
                    Section {
                        ForEach(plan.items.filter { $0.dishIndex == dish.dishIndex }) {
                            CookPlanRow(item: $0, showDishName: false, serveTime: plan.serveTime)
                        }
                    } header: {
                        HStack {
                            Circle().fill(CookPlanStyle.color(forDishAt: dish.dishIndex)).frame(width: 10, height: 10)
                            Text(dish.name)
                            Spacer()
                            Text("\(CookPlanStyle.clock(dish.start)) – \(CookPlanStyle.clock(dish.finish))")
                        }
                    }
                }
            }
        }
        .navigationTitle("Cook Timeline")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                CookPlanShareMenu(plan: plan, title: CookPlanShare.localizedTitle(dishIDs: dishes.map(\.id)))
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                if session.isRunning { isConfirmingReplace = true } else { begin() }
            } label: {
                Label("Start Cook Plan", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("start-cook-plan")
            .disabled(plan.isEmpty)
            .padding()
            .background(.bar)
        }
        .sheet(isPresented: $isShowingPaywall) {
            PaywallView()
        }
        .confirmationDialog("A cook plan is already running.", isPresented: $isConfirmingReplace, titleVisibility: .visible) {
            Button("Replace It", role: .destructive) { begin() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its timers will be stopped.")
        }
    }

    @ViewBuilder
    private func header(plan: CookPlan, earliest: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if plan.hasMakeAhead {
                Label("Make ahead: start \(CookPlanStyle.dayClock(plan.startTime, serve: plan.serveTime))", systemImage: "moon.zzz")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.indigo)
                    .accessibilityIdentifier("make-ahead-start")
            }
            Text("Start cooking at \(CookPlanStyle.clock(plan.cookingStartTime))")
                .font(.title2.bold())
                .accessibilityIdentifier("start-cooking-at")
            HStack {
                Label("Serve at \(CookPlanStyle.clock(plan.serveTime))", systemImage: "fork.knife")
                Spacer()
                Text(CookPlanStyle.duration(Int(plan.cookingDuration)))
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)

            DatePicker("Serve time", selection: $serveTime, displayedComponents: [.date, .hourAndMinute])
                .font(.subheadline)

            if plan.cookingStartTime < Date() {
                Label("That's earlier than possible. Earliest serve time is \(CookPlanStyle.clock(earliest)); starting now will shift the plan later.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if plan.finishSpread >= 60 {
                Label("Two dishes end with a hands-on step, so one finishes about \(CookPlanStyle.duration(Int(plan.finishSpread))) before the other.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            FlowLayout(spacing: 8) {
                ForEach(plan.dishes) { dish in
                    HStack(spacing: 6) {
                        Circle().fill(CookPlanStyle.color(forDishAt: dish.dishIndex)).frame(width: 8, height: 8)
                        Text(dish.name).font(.caption)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.thinMaterial, in: Capsule())
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func begin() {
        // Start-time guard (defense in depth) for free users with 3+ dishes.
        guard CookPlanLimits.allows(dishCount: dishes.count, isPro: subscriptions.hasProAccess) else {
            isShowingPaywall = true
            return
        }
        session.start(plan: plan, timerStore: timerStore)
        // The picker sheet is presented from Library / Meal Plan while the
        // live screen is presented from RootView, so close the sheet first;
        // its onDismiss then presents the live screen.
        session.requestLivePresentation()
        NotificationCenter.default.post(name: .cookTogetherDidStart, object: nil)
    }
}

extension Notification.Name {
    /// Posted when a cook plan starts so presenting sheets can close themselves.
    static let cookTogetherDidStart = Notification.Name("CleaverCookTogetherDidStart")
}
