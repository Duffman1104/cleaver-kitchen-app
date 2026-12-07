import AVFoundation
import Core
import SwiftUI
import UIKit

/// Spec §5.4 Cooking Mode — picks a pose layout via `DevicePoseLayoutEngine`.
/// Regular iPhone uses the standard single column; Duo poses use laptop /
/// flat / closed layouts. Hinge observation (iOS 27.1+) drives live pose;
/// DEBUG builds can still force a pose from the toolbar menu.
struct CookingModeView: View {
    @Bindable var recipe: Recipe
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var timerStore: TimerStore
    @AppStorage("voiceControlEnabled") private var voiceControlEnabled = false
    @StateObject private var voiceControl = VoiceControlManager()
    @State private var speechSynthesizer = AVSpeechSynthesizer()
    @State private var currentStepIndex = 0
    /// Set when the cook taps Done on the last step, so a prompt can fire
    /// after this screen has dismissed — never mid-cook or on an early exit.
    @State private var finishedOnClose = false
    @State private var poseSnapshot = DevicePoseSnapshot.empty
#if DEBUG
    @State private var debugPoseTick = 0
#endif

    private var steps: [Step] {
        CookingModeHelpers.sortedSteps(for: recipe)
    }

    private var activePose: DevicePose {
#if DEBUG
        _ = debugPoseTick
#endif
        return DevicePoseLayoutEngine.current(
            horizontalSizeClass: horizontalSizeClass,
            snapshot: poseSnapshot
        )
    }

    var body: some View {
        NavigationStack {
            // 2.6.0 (36): running timers stay in view, big, above every pose
            // layout (they used to vanish once a chip was tapped). A plain
            // VStack, not `.safeAreaInset`: the inset left an empty band
            // under the bar above the step's scroll view.
            VStack(spacing: 0) {
                ActiveTimersBar(store: timerStore, recipeTitle: recipe.title)
                poseContent
            }
                // Fresh view tree per pose: the outer and inner layouts never
                // reuse each other's (wrong-size) layers after fold / unfold.
                .id(activePose)
                // Lets UI tests assert which pose layout is on screen.
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("cooking-layout-\(activePose.rawValue)")
                .expandableRecipeNavigationTitle(recipe.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") {
                            finishedOnClose = !steps.isEmpty && currentStepIndex == steps.count - 1
                            dismiss()
                        }
                            .keyboardShortcut(.cancelAction)
                    }
                }
#if DEBUG
                .modifier(DebugPoseMenu(tick: $debugPoseTick))
#endif
        }
        .modifier(CookingKeyboardShortcuts(
            currentStepIndex: $currentStepIndex,
            stepCount: steps.count,
            startTimer: { handleVoiceCommand(.startTimer) }
        ))
        // Track the real container on every OS / SDK so a late hinge event
        // can't leave the outer layout on the inner screen (or vice versa).
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            if poseSnapshot.containerSize != size { poseSnapshot.containerSize = size }
        }
        .cleaverOnHingePoseChange($poseSnapshot)
        .cleaverSampleReservedRegions($poseSnapshot)
        .keepScreenAwake() // spec §5.4
        // 2.6.0 (36): "Timer Done" card over Cooking Mode (a full-screen
        // cover, so the app-wide one underneath can't be seen).
        .timerDoneOverlay(timerStore)
        .onAppear {
            voiceControl.onCommand = handleVoiceCommand
        }
        .onDisappear {
            if voiceControl.isListening { voiceControl.stopListening() }
            if finishedOnClose {
                finishedOnClose = false
                ReviewPromptSignal.postFinishedCooking()
            }
        }
    }

    @ViewBuilder
    private var poseContent: some View {
        let voice: AnyView? = voiceControlEnabled
            ? AnyView(VoiceControlBar(voiceControl: voiceControl))
            : nil

        switch activePose {
        case .standard where PadLayout.isWide(horizontalSizeClass):
            PadCookingView(
                recipe: recipe,
                steps: steps,
                currentStepIndex: $currentStepIndex,
                timerStore: timerStore,
                voiceBar: voice
            )
        case .standard:
            StandardCookingLayout(
                recipe: recipe,
                steps: steps,
                currentStepIndex: $currentStepIndex,
                timerStore: timerStore,
                voiceBar: voice
            )
        case .laptopFolded:
            LaptopPoseCookingView(
                recipe: recipe,
                steps: steps,
                currentStepIndex: $currentStepIndex,
                timerStore: timerStore,
                voiceBar: voice
            )
        case .flatOpen:
            FlatOpenCookingView(
                recipe: recipe,
                steps: steps,
                currentStepIndex: $currentStepIndex,
                timerStore: timerStore,
                voiceBar: voice
            )
        case .closedOuterDisplay:
            ClosedOuterCookingView(
                recipe: recipe,
                steps: steps,
                currentStepIndex: $currentStepIndex,
                timerStore: timerStore,
                voiceBar: voice
            )
        }
    }

    private func handleVoiceCommand(_ command: VoiceCommand) {
        switch command {
        case .next:
            currentStepIndex = min(steps.count - 1, currentStepIndex + 1)
        case .back:
            currentStepIndex = max(0, currentStepIndex - 1)
        case .startTimer:
            guard steps.indices.contains(currentStepIndex), let timer = steps[currentStepIndex].timers.first else { return }
            let stepNumber = currentStepIndex + 1
            timerStore.start(
                label: String(localized: "\(recipe.title) — Step \(stepNumber)", comment: "Timer label: recipe name and step number"),
                seconds: timer.seconds,
                source: .cookingMode,
                recipeTitle: recipe.title,
                detail: steps[currentStepIndex].text
            )
        case .readStep:
            guard steps.indices.contains(currentStepIndex) else { return }
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.duckOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            speechSynthesizer.speak(L10n.utterance(steps[currentStepIndex].text))
        case .readIngredients:
            let lines = (recipe.ingredients ?? [])
                .sorted { $0.order < $1.order }
                .map { $0.originalText.isEmpty ? $0.item : $0.originalText }
                .filter { !$0.isEmpty }
            guard !lines.isEmpty else { return }
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.duckOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            speechSynthesizer.stopSpeaking(at: .immediate)
            speechSynthesizer.speak(L10n.utterance(String(localized: "Ingredients.", comment: "Spoken before reading the ingredient list") + " " + lines.joined(separator: ". ")))
        }
    }
}

