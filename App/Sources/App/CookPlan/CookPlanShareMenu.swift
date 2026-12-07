import Core
import SwiftUI
import UIKit

/// 2.3.1: "Share Plan" toolbar menu for Cook Together (timeline and live
/// screens). PDF or image through the system share sheet (Messages, Mail,
/// Save to Files, Print / AirPrint…), or straight to Print. Free for everyone.
struct CookPlanShareMenu: View {
    let plan: CookPlan
    let title: String

    @State private var errorMessage: String?

    var body: some View {
        Menu {
            Button {
                share(.pdf)
            } label: {
                Label("Share as PDF", systemImage: "doc.richtext")
            }
            .accessibilityIdentifier("share-plan-pdf")
            Button {
                share(.image)
            } label: {
                Label("Share as Image", systemImage: "photo")
            }
            .accessibilityIdentifier("share-plan-image")
            Button {
                share(.print)
            } label: {
                Label("Print", systemImage: "printer")
            }
            .accessibilityIdentifier("share-plan-print")
        } label: {
            Label("Share Plan", systemImage: "square.and.arrow.up")
        }
        .disabled(plan.isEmpty)
        .accessibilityIdentifier("share-plan-menu")
        .alert("Couldn't share the plan", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private enum Kind { case pdf, image, print }

    private func share(_ kind: Kind) {
        do {
            switch kind {
            case .pdf:
                SharePresenter.presentShareSheet(items: [try CookPlanShareRenderer.renderPDF(plan: plan, title: title)])
            case .image:
                SharePresenter.presentShareSheet(items: [try CookPlanShareRenderer.renderImage(plan: plan, title: title)])
            case .print:
                SharePresenter.presentPrint(url: try CookPlanShareRenderer.renderPDF(plan: plan, title: title), jobName: title)
            }
        } catch {
            ReviewPromptPolicy().recordError()
            errorMessage = error.localizedDescription
        }
    }
}

/// Presents UIKit share / print UI from the front-most view controller,
/// anchored top-trailing (where the Share Plan button lives) on iPad.
@MainActor
enum SharePresenter {
    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.keyWindow?.rootViewController ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }

    private static func anchorRect(in view: UIView) -> CGRect {
        CGRect(x: view.bounds.maxX - 70, y: view.safeAreaInsets.top + 4, width: 44, height: 36)
    }

    static func presentShareSheet(items: [Any]) {
        guard let top = topViewController() else { return }
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = anchorRect(in: top.view)
            popover.permittedArrowDirections = [.up]
        }
        top.present(controller, animated: true)
    }

    static func presentPrint(url: URL, jobName: String) {
        let printer = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.jobName = jobName
        info.outputType = .general
        printer.printInfo = info
        printer.printingItem = url
        if UIDevice.current.userInterfaceIdiom == .pad, let top = topViewController() {
            printer.present(from: anchorRect(in: top.view), in: top.view, animated: true)
        } else {
            printer.present(animated: true)
        }
    }
}
