import BackgroundTasks
import SwiftUI

@main
struct UtreexodApp: App {
    @StateObject private var coordinator: AppCoordinator
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let coord = AppCoordinator()
        _coordinator = StateObject(wrappedValue: coord)

        // BGTaskScheduler handlers must be registered before launch completes.
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: AppCoordinator.backgroundSyncTaskIdentifier,
            using: nil
        ) { task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                coord.handleBackgroundProcessingTask(processingTask)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(coordinator)
                .environmentObject(coordinator.nodeManager)
                .environmentObject(coordinator.walletManager)
                .task {
                    await coordinator.bootstrap()
                }
        }
        .onChange(of: scenePhase) { newPhase in
            switch newPhase {
            case .background:
                coordinator.handleSceneDidEnterBackground()
            case .active:
                coordinator.handleSceneDidBecomeActive()
            case .inactive:
                break
            @unknown default:
                break
            }
        }
    }
}