/// Spec §5.4 "Regular iPhone (fallback)" — single column with step
/// highlighting and timers. Production default on non-Duo (nil hinge).
private struct StandardCookingLayout: View {
    let recipe: Recipe
    let steps: [Step]
    @Binding var currentStepIndex: Int
    @ObservedObject var timerStore: TimerStore
    var voiceBar: AnyView?

    var body: some View {
        VStack(spacing: 0) {
            if steps.indices.contains(currentStepIndex) {
                let step = steps[currentStepIndex]
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        CookingStepHeader(
                            stepIndex: currentStepIndex,
                            stepCount: steps.count,
                            text: step.text,
                            nextText: currentStepIndex + 1 < steps.count ? steps[currentStepIndex + 1].text : nil
                        )
                        InlineStepIngredients(ingredients: CookingModeHelpers.matchedStepIngredients(forStepIndex: currentStepIndex, in: recipe))
                        CookingTimerRow(
                            step: step,
                            recipeTitle: recipe.title,
                            stepNumber: currentStepIndex + 1,
                            timerStore: timerStore
                        )
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                if let voiceBar {
                    voiceBar
                        .padding(.horizontal)
                        .padding(.top, 8)
                }
                CookingNavButtons(
                    canGoBack: currentStepIndex > 0,
                    canGoForward: currentStepIndex < steps.count - 1,
                    knuckleSized: false,
                    onBack: { currentStepIndex = max(0, currentStepIndex - 1) },
                    onForward: { currentStepIndex = min(steps.count - 1, currentStepIndex + 1) }
                )
                .padding()
            } else {
                ContentUnavailableView("No Steps", systemImage: "list.bullet")
            }
        }
    }
}

