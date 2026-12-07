import CloudKit
import Intents
import Core
import SwiftUI
import UIKit

/// 3.12: hands an accepted iCloud share invitation to `SharedListSync`.
/// SwiftUI has no hook for this, so a small scene delegate catches it.
final class CleaverAppDelegate: NSObject, UIApplicationDelegate {
    /// 2.6.0 (36): the notification delegate (foreground banner + sound,
    /// Timer Done actions) and the alarm sound must be in place before
    /// launch finishes, or a tap / action that launched Cleaver is missed.
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        TimerNotificationRouter.shared.install()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = CleaverSceneDelegate.self
        return config
    }

    /// 2.5.0: SiriKit Lists ("add milk to my Cleaver list") handled in-app.
    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        switch intent {
        case is INAddTasksIntent, is INSearchForNotebookItemsIntent, is INCreateTaskListIntent,
             is INSetTaskAttributeIntent, is INDeleteTasksIntent:
            return SiriListsHandler()
        default:
            return nil
        }
    }
}

final class CleaverSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata { accept(metadata) }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        accept(cloudKitShareMetadata)
    }

    private func accept(_ metadata: CKShare.Metadata) {
        Task { @MainActor in await SharedListSync.shared.accept(metadata) }
    }
}

/// Apple's standard iCloud sharing sheet (invite, see participants, stop sharing).
struct CloudSharingSheet: UIViewControllerRepresentable {
    let share: CKShare
    var onDone: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let c = UICloudSharingController(share: share, container: CKContainer(identifier: SharedModelContainer.cloudKitContainerID))
        c.availablePermissions = [.allowReadWrite, .allowPrivate]
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ uiViewController: UICloudSharingController, context: Context) {}

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let onDone: () -> Void
        init(onDone: @escaping () -> Void) { self.onDone = onDone }
        func itemTitle(for csc: UICloudSharingController) -> String? { String(localized: "Shopping List") }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) { onDone() }
        func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
            Task { @MainActor in await SharedListSync.shared.refresh() }
        }
        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
            Task { @MainActor in await SharedListSync.shared.stopSharing() }
            onDone()
        }
    }
}
