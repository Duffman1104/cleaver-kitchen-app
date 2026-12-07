import Core
import SwiftData
import SwiftUI

/// Step (c): the plan running live. Highlights what to do now and what's next,
/// counts down to the next step / serve time, and lets the cook tick steps off.
/// Timers for timed steps are started automatically by `CookPlanSession`.
struct CookPlanLiveView: View {
    @EnvironmentObject private var session: CookPlanSession
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingStop = false
    @Query private var recipes: [Recipe]

    var body: some View {
        NavigationStack {
            Group {
                if let plan = session.plan {
                    content(plan)
                } else {
                    ContentUnavailableView("No Cook Plan Running", systemImage: "flame")
                }
            }
            .navigationTitle("Cooking Together")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Minimize") { dismiss() }
                }
                if let plan = session.plan {
                    ToolbarItem(placement: .primaryAction) {
                        CookPlanShareMenu(plan: plan, title: CookPlanShare.localizedTitle(dishIDs: plan.dishes.map(\.id)))
                    }
                }
                ToolbarItem(placement: .destructiveAction) {
                    if session.isComplete {
                        // The end of the plan: finishing counts the session
                        // (sample nudge, review prompt), stopping early doesn't.
                        Button("Finish") { finish() }
                            .fontWeight(.semibold)
                            .accessibilityIdentifier("finish-cook-plan-toolbar")
                    } else {
                        Button("Stop", role: .destructive) { isConfirmingStop = true }
                            .accessibilityIdentifier("stop-cook-plan")
                    }
                }
            }
            .confirmationDialog("Stop the cook plan?", isPresented: $isConfirmingStop, titleVisibility: .visible) {
                Button("Stop Plan", role: .destructive) {
                    session.stop()
                    dismiss()
                }
                Button("Keep Cooking", role: .cancel) {}
            } message: {
                Text("Timers this plan started will be cancelled.")
            }
        }
        .keepScreenAwake()
    }

    private func stepIngredients(for item: CookPlanItem) -> [Ingredient] {
        guard let recipe = recipes.first(where: { $0.id == item.dishID }),
              let index = CookingModeHelpers.recipeStepIndex(forPlanStepText: item.stepText, planIndex: item.stepIndex, in: recipe)
        else { return [] }
        return CookingModeHelpers.matchedStepIngredients(forStepIndex: index, in: recipe)
    }

    private func finish() {
        session.finish()
        dismiss()
    }

    @ViewBuilder
    private func content(_ plan: CookPlan) -> some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    statusCard(plan)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                Section("Full timeline") {
                    ForEach(plan.items) { item in
                        let state = session.state(of: item)
                        Button {
                            session.toggleDone(item)
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: state == .done ? "checkmark.circle.fill" : (state == .current ? "flame.fill" : "circle"))
                                    .foregroundStyle(state == .current ? Color.orange : .secondary)
                                    .padding(.top, 8)
                                CookPlanRow(item: item, state: state, serveTime: plan.serveTime)
                            }
                            // Whole row toggles, including the blank space
                            // under the check circle (plain buttons only
                            // hit-test drawn pixels).
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("cook-plan-row")
                        .accessibilityValue(state == .done ? String(localized: "Done") : (state == .current ? String(localized: "In progress") : ""))
                        .accessibilityHint("Marks this step done or not done")
                        .id(item.id)
                    }
                }
            }
            .onChange(of: session.currentItems.first?.id) { _, id in
                if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
            }
        }
    }

    @ViewBuilder
    private func statusCard(_ plan: CookPlan) -> some View {
        let now = session.now
        VStack(alignment: .leading, spacing: 12) {
            if session.isPastServeTime {
                Label("Serve time — enjoy!", systemImage: "fork.knife")
                    .font(.title2.bold())
            } else if !session.hasStartedCooking {
                Text("Start cooking at \(CookPlanStyle.clock(plan.cookingStartTime))")
                    .font(.title2.bold())
                Text("in \(CookPlanStyle.countdown(plan.cookingStartTime.timeIntervalSince(now)))")
                    .font(.title3.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text("Serve at \(CookPlanStyle.clock(plan.serveTime))")
                    .font(.headline)
                Text("\(CookPlanStyle.countdown(plan.serveTime.timeIntervalSince(now))) to go")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if session.isComplete {
                VStack(alignment: .leading, spacing: 8) {
                    Text(session.isPastServeTime ? "That's the whole plan. Tap Finish when you've served." : "Every step is ticked off. Nice work!")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        finish()
                    } label: {
                        Label("Finish Cooking", systemImage: "checkmark.seal.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("finish-cook-plan")
                }
            }

            if session.wasShiftedAtStart {
                Label("Serve time was too soon, so the plan was moved later to start now.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            ForEach(session.currentItems) { item in
                VStack(alignment: .leading, spacing: 6) {
                    Text("NOW").font(.caption.weight(.heavy)).foregroundStyle(CookPlanStyle.color(forDishAt: item.dishIndex))
                    CookPlanRow(item: item, state: .current, serveTime: plan.serveTime)
                    InlineStepIngredients(ingredients: stepIngredients(for: item))
                    HStack {
                        Text("\(CookPlanStyle.countdown(item.end.timeIntervalSince(now))) left")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Done") { session.toggleDone(item) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                .padding(10)
                .background(CookPlanStyle.color(forDishAt: item.dishIndex).opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("cook-plan-current-step")
            }

            if let next = session.nextItem {
                VStack(alignment: .leading, spacing: 6) {
                    Text("NEXT · in \(CookPlanStyle.countdown(next.start.timeIntervalSince(now)))")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(.secondary)
                    CookPlanRow(item: next, state: .next, serveTime: plan.serveTime)
                    InlineStepIngredients(ingredients: stepIngredients(for: next), compact: true)
                }
                .padding(10)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("cook-plan-next-step")
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
        .padding(.vertical, 4)
    }
}

/// Floating pill shown over the tab bar while a plan is running but the live
/// screen is minimized.
struct CookPlanRunningPill: View {
    @EnvironmentObject private var session: CookPlanSession

    private func pillAccessibilityLabel(plan: CookPlan) -> String {
        if let current = session.currentItems.first {
            let dishName = current.dishName
            let stepNumber = current.stepIndex + 1
            return String(localized: "\(dishName), step \(stepNumber)")
        }
        if let next = session.nextItem {
            let dishName = next.dishName
            return String(localized: "Next \(dishName)", comment: "Cook Together: the next dish to start")
        }
        let serveTime = CookPlanStyle.clock(plan.serveTime)
        return String(localized: "Cook plan, serve \(serveTime)")
    }

    var body: some View {
        if session.isRunning, !session.isShowingLive, let plan = session.plan {
            Button {
                session.isShowingLive = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "flame.fill")
                    if let current = session.currentItems.first {
                        Text("\(current.dishName): step \(current.stepIndex + 1)")
                    } else if let next = session.nextItem {
                        Text("Next \(CookPlanStyle.clock(next.start)): \(next.dishName)")
                    } else {
                        Text("Cook plan · serve \(CookPlanStyle.clock(plan.serveTime))")
                    }
                }
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .accessibilityLabel(pillAccessibilityLabel(plan: plan))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.orange, in: Capsule())
                .foregroundStyle(.white)
                .shadow(radius: 3, y: 1)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 58)
            .accessibilityIdentifier("cook-plan-pill")
        }
    }
}