/// Hold-to-talk mic button, per spec §5.4's "hold-to-listen affordance."
private struct VoiceControlBar: View {
    @ObservedObject var voiceControl: VoiceControlManager
    @State private var isPressing = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: voiceControl.isListening ? "mic.fill" : "mic")
                .font(.title2)
                .foregroundStyle(voiceControl.isListening ? .white : .accentColor)
                .padding(14)
                .background(voiceControl.isListening ? AnyShapeStyle(.red) : AnyShapeStyle(.thinMaterial), in: Circle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            guard !isPressing else { return }
                            isPressing = true
                            voiceControl.startListening()
                        }
                        .onEnded { _ in
                            isPressing = false
                            voiceControl.stopListening()
                        }
                )
                // Hold-to-talk can't be performed with VoiceOver; double-tap
                // starts listening and a second double-tap stops it.
                .accessibilityElement()
                .accessibilityLabel(voiceControl.isListening ? "Stop listening" : "Talk to Cleaver Kitchen")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction {
                    if voiceControl.isListening {
                        voiceControl.stopListening()
                    } else {
                        voiceControl.startListening()
                    }
                }

            if let errorMessage = voiceControl.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else {
                Text(voiceControl.isListening ? "Listening\u{2026}" : "Hold to talk: \u{201C}next\u{201D}, \u{201C}back\u{201D}, \u{201C}timer\u{201D}, \u{201C}read\u{201D}, \u{201C}read ingredients\u{201D}")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

#if DEBUG
/// DEBUG-only toolbar menu to force a Cooking Mode pose. Not attached at all in
/// `-UITestScreenshots` runs, so marketing captures show only shipping UI.
private struct DebugPoseMenu: ViewModifier {
    @Binding var tick: Int
    private static let hidden = ProcessInfo.processInfo.arguments.contains("-UITestScreenshots")

    @ViewBuilder
    func body(content: Content) -> some View {
        if Self.hidden {
            content
        } else {
            content.toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        ForEach(DevicePose.allCases) { pose in
                            Button {
                                DevicePoseLayoutEngine.debugOverride = pose
                                tick &+= 1
                            } label: {
                                if DevicePoseLayoutEngine.debugOverride == pose {
                                    Label(pose.label, systemImage: "checkmark")
                                } else {
                                    Text(pose.label)
                                }
                            }
                        }
                        Divider()
                        Button {
                            DevicePoseLayoutEngine.debugOverride = nil
                            tick &+= 1
                        } label: {
                            Text(verbatim: "Clear override (use detection)")
                        }
                    } label: {
                        Label { Text(verbatim: "Pose") } icon: { Image(systemName: "rectangle.split.2x1") }
                    }
                }
            }
        }
    }
}
#endif

// MARK: - Keep screen awake (shared by all cooking screens)

/// Keeps the device from auto-locking while any cooking screen is visible.
/// Reference counted so nested/stacked cook views don't fight each other;
/// released when the app backgrounds and re-acquired on return.
@MainActor
enum ScreenAwakeController {
    private static var count = 0
    private static var isActive = true

    static func acquire() { count += 1; apply() }
    static func release() { count = max(0, count - 1); apply() }
    static func setAppActive(_ active: Bool) { isActive = active; apply() }

    private static func apply() {
        UIApplication.shared.isIdleTimerDisabled = isActive && count > 0
    }
}

private struct KeepScreenAwakeModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var holding = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard !holding else { return }
                holding = true
                ScreenAwakeController.acquire()
            }
            .onDisappear {
                guard holding else { return }
                holding = false
                ScreenAwakeController.release()
            }
            .onChange(of: scenePhase) { _, phase in
                ScreenAwakeController.setAppActive(phase == .active)
            }
    }
}

extension View {
    /// Disable auto-lock while this view is on screen (cooking views).
    func keepScreenAwake() -> some View { modifier(KeepScreenAwakeModifier()) }
}
